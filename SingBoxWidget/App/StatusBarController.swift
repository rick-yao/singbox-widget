import AppKit
import Darwin
import os
import SwiftUI

private final class MenuBarPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

@MainActor
final class StatusBarController: NSObject, NSWindowDelegate {
    private static let logger = Logger(subsystem: "com.rick.singbox-widget", category: "StatusBar")
    private static let itemSize = NSSize(width: 74, height: 22)
    private static let compactItemSize = NSSize(width: 24, height: 22)

    private var currentPanelSize: NSSize {
        PopoverRootView.panelSize(for: appState.resolvedLanguage)
    }

    private struct MenuBarSnapshot: Equatable {
        let indicator: MenuBarStatusIndicator
        let hideSpeed: Bool
        let uplink: String
        let downlink: String
        let toolTip: String
        let appearanceName: NSAppearance.Name
        let backingScale: CGFloat
    }

    private let appState: AppState
    private let statusItem: NSStatusItem
    private var panel: MenuBarPanel?
    private var panelTeardownWorkItem: DispatchWorkItem?
    private var settingsWindow: NSWindow?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var appearanceObservation: NSKeyValueObservation?
    private var isPanelShown: Bool = false
    private var lastMenuBarSnapshot: MenuBarSnapshot?

    private static let activeBoxSymbol: NSImage? = {
        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.labelColor]))
        return NSImage(systemSymbolName: "shippingbox.fill", accessibilityDescription: "SingBox")?
            .withSymbolConfiguration(config)
    }()

    private static let dimmedBoxSymbol: NSImage? = {
        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.labelColor.withAlphaComponent(0.55)]))
        return NSImage(systemSymbolName: "shippingbox.fill", accessibilityDescription: "SingBox")?
            .withSymbolConfiguration(config)
    }()

    private static let speedFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    private static let speedParagraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.alignment = .right
        p.lineBreakMode = .byClipping
        return p
    }()

    init(appState: AppState) {
        self.appState = appState
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        setupStatusButton()

        appState.onMenuBarNeedsRefresh = { [weak self] in
            self?.refreshMenuBar()
        }
        refreshMenuBar()
    }

    func shutdown() {
        appearanceObservation?.invalidate()
        appearanceObservation = nil
        panelTeardownWorkItem?.cancel()
        panelTeardownWorkItem = nil
        removePanelMonitors()
        teardownPanel()
    }

    private func setupStatusButton() {
        guard let button = statusItem.button else { return }
        button.title = ""
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))

        appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshMenuBar()
            }
        }

        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            statusItem.expandedInterfaceDelegate = self
            // macOS 27 delivers primary clicks via expandedInterfaceDelegate;
            // keep only right-click on the button action so a left-click never double-toggles.
            button.sendAction(on: [.rightMouseUp])
        } else {
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        #else
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        #endif
    }

    private func ensurePanel() -> MenuBarPanel {
        panelTeardownWorkItem?.cancel()
        panelTeardownWorkItem = nil
        let targetSize = currentPanelSize
        if let existing = panel {
            if existing.frame.size != targetSize {
                existing.contentView?.frame = NSRect(origin: .zero, size: targetSize)
                existing.setContentSize(targetSize)
            }
            return existing
        }

        let newPanel = MenuBarPanel(contentRect: NSRect(origin: .zero, size: targetSize))
        let rootView = PopoverRootView(
            appState: appState,
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        let hostingView = FirstMouseHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: targetSize)
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = 18
        hostingView.layer?.cornerCurve = .continuous
        hostingView.layer?.masksToBounds = true
        newPanel.contentView = hostingView
        newPanel.setContentSize(targetSize)
        newPanel.delegate = self
        self.panel = newPanel
        return newPanel
    }

    private func schedulePanelTeardown() {
        panelTeardownWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, !self.isPanelShown else { return }
                self.teardownPanel()
            }
        }
        panelTeardownWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
    }

    private func teardownPanel() {
        guard let existing = panel else { return }
        existing.delegate = nil
        existing.orderOut(nil)
        existing.contentView = nil
        existing.close()
        self.panel = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    func refreshMenuBar() {
        guard let button = statusItem.button else { return }
        let indicator = appState.menuBarIndicator
        let hideSpeed = appState.hideMenuBarSpeed
        let uplink = hideSpeed ? "" : appState.menuBarUplinkText
        let downlink = hideSpeed ? "" : appState.menuBarDownlinkText
        let toolTip: String
        if let server = appState.activeServer {
            toolTip = "\(server.displayName) · \(indicator.title)"
        } else {
            toolTip = L(
                "SingBox Widget \(AppVersion.current.shortDisplay) · 点击配置远程实例",
                "SingBox Widget \(AppVersion.current.shortDisplay) · Click to configure servers"
            )
        }
        settingsWindow?.title = L("SingBox Widget 设置", "SingBox Widget Settings")

        if let panel, panel.frame.size != currentPanelSize {
            if isPanelShown {
                positionPanelBelowStatusItem(panel)
            } else {
                teardownPanel()
            }
        }

        let appearance = button.effectiveAppearance
        let appearanceName = appearance.bestMatch(from: [.darkAqua, .aqua]) ?? .aqua
        let backingScale = max(1.0, button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0)

        let snapshot = MenuBarSnapshot(
            indicator: indicator,
            hideSpeed: hideSpeed,
            uplink: uplink,
            downlink: downlink,
            toolTip: toolTip,
            appearanceName: appearanceName,
            backingScale: backingScale
        )
        // Skip CoreGraphics bitmap redraw and XPC push to MenuBarAgent when nothing changed.
        if snapshot == lastMenuBarSnapshot {
            return
        }
        let toolTipChanged = (lastMenuBarSnapshot?.toolTip != toolTip)
        let imageChanged = lastMenuBarSnapshot.map {
            $0.indicator != indicator
                || $0.hideSpeed != hideSpeed
                || $0.uplink != uplink
                || $0.downlink != downlink
                || $0.appearanceName != appearanceName
                || $0.backingScale != backingScale
        } ?? true
        lastMenuBarSnapshot = snapshot

        if imageChanged {
            button.image = Self.renderMenuBarImage(
                indicator: indicator,
                uplink: uplink,
                downlink: downlink,
                hideSpeed: hideSpeed,
                appearance: appearance,
                scale: backingScale
            )
        }
        if toolTipChanged {
            button.toolTip = toolTip
        }
    }

    @objc private func handleStatusButtonClick(_ sender: Any?) {
        let event = NSApp.currentEvent
        Self.logger.info("handleStatusButtonClick event=\(String(describing: event?.type.rawValue))")
        let isRightClick = event?.type == .rightMouseDown
            || event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        if isRightClick {
            showContextMenu()
        } else {
            handlePrimaryClick()
        }
    }

    func handlePrimaryClick() {
        if appState.servers.isEmpty {
            if let existing = settingsWindow, existing.isVisible && existing.isKeyWindow && NSApp.isActive {
                existing.orderOut(nil)
            } else {
                openSettingsWindow()
            }
            return
        }
        togglePopover()
    }

    func togglePopover() {
        if isPanelShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        let panel = ensurePanel()
        positionPanelBelowStatusItem(panel)
        if !isPanelShown {
            isPanelShown = true
            appState.setPopoverVisible(true)
        }
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        // Clear any accidental initial TextField focus so tab/button clicks are never intercepted.
        panel.makeFirstResponder(panel.contentView)

        // Install outside-click monitor on the next run-loop turn so the opening click itself
        // can never race and immediately dismiss the panel.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPanelShown else { return }
            self.installPanelMonitors()
        }
    }

    func closePopover() {
        closePopoverInternal(cancelSession: true)
    }

    private func closePopoverInternal(cancelSession: Bool) {
        removePanelMonitors()
        if isPanelShown || (panel?.isVisible ?? false) {
            isPanelShown = false
            panel?.orderOut(nil)
            appState.setPopoverVisible(false)
            schedulePanelTeardown()
        }
        #if compiler(>=6.4)
        if cancelSession, #available(macOS 27.0, *) {
            statusItem.expandedInterfaceSession?.cancel()
        }
        #endif
    }

    private func positionPanelBelowStatusItem(_ panel: MenuBarPanel) {
        let size = currentPanelSize
        panel.contentView?.frame = NSRect(origin: .zero, size: size)
        let margin: CGFloat = 8
        let gap: CGFloat = 6

        if let button = statusItem.button, let buttonWindow = button.window {
            let rectInWindow = button.convert(button.bounds, to: nil)
            let screenRect = buttonWindow.convertToScreen(rectInWindow)
            let screen = buttonWindow.screen
                ?? NSScreen.screens.first(where: { $0.frame.intersects(screenRect) })
                ?? NSScreen.main

            if let visibleFrame = screen?.visibleFrame, !screenRect.isEmpty {
                var x = screenRect.midX - size.width / 2.0
                x = max(visibleFrame.minX + margin, min(x, visibleFrame.maxX - size.width - margin))

                let topAnchor = min(screenRect.minY, visibleFrame.maxY)
                var y = topAnchor - size.height - gap
                y = max(visibleFrame.minY + margin, y)

                panel.setFrame(NSRect(origin: NSPoint(x: round(x), y: round(y)), size: size), display: true)
                return
            }
        }

        if let visibleFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            let x = visibleFrame.maxX - size.width - margin
            let y = visibleFrame.maxY - size.height - gap
            panel.setFrame(NSRect(origin: NSPoint(x: round(x), y: round(y)), size: size), display: true)
        }
    }

    func openSettingsWindow() {
        closePopover()
        if let existing = settingsWindow {
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            existing.orderFrontRegardless()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: SettingsWindowView(appState: appState))
        hosting.sizingOptions = [.minSize]

        let defaultSize = NSSize(width: 820, height: 580)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: defaultSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L("SingBox Widget 设置", "SingBox Widget Settings")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .clear
        window.contentViewController = hosting
        window.minSize = NSSize(width: 720, height: 520)
        window.setContentSize(defaultSize)
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if let closedWindow = notification.object as? NSWindow, closedWindow === settingsWindow {
            closedWindow.delegate = nil
            closedWindow.contentViewController = nil
            settingsWindow = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                malloc_zone_pressure_relief(nil, 0)
            }
        }
    }

    // MARK: - Panel Dismiss Monitors
    private func installPanelMonitors() {
        removePanelMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPanelShown else { return }
                let mouseLocation = NSEvent.mouseLocation
                if let panel = self.panel, panel.frame.contains(mouseLocation) {
                    return
                }
                // Let the status item itself handle clicks directly on the menu bar icon
                // to avoid racing with macOS 27 expandedInterfaceSession toggling.
                if let button = self.statusItem.button, let buttonWindow = button.window {
                    let buttonScreenRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
                    if buttonScreenRect.contains(mouseLocation) {
                        return
                    }
                }
                self.closePopover()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let self, self.isPanelShown {
                self.closePopover()
                return nil
            }
            return event
        }
    }

    private func removePanelMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    // MARK: - Right-Click Context Menu
    private func showContextMenu() {
        closePopover()
        guard let button = statusItem.button else { return }
        let menu = buildContextMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let headerTitle: String
        if let active = appState.activeServer {
            let ver = appState.serverVersion.map { " v\($0.version)" } ?? ""
            headerTitle = "\(active.displayName) · \(appState.menuBarIndicator.title)\(ver)"
        } else {
            headerTitle = L(
                "SingBox Widget \(AppVersion.current.shortDisplay) · 未配置实例",
                "SingBox Widget \(AppVersion.current.shortDisplay) · No Server Configured"
            )
        }
        let headerItem = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        let showPanel = NSMenuItem(
            title: L("打开状态弹窗", "Open Dashboard Popover"),
            action: #selector(menuShowPopover),
            keyEquivalent: ""
        )
        showPanel.target = self
        menu.addItem(showPanel)

        // Switch server submenu
        let serversSubmenu = NSMenu()
        if appState.servers.isEmpty {
            let empty = NSMenuItem(title: L("暂无实例", "No Servers"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            serversSubmenu.addItem(empty)
        } else {
            for server in appState.servers {
                let item = NSMenuItem(
                    title: server.displayName,
                    action: #selector(menuSelectServer(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = server.id
                item.state = (server.id == appState.activeServerId) ? .on : .off
                serversSubmenu.addItem(item)
            }
        }
        let serversRoot = NSMenuItem(title: L("切换远程实例", "Switch Server"), action: nil, keyEquivalent: "")
        serversRoot.submenu = serversSubmenu
        menu.addItem(serversRoot)

        // Clash Mode submenu
        if appState.clashModeList.count > 1 && appState.isServiceStarted {
            let modeSubmenu = NSMenu()
            for mode in appState.clashModeList {
                let title: String
                switch mode.lowercased() {
                case "rule": title = L("规则 (Rule)", "Rule")
                case "global": title = L("全局 (Global)", "Global")
                case "direct": title = L("直连 (Direct)", "Direct")
                default: title = mode
                }
                let item = NSMenuItem(
                    title: title,
                    action: #selector(menuSelectClashMode(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = mode
                item.state = (appState.displayedClashMode == mode) ? .on : .off
                modeSubmenu.addItem(item)
            }
            let modeRoot = NSMenuItem(title: L("运行模式", "Clash Mode"), action: nil, keyEquivalent: "")
            modeRoot.submenu = modeSubmenu
            menu.addItem(modeRoot)
        }

        menu.addItem(.separator())

        let urlTestAll = NSMenuItem(
            title: L("全部策略组测速", "Test All Outbound Groups"),
            action: #selector(menuURLTestAll),
            keyEquivalent: ""
        )
        urlTestAll.target = self
        urlTestAll.isEnabled = appState.isServiceStarted && !appState.testingAllGroups
        menu.addItem(urlTestAll)

        let closeAll = NSMenuItem(
            title: L("关闭全部连接", "Close All Connections"),
            action: #selector(menuCloseAllConnections),
            keyEquivalent: ""
        )
        closeAll.target = self
        closeAll.isEnabled = appState.isServiceStarted
        menu.addItem(closeAll)

        let reconnect = NSMenuItem(
            title: L("重新连接", "Reconnect"),
            action: #selector(menuReconnect),
            keyEquivalent: ""
        )
        reconnect.target = self
        reconnect.isEnabled = appState.activeServer != nil
        menu.addItem(reconnect)

        menu.addItem(.separator())

        let settings = NSMenuItem(
            title: L("实例与偏好设置…", "Settings…"),
            action: #selector(menuOpenSettings),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)

        let quit = NSMenuItem(
            title: L("退出 SingBox Widget", "Quit SingBox Widget"),
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    @objc private func menuShowPopover() {
        showPopover()
    }

    @objc private func menuSelectServer(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            appState.selectServer(id: id)
        }
    }

    @objc private func menuSelectClashMode(_ sender: NSMenuItem) {
        if let mode = sender.representedObject as? String {
            appState.setClashMode(mode)
        }
    }

    @objc private func menuURLTestAll() {
        appState.urlTestAllGroups()
    }

    @objc private func menuCloseAllConnections() {
        appState.closeAllConnections()
    }

    @objc private func menuReconnect() {
        appState.reconnectNow()
    }

    @objc private func menuOpenSettings() {
        openSettingsWindow()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - Native Menu Bar Rendering (No Custom Subviews)
    private static func renderMenuBarImage(
        indicator: MenuBarStatusIndicator,
        uplink: String,
        downlink: String,
        hideSpeed: Bool,
        appearance: NSAppearance,
        scale: CGFloat
    ) -> NSImage {
        let size = hideSpeed ? compactItemSize : itemSize
        let pixelsWide = max(1, Int((size.width * scale).rounded()))
        let pixelsHigh = max(1, Int((size.height * scale).rounded()))

        // Eagerly rasterize to a concrete Retina NSBitmapImageRep so MenuBarAgent/ControlCenter
        // always captures a non-empty snapshot during Command+drag reordering.
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelsWide,
            pixelsHigh: pixelsHigh,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            let fallback = NSImage(size: size)
            fallback.isTemplate = false
            return fallback
        }
        rep.size = size

        guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
            let fallback = NSImage(size: size)
            fallback.isTemplate = false
            return fallback
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        appearance.performAsCurrentDrawingAppearance {
            // 1. Draw monochrome box symbol directly with pre-configured dynamic palette (no nested NSImage!)
            var iconRightEdge: CGFloat = hideSpeed ? 18.0 : 17.0
            let symbol = (indicator == .noServer) ? Self.dimmedBoxSymbol : Self.activeBoxSymbol
            if let symbol {
                let iconX = hideSpeed ? (size.width - symbol.size.width) / 2.0 : 3.0
                let iconY = (size.height - symbol.size.height) / 2.0
                iconRightEdge = iconX + symbol.size.width
                symbol.draw(
                    in: NSRect(
                        x: iconX,
                        y: iconY,
                        width: symbol.size.width,
                        height: symbol.size.height
                    )
                )
            }

            // 2. Draw crisp colored status dot at bottom-right of icon
            let dotColor: NSColor
            switch indicator {
            case .running: dotColor = .systemGreen
            case .connecting: dotColor = .systemOrange
            case .stopped: dotColor = .systemGray
            case .error: dotColor = .systemRed
            case .noServer: dotColor = .systemGray
            }
            let dotX = min(size.width - 6.5, iconRightEdge - 3.5)
            let dotRect = NSRect(x: dotX, y: 3.0, width: 5.5, height: 5.5)
            NSColor.windowBackgroundColor.withAlphaComponent(0.8).setFill()
            NSBezierPath(ovalIn: dotRect.insetBy(dx: -0.75, dy: -0.75)).fill()
            dotColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()

            if !hideSpeed {
                // 3. Draw stacked 2-line monospaced upload / download speed (y=0 is bottom)
                let isDimmed = (uplink == "--" && downlink == "--")
                let textColor = isDimmed ? NSColor.secondaryLabelColor : NSColor.labelColor

                let attrs: [NSAttributedString.Key: Any] = [
                    .font: Self.speedFont,
                    .foregroundColor: textColor,
                    .paragraphStyle: Self.speedParagraph,
                ]

                let upString = NSString(string: "↑\(uplink)")
                let downString = NSString(string: "↓\(downlink)")

                upString.draw(in: NSRect(x: 20, y: 10.5, width: 51, height: 11), withAttributes: attrs)
                downString.draw(in: NSRect(x: 20, y: 0.5, width: 51, height: 11), withAttributes: attrs)
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = false
        return image
    }
}

#if compiler(>=6.4)
@available(macOS 27.0, *)
extension StatusBarController: NSStatusItemExpandedInterfaceDelegate {
    nonisolated func statusItem(
        _ statusItem: NSStatusItem,
        didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession
    ) {
        MainActor.assumeIsolated {
            Self.logger.info("didBeginExpandedInterfaceSession invoked")
            if appState.servers.isEmpty {
                self.statusItem.expandedInterfaceSession?.cancel()
                openSettingsWindow()
                return
            }
            showPopover()
        }
    }

    nonisolated func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        MainActor.assumeIsolated {
            Self.logger.info("statusItemDidEndExpandedInterfaceSession animated=\(animated)")
            closePopoverInternal(cancelSession: false)
        }
    }
}
#endif

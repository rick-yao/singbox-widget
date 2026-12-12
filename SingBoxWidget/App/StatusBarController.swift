import AppKit
import os
import SwiftUI

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate, NSWindowDelegate {
    private static let logger = Logger(subsystem: "com.rick.singbox-widget", category: "StatusBar")
    private static let itemSize = NSSize(width: 74, height: 22)
    private static let compactItemSize = NSSize(width: 24, height: 22)

    private let appState: AppState
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var settingsWindow: NSWindow?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?

    init(appState: AppState) {
        self.appState = appState
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        setupStatusButton()
        setupPopover()

        appState.onMenuBarNeedsRefresh = { [weak self] in
            self?.refreshMenuBar()
        }
        refreshMenuBar()
    }

    func shutdown() {
        removePopoverMonitors()
    }

    private func setupStatusButton() {
        guard let button = statusItem.button else { return }
        button.title = ""
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))

        if #available(macOS 27.0, *) {
            statusItem.expandedInterfaceDelegate = self
            // macOS 27 delivers primary clicks via expandedInterfaceDelegate;
            // keep only right-click on the button action so a left-click never double-toggles.
            button.sendAction(on: [.rightMouseUp])
        } else {
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    private func setupPopover() {
        popover.contentSize = NSSize(width: 364, height: 500)
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self

        let rootView = PopoverRootView(
            appState: appState,
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        popover.contentViewController = NSHostingController(rootView: rootView)
    }

    func refreshMenuBar() {
        guard let button = statusItem.button else { return }
        let indicator = appState.menuBarIndicator
        let hideSpeed = appState.hideMenuBarSpeed
        let uplink = appState.menuBarUplinkText
        let downlink = appState.menuBarDownlinkText

        button.image = Self.renderMenuBarImage(
            indicator: indicator,
            uplink: uplink,
            downlink: downlink,
            hideSpeed: hideSpeed
        )

        if let server = appState.activeServer {
            button.toolTip = "\(server.displayName) · \(indicator.title)"
        } else {
            button.toolTip = "SingBox Widget · 点击配置远程实例"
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
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.contentViewController?.view.window?.makeKeyAndOrderFront(nil)
            return
        }
        Self.logger.info("showPopover bounds=\(NSStringFromRect(button.bounds))")
        NSApp.activate(ignoringOtherApps: true)
        let fallbackSize = appState.hideMenuBarSpeed ? Self.compactItemSize : Self.itemSize
        let anchorRect = button.bounds.isEmpty ? NSRect(origin: .zero, size: fallbackSize) : button.bounds
        popover.show(relativeTo: anchorRect, of: button, preferredEdge: .minY)
        if let popoverWindow = popover.contentViewController?.view.window {
            popoverWindow.collectionBehavior.insert(.moveToActiveSpace)
            popoverWindow.makeKeyAndOrderFront(nil)
        }
        installPopoverMonitors()
    }

    func closePopover() {
        closePopoverInternal(cancelSession: true)
    }

    private func closePopoverInternal(cancelSession: Bool) {
        removePopoverMonitors()
        if popover.isShown {
            popover.performClose(nil)
        }
        if cancelSession, #available(macOS 27.0, *) {
            statusItem.expandedInterfaceSession?.cancel()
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
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 440),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "SingBox Widget 设置"
        window.contentViewController = hosting
        window.minSize = NSSize(width: 600, height: 420)
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Popover Dismiss Monitors
    private func installPopoverMonitors() {
        removePopoverMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                self?.closePopover()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let self, self.popover.isShown {
                self.closePopover()
                return nil
            }
            return event
        }
    }

    private func removePopoverMonitors() {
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
            headerTitle = "SingBox Widget · 未配置实例"
        }
        let headerItem = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        let showPanel = NSMenuItem(
            title: "打开状态弹窗",
            action: #selector(menuShowPopover),
            keyEquivalent: ""
        )
        showPanel.target = self
        menu.addItem(showPanel)

        // Switch server submenu
        let serversSubmenu = NSMenu()
        if appState.servers.isEmpty {
            let empty = NSMenuItem(title: "暂无实例", action: nil, keyEquivalent: "")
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
        let serversRoot = NSMenuItem(title: "切换远程实例", action: nil, keyEquivalent: "")
        serversRoot.submenu = serversSubmenu
        menu.addItem(serversRoot)

        // Clash Mode submenu
        if appState.clashModeList.count > 1 && appState.isServiceStarted {
            let modeSubmenu = NSMenu()
            for mode in appState.clashModeList {
                let title: String
                switch mode.lowercased() {
                case "rule": title = "规则 (Rule)"
                case "global": title = "全局 (Global)"
                case "direct": title = "直连 (Direct)"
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
            let modeRoot = NSMenuItem(title: "运行模式", action: nil, keyEquivalent: "")
            modeRoot.submenu = modeSubmenu
            menu.addItem(modeRoot)
        }

        menu.addItem(.separator())

        let urlTestAll = NSMenuItem(
            title: "全部策略组测速",
            action: #selector(menuURLTestAll),
            keyEquivalent: ""
        )
        urlTestAll.target = self
        urlTestAll.isEnabled = appState.isServiceStarted && !appState.testingAllGroups
        menu.addItem(urlTestAll)

        let closeAll = NSMenuItem(
            title: "关闭全部连接",
            action: #selector(menuCloseAllConnections),
            keyEquivalent: ""
        )
        closeAll.target = self
        closeAll.isEnabled = appState.isServiceStarted
        menu.addItem(closeAll)

        let reconnect = NSMenuItem(
            title: "重新连接",
            action: #selector(menuReconnect),
            keyEquivalent: ""
        )
        reconnect.target = self
        reconnect.isEnabled = appState.activeServer != nil
        menu.addItem(reconnect)

        menu.addItem(.separator())

        let settings = NSMenuItem(
            title: "实例与偏好设置…",
            action: #selector(menuOpenSettings),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)

        let quit = NSMenuItem(
            title: "退出 SingBox Widget",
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

    // MARK: - NSPopoverDelegate
    func popoverDidShow(_ notification: Notification) {
        appState.setPopoverVisible(true)
    }

    func popoverDidClose(_ notification: Notification) {
        removePopoverMonitors()
        appState.setPopoverVisible(false)
    }

    // MARK: - Native Menu Bar Rendering (No Custom Subviews)
    private static func renderMenuBarImage(
        indicator: MenuBarStatusIndicator,
        uplink: String,
        downlink: String,
        hideSpeed: Bool
    ) -> NSImage {
        let size = hideSpeed ? compactItemSize : itemSize
        let image = NSImage(size: size, flipped: false) { _ in
            // 1. Draw monochrome box symbol using dynamic labelColor (adapts to Light/Dark menu bar)
            let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
            var iconRightEdge: CGFloat = hideSpeed ? 18.0 : 17.0
            if let baseSymbol = NSImage(
                systemSymbolName: "shippingbox.fill",
                accessibilityDescription: "SingBox"
            )?.withSymbolConfiguration(symbolConfig) {
                let tinted = NSImage(size: baseSymbol.size, flipped: false) { symRect in
                    baseSymbol.draw(in: symRect)
                    let tint = indicator == .noServer
                        ? NSColor.labelColor.withAlphaComponent(0.55)
                        : NSColor.labelColor
                    tint.set()
                    symRect.fill(using: .sourceAtop)
                    return true
                }
                let iconX = hideSpeed ? (size.width - baseSymbol.size.width) / 2.0 : 3.0
                let iconY = (size.height - baseSymbol.size.height) / 2.0
                iconRightEdge = iconX + baseSymbol.size.width
                tinted.draw(
                    in: NSRect(
                        x: iconX,
                        y: iconY,
                        width: baseSymbol.size.width,
                        height: baseSymbol.size.height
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

            guard !hideSpeed else { return true }

            // 3. Draw stacked 2-line monospaced upload / download speed (y=0 is bottom)
            let isDimmed = (uplink == "--" && downlink == "--")
            let textColor = isDimmed ? NSColor.secondaryLabelColor : NSColor.labelColor
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right
            paragraph.lineBreakMode = .byClipping

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium),
                .foregroundColor: textColor,
                .paragraphStyle: paragraph,
            ]

            let upString = NSString(string: "↑\(uplink)")
            let downString = NSString(string: "↓\(downlink)")

            upString.draw(in: NSRect(x: 20, y: 10.5, width: 51, height: 11), withAttributes: attrs)
            downString.draw(in: NSRect(x: 20, y: 0.5, width: 51, height: 11), withAttributes: attrs)

            return true
        }
        image.isTemplate = false
        return image
    }
}

@available(macOS 27.0, *)
extension StatusBarController: @preconcurrency NSStatusItemExpandedInterfaceDelegate {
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

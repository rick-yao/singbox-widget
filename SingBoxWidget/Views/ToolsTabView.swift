import AppKit
import SwiftUI

struct ToolsTabView: View {
    let appState: AppState

    @Namespace private var modeNamespace
    @State private var nqOutboundTag: String = ""
    @State private var stunOutboundTag: String = ""
    @State private var pickingOutboundFor: NetworkToolMode?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let targetMode = pickingOutboundFor {
            OutboundPickerView(
                appState: appState,
                selectedTag: targetMode == .networkQuality ? nqOutboundTag : stunOutboundTag,
                onSelect: { tag in
                    if targetMode == .networkQuality {
                        nqOutboundTag = tag
                    } else {
                        stunOutboundTag = tag
                    }
                    withAnimation(.snappy(duration: 0.22)) {
                        pickingOutboundFor = nil
                    }
                },
                onBack: {
                    withAnimation(.snappy(duration: 0.22)) {
                        pickingOutboundFor = nil
                    }
                }
            )
        } else {
            mainToolsView
        }
    }

    private var mainToolsView: some View {
        VStack(spacing: 9) {
            modeSwitcher
                .padding(.horizontal, 14)
                .padding(.top, 2)

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    switch appState.selectedToolMode {
                    case .networkQuality:
                        NetworkQualityToolCard(
                            appState: appState,
                            outboundTag: nqOutboundTag,
                            onPickOutbound: {
                                withAnimation(.snappy(duration: 0.22)) {
                                    pickingOutboundFor = .networkQuality
                                }
                            }
                        )
                    case .stun:
                        STUNToolCard(
                            appState: appState,
                            outboundTag: stunOutboundTag,
                            onPickOutbound: {
                                withAnimation(.snappy(duration: 0.22)) {
                                    pickingOutboundFor = .stun
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
        }
    }

    private var modeSwitcher: some View {
        let isDark = colorScheme == .dark

        return HStack(spacing: 3) {
            ForEach(NetworkToolMode.allCases) { mode in
                let isSelected = appState.selectedToolMode == mode
                Button {
                    withAnimation(.snappy(duration: 0.22, extraBounce: 0.04)) {
                        appState.setSelectedToolMode(mode)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.systemImage)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        Text(mode.title)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5.5)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.92))
                                .shadow(
                                    color: Color.black.opacity(isDark ? 0.22 : 0.06),
                                    radius: 3,
                                    x: 0,
                                    y: 1
                                )
                                .matchedGeometryEffect(id: "toolModePill", in: modeNamespace)
                        }
                    }
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.05))
        )
    }
}

// MARK: - Network Quality Diagnostic Card

private struct NetworkQualityToolCard: View {
    let appState: AppState
    let outboundTag: String
    let onPickOutbound: () -> Void

    @State private var isRunning: Bool = false
    @State private var progress: NetworkQualityTestProgress?
    @State private var errorMessage: String?
    @State private var testTask: Task<Void, Never>?
    @State private var outboundHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private let runtimes: [Int32] = [20, 30, 60]
    private let downloadTint = Color(red: 0.16, green: 0.80, blue: 0.50)
    private let uploadTint = Color(red: 0.22, green: 0.60, blue: 1.0)

    var body: some View {
        let isDark = colorScheme == .dark
        let finished = progress?.isFinal ?? false
        let phase = progress?.phase ?? 0

        VStack(spacing: 10) {
            CardContainer(padding: 12, cornerRadius: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    // Config URL
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L("测试配置 URL", "Config URL"))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if appState.networkQualityConfigURL != NetworkQualityTestRequest.defaultConfigURL && !isRunning {
                                Button(L("恢复默认", "Reset")) {
                                    appState.setNetworkQualityConfigURL(NetworkQualityTestRequest.defaultConfigURL)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.accentColor)
                            }
                        }

                        TextField(
                            "",
                            text: Binding(
                                get: { appState.networkQualityConfigURL },
                                set: { appState.setNetworkQualityConfigURL($0) }
                            ),
                            prompt: Text(verbatim: NetworkQualityTestRequest.defaultConfigURL)
                                .foregroundStyle(Color(nsColor: .placeholderTextColor))
                        )
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, design: .monospaced))
                        .disabled(isRunning)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.045))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07),
                                    lineWidth: 0.5
                                )
                        )
                    }

                    // Outbound Picker Row
                    outboundSelectorRow(
                        selectedTag: outboundTag,
                        disabled: isRunning,
                        hovered: $outboundHovered,
                        action: onPickOutbound
                    )

                    // Max Runtime Selector
                    HStack(spacing: 8) {
                        Text(L("最大时长", "Max Runtime"))
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach(runtimes, id: \.self) { sec in
                                let selected = appState.networkQualityMaxRuntime == sec
                                Button {
                                    appState.setNetworkQualityMaxRuntime(sec)
                                } label: {
                                    Text(L("\(sec) 秒", "\(sec)s"))
                                        .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .rounded))
                                        .foregroundStyle(selected ? .white : .secondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(
                                                    selected
                                                        ? AnyShapeStyle(Color.accentColor.gradient)
                                                        : AnyShapeStyle(isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))
                                                )
                                        )
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(TactilePillButtonStyle())
                                .disabled(isRunning)
                            }
                        }
                    }

                    // Serial & HTTP/3 Toggles
                    HStack(spacing: 14) {
                        HStack(spacing: 6) {
                            Text(L("串行测速", "Serial Mode"))
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Toggle("", isOn: Binding(
                                get: { appState.networkQualitySerial },
                                set: { appState.setNetworkQualitySerial($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .disabled(isRunning)
                        }
                        .frame(maxWidth: .infinity)

                        HStack(spacing: 6) {
                            Text("HTTP/3")
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Toggle("", isOn: Binding(
                                get: { appState.networkQualityHTTP3 },
                                set: { appState.setNetworkQualityHTTP3($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .disabled(isRunning)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    // Primary Start / Stop CTA
                    Button {
                        if isRunning {
                            stopTest()
                        } else {
                            startTest()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isRunning ? "stop.fill" : "play.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text(isRunning ? L("取消测速", "Cancel Test") : L("开始网络质量测速", "Start Network Quality Test"))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(isRunning ? Color.red : Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8.5)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(
                                    isRunning
                                        ? AnyShapeStyle(Color.red.opacity(0.15))
                                        : AnyShapeStyle(Color.accentColor.gradient)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    isRunning ? Color.red.opacity(0.32) : Color.clear,
                                    lineWidth: 0.65
                                )
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePillButtonStyle())
                }
            }

            if isRunning || progress != nil || errorMessage != nil {
                CardContainer(padding: 12, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "chart.bar.xaxis")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                            Text(L("测试结果", "Results"))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let progress {
                                Text(String(format: "%.1fs", Double(progress.elapsedMs) / 1000.0))
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let errorMessage {
                            HStack(alignment: .top, spacing: 7) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.red)
                                Text(errorMessage)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.red)
                                    .textSelection(.enabled)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.red.opacity(0.12))
                            )
                        }

                        if let progress {
                            HStack(spacing: 8) {
                                capacityTile(
                                    title: L("下载带宽", "Download"),
                                    icon: "arrow.down.left",
                                    tint: downloadTint,
                                    value: progress.downloadCapacity > 0
                                        ? SingBoxFormatters.formatBitrate(progress.downloadCapacity)
                                        : "--",
                                    pending: isRunning && !finished && phase == 1,
                                    accuracy: finished && progress.downloadCapacity > 0
                                        ? progress.downloadCapacityAccuracy
                                        : nil
                                )

                                capacityTile(
                                    title: L("上传带宽", "Upload"),
                                    icon: "arrow.up.right",
                                    tint: uploadTint,
                                    value: progress.uploadCapacity > 0
                                        ? SingBoxFormatters.formatBitrate(progress.uploadCapacity)
                                        : "--",
                                    pending: isRunning && !finished && phase == 2,
                                    accuracy: finished && progress.uploadCapacity > 0
                                        ? progress.uploadCapacityAccuracy
                                        : nil
                                )
                            }

                            VStack(spacing: 6) {
                                metricRow(
                                    label: L("空闲延迟", "Idle Latency"),
                                    value: progress.idleLatencyMs > 0 ? "\(progress.idleLatencyMs) ms" : "--",
                                    pending: false,
                                    accuracy: nil
                                )
                                metricRow(
                                    label: L("下载 RPM", "Download RPM"),
                                    value: progress.downloadRPM > 0 ? "\(progress.downloadRPM)" : "--",
                                    pending: isRunning && !finished && phase == 1,
                                    accuracy: finished && progress.downloadRPM > 0
                                        ? progress.downloadRPMAccuracy
                                        : nil
                                )
                                metricRow(
                                    label: L("上传 RPM", "Upload RPM"),
                                    value: progress.uploadRPM > 0 ? "\(progress.uploadRPM)" : "--",
                                    pending: isRunning && !finished && phase == 2,
                                    accuracy: finished && progress.uploadRPM > 0
                                        ? progress.uploadRPMAccuracy
                                        : nil
                                )
                            }
                        } else if isRunning {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(L("正在获取测速配置并建立连接…", "Fetching test config and connecting…"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .onDisappear {
            stopTest()
        }
    }

    private func capacityTile(
        title: String,
        icon: String,
        tint: Color,
        value: String,
        pending: Bool,
        accuracy: Int32?
    ) -> some View {
        let isDark = colorScheme == .dark
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                IconSquircleBadge(systemImage: icon, tint: tint, size: 22, iconSize: 10)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if pending {
                    ProgressView()
                        .controlSize(.mini)
                } else if let accuracy {
                    PillBadge(
                        text: SingBoxFormatters.accuracyDescription(accuracy),
                        tint: SingBoxFormatters.accuracyTone(accuracy).color
                    )
                }
            }

            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(tint.opacity(isDark ? 0.12 : 0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 0.5)
        )
    }

    private func metricRow(label: String, value: String, pending: Bool, accuracy: Int32?) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
            if pending {
                ProgressView()
                    .controlSize(.mini)
            }
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            if let accuracy {
                PillBadge(
                    text: SingBoxFormatters.accuracyDescription(accuracy),
                    tint: SingBoxFormatters.accuracyTone(accuracy).color
                )
            }
        }
    }

    private func startTest() {
        stopTest()
        let trimmedURL = appState.networkQualityConfigURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = NetworkQualityTestRequest(
            configURL: trimmedURL.isEmpty ? NetworkQualityTestRequest.defaultConfigURL : trimmedURL,
            outboundTag: outboundTag,
            serial: appState.networkQualitySerial,
            maxRuntimeSeconds: appState.networkQualityMaxRuntime,
            http3: appState.networkQualityHTTP3
        )
        guard let stream = appState.startNetworkQualityTest(request) else { return }

        isRunning = true
        progress = nil
        errorMessage = nil

        testTask = Task {
            defer {
                isRunning = false
            }
            do {
                for try await update in stream {
                    if Task.isCancelled { return }
                    progress = update
                    if !update.error.isEmpty {
                        errorMessage = update.error
                    }
                }
            } catch {
                if !Task.isCancelled {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func stopTest() {
        testTask?.cancel()
        testTask = nil
        isRunning = false
    }
}

// MARK: - STUN / NAT Diagnostic Card

private struct STUNToolCard: View {
    let appState: AppState
    let outboundTag: String
    let onPickOutbound: () -> Void

    @State private var isRunning: Bool = false
    @State private var progress: STUNTestProgress?
    @State private var errorMessage: String?
    @State private var testTask: Task<Void, Never>?
    @State private var outboundHovered: Bool = false
    @State private var copiedExternal: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark

        VStack(spacing: 10) {
            CardContainer(padding: 12, cornerRadius: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L("STUN 服务器", "STUN Server"))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if appState.stunServer != STUNTestRequest.defaultServer && !isRunning {
                                Button(L("恢复默认", "Reset")) {
                                    appState.setSTUNServer(STUNTestRequest.defaultServer)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.accentColor)
                            }
                        }

                        TextField(
                            "",
                            text: Binding(
                                get: { appState.stunServer },
                                set: { appState.setSTUNServer($0) }
                            ),
                            prompt: Text(verbatim: STUNTestRequest.defaultServer)
                                .foregroundStyle(Color(nsColor: .placeholderTextColor))
                        )
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, design: .monospaced))
                        .disabled(isRunning)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.045))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07),
                                    lineWidth: 0.5
                                )
                        )
                    }

                    outboundSelectorRow(
                        selectedTag: outboundTag,
                        disabled: isRunning,
                        hovered: $outboundHovered,
                        action: onPickOutbound
                    )

                    Button {
                        if isRunning {
                            stopTest()
                        } else {
                            startTest()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isRunning ? "stop.fill" : "play.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text(isRunning ? L("取消检测", "Cancel Test") : L("开始 STUN / NAT 检测", "Start STUN / NAT Test"))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(isRunning ? Color.red : Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8.5)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(
                                    isRunning
                                        ? AnyShapeStyle(Color.red.opacity(0.15))
                                        : AnyShapeStyle(Color.accentColor.gradient)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    isRunning ? Color.red.opacity(0.32) : Color.clear,
                                    lineWidth: 0.65
                                )
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePillButtonStyle())
                }
            }

            if isRunning || progress != nil || errorMessage != nil {
                CardContainer(padding: 12, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 6) {
                            Image(systemName: "network.badge.shield.half.filled")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                            Text(L("检测结果", "Results"))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let progress, progress.latencyMs > 0 {
                                PillBadge(
                                    text: "\(progress.latencyMs) ms",
                                    tint: DelayTone.from(delayMs: progress.latencyMs).color
                                )
                            }
                        }

                        if let errorMessage {
                            HStack(alignment: .top, spacing: 7) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.red)
                                Text(errorMessage)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.red)
                                    .textSelection(.enabled)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.red.opacity(0.12))
                            )
                        }

                        if let progress {
                            HStack(spacing: 6) {
                                Text(L("公网出口地址", "External Address"))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(progress.externalAddr.isEmpty ? "--" : progress.externalAddr)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .textSelection(.enabled)
                                if !progress.externalAddr.isEmpty {
                                    HoverIconButton(
                                        systemImage: copiedExternal ? "checkmark" : "doc.on.doc",
                                        size: 22,
                                        iconSize: 10,
                                        tint: copiedExternal ? Color(red: 0.18, green: 0.80, blue: 0.44) : .secondary,
                                        helpText: L("复制公网出口地址", "Copy external address")
                                    ) {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(progress.externalAddr, forType: .string)
                                        withAnimation(.snappy(duration: 0.2)) { copiedExternal = true }
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                                            withAnimation(.easeOut(duration: 0.2)) { copiedExternal = false }
                                        }
                                    }
                                }
                            }

                            if progress.isFinal && !progress.natTypeSupported {
                                HStack {
                                    Text(L("NAT 类型检测", "NAT Detection"))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    PillBadge(text: L("服务器不支持", "Unsupported"), tint: .secondary)
                                }
                            } else {
                                HStack {
                                    Text(L("NAT 映射", "NAT Mapping"))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if progress.natMapping > 0 {
                                        PillBadge(
                                            text: SingBoxFormatters.natMappingDescription(progress.natMapping),
                                            tint: SingBoxFormatters.natMappingTone(progress.natMapping).color
                                        )
                                    } else if isRunning {
                                        ProgressView()
                                            .controlSize(.mini)
                                    } else {
                                        Text("--")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                HStack {
                                    Text(L("NAT 过滤", "NAT Filtering"))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if progress.natFiltering > 0 {
                                        PillBadge(
                                            text: SingBoxFormatters.natFilteringDescription(progress.natFiltering),
                                            tint: SingBoxFormatters.natFilteringTone(progress.natFiltering).color
                                        )
                                    } else if isRunning {
                                        ProgressView()
                                            .controlSize(.mini)
                                    } else {
                                        Text("--")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        } else if isRunning {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(L("正在连接 STUN 服务器探测…", "Probing STUN server…"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .onDisappear {
            stopTest()
        }
    }

    private func startTest() {
        stopTest()
        let trimmedServer = appState.stunServer.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = STUNTestRequest(
            server: trimmedServer.isEmpty ? STUNTestRequest.defaultServer : trimmedServer,
            outboundTag: outboundTag
        )
        guard let stream = appState.startSTUNTest(request) else { return }

        isRunning = true
        progress = nil
        errorMessage = nil

        testTask = Task {
            defer {
                isRunning = false
            }
            do {
                for try await update in stream {
                    if Task.isCancelled { return }
                    progress = update
                    if !update.error.isEmpty {
                        errorMessage = update.error
                    }
                }
            } catch {
                if !Task.isCancelled {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func stopTest() {
        testTask?.cancel()
        testTask = nil
        isRunning = false
    }
}

// MARK: - Shared Outbound Selector Row & Drill-Down Picker

@MainActor
@ViewBuilder
private func outboundSelectorRow(
    selectedTag: String,
    disabled: Bool,
    hovered: Binding<Bool>,
    action: @escaping () -> Void
) -> some View {
    HStack(spacing: 8) {
        Text(L("出站节点", "Outbound"))
            .font(.system(size: 11.5, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
        Spacer()
        Button(action: action) {
            HStack(spacing: 5) {
                Text(selectedTag.isEmpty ? L("默认路由", "Default Route") : selectedTag)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(selectedTag.isEmpty ? Color.primary : Color.accentColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        selectedTag.isEmpty
                            ? Color.primary.opacity(hovered.wrappedValue ? 0.10 : 0.06)
                            : Color.accentColor.opacity(hovered.wrappedValue ? 0.20 : 0.13)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePillButtonStyle())
        .onHover { hovered.wrappedValue = $0 }
        .disabled(disabled)
        .frame(maxWidth: 210, alignment: .trailing)
    }
}

private struct OutboundPickerView: View {
    let appState: AppState
    let selectedTag: String
    let onSelect: (String) -> Void
    let onBack: () -> Void

    @State private var searchText: String = ""
    @State private var backHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var filteredOutbounds: [OutboundGroupItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return appState.outbounds }
        return appState.outbounds.filter { item in
            item.tag.lowercased().contains(query)
                || SingBoxFormatters.proxyDisplayType(item.type).lowercased().contains(query)
        }
    }

    var body: some View {
        let isDark = colorScheme == .dark

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(L("返回工具", "Tools"))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                isDark
                                    ? Color.white.opacity(backHovered ? 0.14 : 0.07)
                                    : Color.black.opacity(backHovered ? 0.08 : 0.04)
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactilePillButtonStyle())
                .onHover { backHovered = $0 }

                Spacer()

                Text(L("选择出站节点", "Select Outbound"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)

            GlassSearchField(placeholder: L("搜索出站名称或协议…", "Search outbound tag or protocol…"), text: $searchText)
                .padding(.horizontal, 14)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 6) {
                    outboundRow(
                        title: L("默认路由", "Default Route"),
                        subtitle: L("按 sing-box 当前路由规则自动选择", "Automatically chosen by current sing-box routing rules"),
                        delay: 0,
                        isSelected: selectedTag.isEmpty
                    ) {
                        onSelect("")
                    }

                    ForEach(filteredOutbounds) { item in
                        outboundRow(
                            title: item.tag,
                            subtitle: SingBoxFormatters.proxyDisplayType(item.type),
                            delay: item.urlTestDelay,
                            isSelected: selectedTag == item.tag
                        ) {
                            onSelect(item.tag)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
        }
    }

    private func outboundRow(
        title: String,
        subtitle: String,
        delay: Int32,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isDark = colorScheme == .dark
        return Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if delay > 0 {
                    let tone = DelayTone.from(delayMs: delay)
                    PillBadge(text: "\(delay)ms", tint: tone.color)
                }

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(isDark ? 0.20 : 0.12)
                            : (isDark ? Color.white.opacity(0.06) : Color.white.opacity(0.66))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? Color.accentColor.opacity(0.55)
                            : (isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)),
                        lineWidth: isSelected ? 1 : 0.55
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePillButtonStyle())
    }
}

import SwiftUI
import AppKit

extension Color {
    init(hex: String) {
        self.init(NSColor(hex: hex))
    }

    /// 供 ColorPicker 回写：取 sRGB 分量转 6 位 hex
    var hexString: String {
        let c = NSColor(self).usingColorSpace(.deviceRGB) ?? NSColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: nil)
        return String(format: "%02X%02X%02X",
                      Int((r * 255).rounded()),
                      Int((g * 255).rounded()),
                      Int((b * 255).rounded()))
    }
}

extension Notification.Name {
    static let openSettings = Notification.Name("SSHMenuMeter.openSettings")
    static let closeSettings = Notification.Name("SSHMenuMeter.closeSettings")
}

private let meterInk = Color(hex: "4B4D55")
private let meterIcon = Color(hex: "7A7C84")

/// 当前强调色：预设 / 自定义 / 跟随 macOS 系统强调色
private var meterAccent: Color {
    ThemeStore.shared.accent
}

struct Sparkline: View {
    let values: [Double]
    var color: Color = meterAccent

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                Rectangle()
                    .fill(Color(hex: "D8D8DC").opacity(0.7))
                    .frame(height: 1)
                if values.count > 1 {
                    let ceiling = max(100.0, values.max() ?? 100)
                    let points = values.enumerated().map { i, v -> CGPoint in
                        CGPoint(
                            x: CGFloat(i) / CGFloat(values.count - 1) * w,
                            y: h - 2 - CGFloat(min(v, ceiling) / ceiling) * (h - 5)
                        )
                    }
                    Path { path in
                        path.move(to: points[0])
                        for p in points.dropFirst() { path.addLine(to: p) }
                    }
                    .stroke(color, lineWidth: 1.4)
                    .animation(.linear(duration: 0.2), value: values.count)
                }
            }
        }
        .frame(width: 78, height: 26)
    }
}

struct MonitorView: View {
    @EnvironmentObject var collector: SSHCollector
    @ObservedObject private var theme = ThemeStore.shared

    private func gb(_ mb: Double) -> String {
        String(format: "%.1f", mb / 1024.0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("运行环境")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(meterInk)
                Spacer(minLength: 6)
                Text(collector.hostName)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Divider().padding(.vertical, 9)

            if let s = collector.sample {
                metricRow(
                    icon: "cpu",
                    title: "CPU",
                    value: "\(Int(s.cpu.rounded()))%",
                    valueColor: meterInk,
                    lines: ["内存 \(gb(s.memUsedMB)) / \(gb(s.memTotalMB)) GB"],
                    history: collector.cpuHistory
                )

                ForEach(s.gpus) { g in
                    Divider().padding(.vertical, 8)
                    metricRow(
                        icon: "square.stack.3d.up.fill",
                        title: "GPU \(g.index)",
                        value: "\(Int(g.utilization.rounded()))%",
                        valueColor: meterAccent,
                        lines: [
                            "\(g.name) · \(Int(g.temperature.rounded()))°C",
                            "显存 \(gb(g.memoryUsedMB)) / \(gb(g.memoryTotalMB)) GB"
                        ],
                        history: collector.gpuHistory[g.index] ?? []
                    )
                }
            } else {
                metricRow(
                    icon: "cpu",
                    title: "CPU",
                    value: "--%",
                    valueColor: meterInk,
                    lines: ["等待采样…"],
                    history: []
                )
                Text(collector.status)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .padding(.top, 10)
            }

            Divider().padding(.top, 12).padding(.bottom, 9)

            HStack(alignment: .center, spacing: 12) {
                Text("整机指标包含其他进程。")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)

                Spacer()

                Button {
                    NotificationCenter.default.post(name: .openSettings, object: nil)
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundColor(meterAccent)
                .help("设置")

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .help("退出")
            }
        }
        .padding(14)
        .frame(width: 344, alignment: .leading)
        .background(Color.white)
    }

    private func metricRow(
        icon: String,
        title: String,
        value: String,
        valueColor: Color,
        lines: [String],
        history: [Double]
    ) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(meterIcon)
                .frame(width: 18, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(meterInk)
                        .frame(width: 46, alignment: .leading)
                    Text(value)
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundColor(valueColor)
                        .frame(width: 44, alignment: .trailing)
                }
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 4)
            Sparkline(values: history, color: meterAccent)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var theme = ThemeStore.shared
    @State private var launchAtLogin = LoginService.isEnabled
    @State private var alias = ""
    @State private var user = "root"
    @State private var address = ""
    @State private var port = "22"
    @State private var identity = ""
    @State private var message = ""
    @State private var search = ""

    private var filteredConfigHosts: [SSHHost] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appState.configHosts }
        return appState.configHosts.filter {
            $0.alias.lowercased().contains(q)
                || $0.detail.lowercased().contains(q)
                || $0.target.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            topHeader
            Divider()
            preferencesSection
            Divider()
            configSection
            manualSection
            Divider()
            formGrid
            actionRow
        }
        .padding(14)
        .frame(width: 480, alignment: .top)
        .background(Color(NSColor.windowBackgroundColor))
        .cornerRadius(12)
    }

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            displayModeRow
            accentColorRow
            launchRow
        }
    }

    private var accentColorRow: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("强调色")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 62, alignment: .leading)
            ForEach(ThemeStore.presets, id: \.hex) { preset in
                Button {
                    theme.selection = preset.hex
                } label: {
                    ZStack {
                        Circle()
                            .fill(preset.hex == "system"
                                  ? Color(NSColor.controlAccentColor)
                                  : Color(hex: preset.hex))
                            .frame(width: 19, height: 19)
                        if theme.selection == preset.hex {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(preset.label)
            }
            ColorPicker("", selection: Binding(
                get: { theme.isSystem ? Color(NSColor.controlAccentColor) : Color(hex: theme.selection) },
                set: { theme.selection = $0.hexString }
            ))
            .frame(width: 26, height: 22)
            .help("自定义颜色")
            Spacer(minLength: 0)
        }
    }

    private var launchRow: some View {
        HStack(spacing: 10) {
            Text("开机自启")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 62, alignment: .leading)
            Toggle("", isOn: $launchAtLogin)
                .toggleStyle(.switch)
                .labelsHidden()
                .onChange(of: launchAtLogin) { newValue in
                    if !LoginService.set(newValue) { launchAtLogin = !newValue }
                }
            Spacer(minLength: 0)
        }
    }

    private var topHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(meterAccent.opacity(0.13))
                Image(systemName: "server.rack")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(meterAccent)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text("SSH 连接")
                    .font(.system(size: 15, weight: .semibold))
                Text("读取本机 ~/.ssh/config，沿用全部连接参数")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                NotificationCenter.default.post(name: .closeSettings, object: nil)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 20, height: 20)
                    .background(Color.secondary.opacity(0.09))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("关闭")
        }
    }

    private var displayModeRow: some View {
        HStack(spacing: 10) {
            Text("菜单栏显示")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 62, alignment: .leading)
            Picker("", selection: $appState.menuBarMode) {
                ForEach(MenuBarMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var configSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("~/.ssh/config 中的主机")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button("刷新") { appState.refreshConfig() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundColor(meterAccent)
                Button("编辑 config") { openConfig() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundColor(meterAccent)
            }

            searchField

            hostListContainer(height: 118) {
                let hosts = filteredConfigHosts
                if hosts.isEmpty {
                    emptyText(search.isEmpty ? "未读取到主机，请检查 ~/.ssh/config" : "没有匹配的主机")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(hosts) { h in
                                HostRowView(host: h, deletable: false)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 5)
                    }
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
            TextField("搜索主机别名 / 地址", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 1)
        )
    }

    private func hostListContainer<Content: View>(
        height: CGFloat, @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.022))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 1)
            )
            .clipped()
    }

    private var manualSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("手动添加（可选）")
                .font(.system(size: 12, weight: .semibold))
            if appState.manualHosts.isEmpty {
                emptyText("暂无手动添加的主机")
                    .padding(.vertical, 2)
            } else {
                hostListContainer(height: 62) {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(appState.manualHosts) { h in
                                HostRowView(host: h, deletable: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 5)
                    }
                }
            }
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .allowsHitTesting(false)
    }

    private var formGrid: some View {
        VStack(spacing: 6) {
            fieldRow("名称", placeholder: "例如：训练机 A", text: $alias)
            fieldRow("地址", placeholder: "host.example.com 或 IP", text: $address)
            HStack(spacing: 10) {
                fieldRow("用户", placeholder: "root", text: $user, width: 130)
                fieldRow("端口", placeholder: "22", text: $port, width: 130)
                Spacer()
            }
            fieldRow("密钥", placeholder: "可选，如 ~/.ssh/id_ed25519", text: $identity)
        }
        .font(.system(size: 12))
        .textFieldStyle(.roundedBorder)
    }

    private func fieldRow(
        _ label: String,
        placeholder: String,
        text: Binding<String>,
        width: CGFloat? = nil
    ) -> some View {
        HStack(spacing: 10) {
            Text(label).frame(width: 42, alignment: .leading)
            TextField(placeholder, text: text).frame(width: width)
        }
    }

    private var actionRow: some View {
        HStack {
            Button("添加并连接") { addHost() }
                .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Spacer()
        }
    }

    private func addHost() {
        let h = SSHHost(
            alias: alias.isEmpty ? address : alias,
            user: user.isEmpty ? "root" : user,
            address: address.trimmingCharacters(in: .whitespaces),
            port: Int(port) ?? 22,
            identityFile: identity.trimmingCharacters(in: .whitespaces)
        )
        appState.addManual(h)
        alias = ""
        address = ""
        identity = ""
        message = "已添加并连接"
    }

    private func openConfig() {
        let path = SSHConfigLoader.path
        if !FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.createDirectory(
                atPath: (path as NSString).deletingLastPathComponent,
                withIntermediateDirectories: true
            )
            try? "".write(toFile: path, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
}

/// 主机列表行：选中态、hover 高亮与操作按钮
private struct HostRowView: View {
    @EnvironmentObject var appState: AppState
    @State private var hovering = false

    let host: SSHHost
    let deletable: Bool

    private var active: Bool { host.target == appState.activeTarget }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 12))
                .foregroundColor(active ? meterAccent : .secondary.opacity(0.65))
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 1) {
                Text(host.alias)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text(host.detail)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if active {
                Text("使用中")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(meterAccent)
            } else {
                Button("连接") { appState.select(host) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(meterAccent)
            }
            if deletable {
                Button { appState.remove(host) } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(active ? meterAccent.opacity(0.11)
                      : (hovering ? Color.primary.opacity(0.05) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

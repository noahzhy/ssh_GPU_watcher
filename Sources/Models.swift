import Foundation
import AppKit
import SwiftUI
import ServiceManagement
import Darwin

/// 开机自启（macOS 13+ SMAppService）
enum LoginService {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }
}

extension NSColor {
    convenience init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(srgbRed: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  alpha: 1)
    }
}

/// 全局强调色设置：预设 / 自定义 / 跟随系统，持久化到 UserDefaults
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    private let key = "sshmenumeter.accent.v1"

    @Published var selection: String {
        didSet { UserDefaults.standard.set(selection, forKey: key) }
    }

    init() {
        selection = UserDefaults.standard.string(forKey: key) ?? "system"
    }

    var isSystem: Bool { selection == "system" }

    var accent: Color {
        isSystem ? Color(NSColor.controlAccentColor) : Color(NSColor(hex: selection))
    }

    var nsAccent: NSColor {
        isSystem ? NSColor.controlAccentColor : NSColor(hex: selection)
    }

    static let presets: [(label: String, hex: String)] = [
        ("系统", "system"),
        ("蓝", "0A84FF"),
        ("紫", "BF5AF2"),
        ("粉", "FF375F"),
        ("橙", "FF9F0A"),
        ("绿", "30D158")
    ]
}

struct GPUMetric: Identifiable {
    let index: Int
    let name: String
    let utilization: Double
    let temperature: Double
    let memoryUsedMB: Double
    let memoryTotalMB: Double
    var id: Int { index }
}

struct Sample {
    let time: Date
    let cpu: Double
    let memUsedMB: Double
    let memTotalMB: Double
    let gpus: [GPUMetric]
}

struct SSHHost: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var alias: String
    var user: String = ""
    var address: String = ""
    var port: Int = 22
    var identityFile: String = ""
    var fromConfig: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, alias, user, address, port, identityFile, fromConfig
    }

    init(
        alias: String,
        user: String = "",
        address: String = "",
        port: Int = 22,
        identityFile: String = "",
        fromConfig: Bool = false,
        id: UUID = UUID()
    ) {
        self.id = id
        self.alias = alias
        self.user = user
        self.address = address
        self.port = port
        self.identityFile = identityFile
        self.fromConfig = fromConfig
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        alias = try c.decodeIfPresent(String.self, forKey: .alias) ?? ""
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? ""
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 22
        identityFile = try c.decodeIfPresent(String.self, forKey: .identityFile) ?? ""
        fromConfig = try c.decodeIfPresent(Bool.self, forKey: .fromConfig) ?? false
    }

    /// 真正传给 ssh 的目标：config 主机直接用别名，让 ssh 自己解析全部参数
    var target: String {
        if fromConfig { return alias }
        return user.isEmpty ? address : "\(user)@\(address)"
    }

    var detail: String {
        if fromConfig {
            if address.isEmpty && user.isEmpty { return "~/.ssh/config" }
            if address.isEmpty { return "\(user) · ~/.ssh/config" }
            if user.isEmpty { return "\(address) · ~/.ssh/config" }
            return "\(user)@\(address) · ~/.ssh/config"
        }
        return "\(user)@\(address):\(port)"
    }
}

enum SSHConfigLoader {
    static let path = (NSString(string: "~/.ssh/config")).expandingTildeInPath

    static func load() -> [SSHHost] {
        var result: [SSHHost] = []
        var patterns: [String] = []
        var hostname = ""
        var user = ""
        var port = 22

        func flush() {
            for pattern in patterns where isValidPattern(pattern) {
                result.append(SSHHost(
                    alias: pattern,
                    user: user,
                    address: hostname,
                    port: port,
                    fromConfig: true
                ))
            }
            patterns = []
            hostname = ""
            user = ""
            port = 22
        }

        for raw in readRecursive(path) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let key = parts.first else { continue }
            switch key.lowercased() {
            case "host":
                flush()
                patterns = Array(parts.dropFirst())
            case "hostname":
                hostname = parts.dropFirst().first ?? ""
            case "user":
                user = parts.dropFirst().first ?? ""
            case "port":
                port = Int(parts.dropFirst().first ?? "") ?? 22
            default:
                break
            }
        }
        flush()

        var seen = Set<String>()
        return result.filter { seen.insert($0.alias).inserted }
    }

    private static func isValidPattern(_ s: String) -> Bool {
        !s.isEmpty && !s.contains("*") && !s.contains("?") && !s.hasPrefix("!")
    }

    private static func readRecursive(_ path: String, depth: Int = 0) -> [String] {
        guard depth < 4,
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }

        var lines: [String] = []
        for raw in text.split(separator: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("include ") {
                let pattern = String(trimmed.dropFirst("include ".count)).trimmingCharacters(in: .whitespaces)
                for included in expandGlob(pattern) {
                    lines += readRecursive(included, depth: depth + 1)
                }
            } else {
                lines.append(String(raw))
            }
        }
        return lines
    }

    private static func expandGlob(_ pattern: String) -> [String] {
        let expanded = (pattern as NSString).expandingTildeInPath
        var g = glob_t()
        defer { globfree(&g) }
        guard glob(expanded, 0, nil, &g) == 0 else { return [] }
        return (0..<Int(g.gl_matchc)).compactMap { i in
            guard let p = g.gl_pathv[i] else { return nil }
            return String(cString: p)
        }
    }
}

enum MenuBarMode: String, CaseIterable, Identifiable {
    case text
    case graphic

    var id: String { rawValue }

    var label: String {
        switch self {
        case .text: return "文字"
        case .graphic: return "图形"
        }
    }
}

enum HostStore {
    private static let manualKey = "sshmenumeter.manualhosts.v2"
    private static let activeKey = "sshmenumeter.active.target.v1"
    private static let modeKey = "sshmenumeter.menubar.mode.v2"

    static func loadManual() -> [SSHHost] {
        guard let data = UserDefaults.standard.data(forKey: manualKey),
              let hosts = try? JSONDecoder().decode([SSHHost].self, from: data) else { return [] }
        return hosts
    }

    static func saveManual(_ hosts: [SSHHost]) {
        guard let data = try? JSONEncoder().encode(hosts) else { return }
        UserDefaults.standard.set(data, forKey: manualKey)
    }

    static func loadActiveTarget() -> String? {
        UserDefaults.standard.string(forKey: activeKey)
    }

    static func saveActiveTarget(_ target: String?) {
        if let target {
            UserDefaults.standard.set(target, forKey: activeKey)
        } else {
            UserDefaults.standard.removeObject(forKey: activeKey)
        }
    }

    static func loadMenuBarMode() -> MenuBarMode {
        guard let raw = UserDefaults.standard.string(forKey: modeKey),
              let mode = MenuBarMode(rawValue: raw) else { return .graphic }
        return mode
    }

    static func saveMenuBarMode(_ mode: MenuBarMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: modeKey)
    }
}

final class AppState: ObservableObject {
    @Published var configHosts: [SSHHost]
    @Published var manualHosts: [SSHHost] {
        didSet { HostStore.saveManual(manualHosts) }
    }
    @Published var activeTarget: String? {
        didSet { HostStore.saveActiveTarget(activeTarget) }
    }
    @Published var menuBarMode: MenuBarMode {
        didSet { HostStore.saveMenuBarMode(menuBarMode) }
    }

    var allHosts: [SSHHost] { configHosts + manualHosts }

    init() {
        configHosts = SSHConfigLoader.load()
        manualHosts = HostStore.loadManual()
        activeTarget = HostStore.loadActiveTarget()
        menuBarMode = HostStore.loadMenuBarMode()
    }

    func activeHost() -> SSHHost? {
        allHosts.first { $0.target == activeTarget }
    }

    func select(_ host: SSHHost) {
        activeTarget = host.target
    }

    func refreshConfig() {
        configHosts = SSHConfigLoader.load()
        if let target = activeTarget, !allHosts.contains(where: { $0.target == target }) {
            activeTarget = allHosts.first?.target
        }
    }

    func addManual(_ host: SSHHost) {
        manualHosts.append(host)
        activeTarget = host.target
    }

    func remove(_ host: SSHHost) {
        manualHosts.removeAll { $0.target == host.target }
        if activeTarget == host.target { activeTarget = allHosts.first?.target }
    }
}

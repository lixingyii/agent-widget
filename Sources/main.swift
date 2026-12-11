import SwiftUI
import AppKit
import Combine
import IOKit.ps

// 数据目录：采集脚本把 Claude / Gemini 额度写到这里
let dataDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agent-widget")

struct Ring: Identifiable {
    let id: String
    let label: String
    let symbol: String
    let pct: Double?      // 剩余百分比，nil = 还没有数据
    let color: Color
    let sub: String       // 重置倒计时 / 充电状态
}

let clay = Color(red: 0.85, green: 0.47, blue: 0.34)     // Claude 陶土橙
let geminiBlue = Color(red: 0.30, green: 0.55, blue: 0.96)
let codexSilver = Color(red: 0.86, green: 0.88, blue: 0.92)  // ChatGPT 黑白配色，用浅银灰
let claudeSymbol = "claude"                                  // 自定义矢量绘制 Claude 官方图标
let geminiSymbol = "gemini"                                  // 自定义矢量绘制 Gemini 官方图标
let codeSymbol = "chatgpt"                                   // 自定义矢量绘制 ChatGPT 官方图标
let appleGreen = Color(red: 0.19, green: 0.82, blue: 0.35)
let lowRed = Color(red: 1.0, green: 0.27, blue: 0.23)

enum DisplayMode: String {
    case both
    case menubar
    case desktop

    var title: String {
        switch self {
        case .both: return "同时显示（状态栏 + 桌面）"
        case .menubar: return "仅状态栏面板"
        case .desktop: return "仅桌面小组件"
        }
    }
}

enum StatusBarStyle: String {
    case iconAndPercent
    case iconOnly

    var title: String {
        switch self {
        case .iconAndPercent: return "图标 + 最低额度"
        case .iconOnly: return "仅图标"
        }
    }
}

enum DesktopCorner {
    case topLeft, topRight, bottomLeft, bottomRight
}

final class WidgetSettings: ObservableObject {
    @Published var mode: DisplayMode = .both
    @Published var locked: Bool = false
    @Published var gridSnap: Bool = true
    @Published var statusBarStyle: StatusBarStyle = .iconAndPercent
    @Published var liquidGlassWhenUnfocused: Bool = true
    @Published var isDesktopFocused: Bool = true

    var isLiquidGlass: Bool { liquidGlassWhenUnfocused && !isDesktopFocused }

    private let configURL = dataDir.appendingPathComponent("config.json")

    init() {
        load()
    }

    func load() {
        guard let d = try? Data(contentsOf: configURL),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        if let m = o["mode"] as? String, let parsed = DisplayMode(rawValue: m) { mode = parsed }
        if let l = o["locked"] as? Bool { locked = l }
        if let g = o["gridSnap"] as? Bool { gridSnap = g }
        if let s = o["statusBarStyle"] as? String, let parsed = StatusBarStyle(rawValue: s) { statusBarStyle = parsed }
        if let lg = o["liquidGlassWhenUnfocused"] as? Bool { liquidGlassWhenUnfocused = lg }
    }

    // 读取现有 config.json 并合并写回，保留用户手动配置的 show 等字段
    func save() {
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        var obj: [String: Any] = [:]
        if let d = try? Data(contentsOf: configURL),
           let existing = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            obj = existing
        }
        obj["mode"] = mode.rawValue
        obj["locked"] = locked
        obj["gridSnap"] = gridSnap
        obj["statusBarStyle"] = statusBarStyle.rawValue
        obj["liquidGlassWhenUnfocused"] = liquidGlassWhenUnfocused
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: configURL, options: .atomic)
        }
    }
}

final class WidgetModel: ObservableObject {
    @Published var rings: [Ring] = []
    @Published var isFetching = false
    @Published var lastUpdated: Date?
    private var timer: Timer?
    private var fetchTimer: Timer?

    var aiRings: [Ring] { rings.filter { $0.id != "mac" } }
    var lowestAIPct: Double? { aiRings.compactMap(\.pct).min() }

    init() {
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.reload() }
        // 每分钟主动查一次额度（fetcher.py 自己会控制各接口的查询频率）
        runFetcher()
        fetchTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.runFetcher() }
    }

    func runFetcher(force: Bool = false) {
        let script = dataDir.appendingPathComponent("fetcher.py").path
        guard !isFetching, FileManager.default.fileExists(atPath: script) else { return }
        isFetching = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.arguments = force ? [script, "--force"] : [script]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
            DispatchQueue.main.async {
                self?.isFetching = false
                self?.lastUpdated = Date()
                self?.reload()
            }
        }
    }

    private func readJSON(_ name: String) -> [String: Any]? {
        guard let d = try? Data(contentsOf: dataDir.appendingPathComponent(name)),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return o
    }

    private func battery() -> (Double?, Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, false) }
        for ps in list {
            if let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
               let cur = d[kIOPSCurrentCapacityKey] as? Int,
               let mx = d[kIOPSMaxCapacityKey] as? Int, mx > 0 {
                let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
                return (Double(cur) * 100 / Double(mx), onAC)
            }
        }
        return (nil, false)
    }

    private func countdown(_ t: Double?) -> String {
        guard let t else { return "" }
        let s = Int(t - Date().timeIntervalSince1970)
        if s <= 0 { return "已重置" }
        let h = s / 3600, m = (s % 3600) / 60
        if h >= 24 { return "\(h / 24)天\(h % 24)时后" }
        if h > 0 { return "\(h)时\(m)分后" }
        return "\(m)分后"
    }

    private func num(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let s = v as? String { return Double(s) }
        return nil
    }

    private func parseDate(_ s: String) -> Double? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d.timeIntervalSince1970 }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)?.timeIntervalSince1970
    }

    // Claude：used_percentage + resets_at（Unix 秒）
    private func claudeRing(_ key: String, label: String) -> Ring {
        let w = (readJSON("claude.json")?[key]) as? [String: Any]
        let reset = num(w?["resets_at"])
        var pct: Double? = nil
        if let used = num(w?["used_percentage"]) {
            pct = (reset ?? .infinity) < Date().timeIntervalSince1970 ? 100 : max(0, 100 - used)
        }
        return Ring(id: "c-\(key)", label: label, symbol: claudeSymbol, pct: pct, color: clay, sub: countdown(reset))
    }

    // Gemini（Antigravity CLI）：quota 按桶 ID 存 remaining_fraction / reset_time / reset_in_seconds
    private func geminiRing(match: [String], label: String, id: String) -> Ring {
        let g = readJSON("gemini.json")
        let updated = num(g?["updated"]) ?? 0
        let quota = (g?["quota"] as? [String: Any]) ?? [:]
        let keys = quota.keys.sorted()
        let pick = keys.first { k in let l = k.lowercased(); return l.contains("gemini") && match.contains { l.contains($0) } }
            ?? keys.first { k in let l = k.lowercased(); return match.contains { l.contains($0) } }
        var pct: Double? = nil
        var reset: Double? = nil
        if let k = pick, let b = quota[k] as? [String: Any] {
            if let f = num(b["remaining_fraction"]) { pct = f * 100 }
            if let e = num(b["reset_epoch"]) { reset = e }
            else if let s = b["reset_time"] as? String { reset = parseDate(s) }
            else if let r = num(b["reset_time"]) { reset = r > 1e12 ? r / 1000 : r }
            else if let r = num(b["reset_in_seconds"]) { reset = updated + r }
            // 本地服务偶尔给出已经过去的重置时间，这时以剩余比例为准，只是不显示倒计时
            if let r = reset, r < Date().timeIntervalSince1970 { reset = nil }
        }
        return Ring(id: id, label: label, symbol: geminiSymbol, pct: pct, color: geminiBlue, sub: countdown(reset))
    }

    // Codex（ChatGPT）：格式同 Claude；没有 codex.json 或该窗口不存在（免费账号可能只有一个窗口）就不显示
    private func codexRing(_ key: String, label: String) -> Ring? {
        guard let w = (readJSON("codex.json")?[key]) as? [String: Any], let used = num(w["used_percentage"]) else { return nil }
        let reset = num(w["resets_at"])
        let pct = (reset ?? .infinity) < Date().timeIntervalSince1970 ? 100 : max(0, 100 - used)
        return Ring(id: "x-\(key)", label: label, symbol: codeSymbol,
                    pct: pct, color: codexSilver, sub: countdown(reset))
    }

    // 显示哪几家：~/.agent-widget/config.json 写 {"show": ["mac", "claude", "codex"]} 可以手动指定（按写的顺序）；
    // 没有这个文件就自动：哪家有数据显示哪家，再加上 Mac 电量。一家数据都没有（刚装好）就三家都显示“—”。
    func reload() {
        let (bat, onAC) = battery()
        let mac = Ring(id: "mac", label: "Mac", symbol: onAC ? "bolt.fill" : "laptopcomputer", pct: bat, color: appleGreen, sub: onAC ? "充电中" : "")
        let claude = [claudeRing("five_hour", label: "Claude 5h"), claudeRing("seven_day", label: "Claude 7天")]
        let gemini = [geminiRing(match: ["5h", "five"], label: "Gemini 5h", id: "g-5h"),
                      geminiRing(match: ["week", "7d"], label: "Gemini 周", id: "g-week")]
        let codexReal = [codexRing("five_hour", label: "Codex 5h"), codexRing("weekly", label: "Codex 周")].compactMap { $0 }
        let codex = codexReal.isEmpty
            ? [Ring(id: "x-five_hour", label: "Codex 5h", symbol: codeSymbol, pct: nil, color: codexSilver, sub: ""),
               Ring(id: "x-weekly", label: "Codex 周", symbol: codeSymbol, pct: nil, color: codexSilver, sub: "")]
            : codexReal
        let groups: [String: [Ring]] = ["claude": claude, "gemini": gemini, "codex": codex]
        let has: [String: Bool] = ["claude": claude.contains { $0.pct != nil },
                                   "gemini": gemini.contains { $0.pct != nil },
                                   "codex": !codexReal.isEmpty]
        let all = ["claude", "gemini", "codex"]
        let want = ((readJSON("config.json")?["show"] as? [String]) ?? []).map { $0.lowercased() }
        var order = want.filter { groups[$0] != nil }
        var showMac = want.contains("mac")
        if order.isEmpty && !showMac {
            showMac = true
            order = all.filter { has[$0] == true }
            if order.isEmpty { order = all }
        }
        rings = (showMac ? [mac] : []) + order.flatMap { groups[$0] ?? [] }
    }
}

let widgetCornerRadius: CGFloat = 22
let nativeCellPitch: CGFloat = 180        // macOS 原生小组件网格步进（Small 180×180，Medium 360×180）
let nativeEdgeMargin: CGFloat = 16        // macOS 原生小组件屏幕边距与卡片间距
let nativeMediumWidth: CGFloat = 344      // 2×180 - 16：与天气/提醒事项中等小组件完全同宽
let nativeWideWidth: CGFloat = 524        // 3×180 - 16：6~7 环时占 3 格宽，仍与系统网格对齐
let nativeWidgetHeight: CGFloat = 164     // 1×180 - 16：与天气/提醒事项中等小组件完全同高

/// OpenAI / ChatGPT 官方 24×24 矢量图标（需搭配 even-odd 填充规则以正确镂空内部花瓣与六边形）
struct ChatGPTLogoShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let ox = rect.midX - side / 2
        let oy = rect.midY - side / 2
        let s = side / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * s, y: oy + y * s)
        }
        var p = Path()
        p.move(to: pt(22.282, 9.821))
        p.addCurve(to: pt(21.766, 4.910), control1: pt(22.825, 8.186), control2: pt(22.637, 6.397))
        p.addCurve(to: pt(15.256, 2.010), control1: pt(20.457, 2.632), control2: pt(17.826, 1.460))
        p.addCurve(to: pt(9.492, 0.131), control1: pt(13.808, 0.400), control2: pt(11.611, -0.317))
        p.addCurve(to: pt(4.981, 4.182), control1: pt(7.373, 0.579), control2: pt(5.653, 2.123))
        p.addCurve(to: pt(0.983, 7.082), control1: pt(3.293, 4.528), control2: pt(1.836, 5.585))
        p.addCurve(to: pt(1.726, 14.178), control1: pt(-0.340, 9.357), control2: pt(-0.040, 12.227))
        p.addCurve(to: pt(2.237, 19.089), control1: pt(1.181, 15.812), control2: pt(1.367, 17.602))
        p.addCurve(to: pt(8.751, 21.989), control1: pt(3.547, 21.369), control2: pt(6.180, 22.541))
        p.addCurve(to: pt(13.260, 24.000), control1: pt(9.895, 23.277), control2: pt(11.538, 24.010))
        p.addCurve(to: pt(19.032, 19.794), control1: pt(15.894, 24.002), control2: pt(18.227, 22.302))
        p.addCurve(to: pt(23.029, 16.894), control1: pt(20.719, 19.447), control2: pt(22.176, 18.391))
        p.addCurve(to: pt(22.282, 9.821), control1: pt(24.337, 14.623), control2: pt(24.035, 11.769))
        p.closeSubpath()
        p.move(to: pt(13.260, 22.429))
        p.addCurve(to: pt(10.383, 21.388), control1: pt(12.209, 22.431), control2: pt(11.190, 22.062))
        p.addLine(to: pt(10.525, 21.308))
        p.addLine(to: pt(15.304, 18.550))
        p.addCurve(to: pt(15.696, 17.869), control1: pt(15.546, 18.408), control2: pt(15.695, 18.149))
        p.addLine(to: pt(15.696, 11.132))
        p.addLine(to: pt(17.716, 12.300))
        p.addCurve(to: pt(17.754, 12.352), control1: pt(17.737, 12.310), control2: pt(17.751, 12.330))
        p.addLine(to: pt(17.754, 17.935))
        p.addCurve(to: pt(13.260, 22.429), control1: pt(17.749, 20.415), control2: pt(15.740, 22.424))
        p.closeSubpath()
        p.move(to: pt(3.599, 18.304))
        p.addCurve(to: pt(3.065, 15.290), control1: pt(3.072, 17.393), control2: pt(2.883, 16.326))
        p.addLine(to: pt(3.207, 15.375))
        p.addLine(to: pt(7.990, 18.134))
        p.addCurve(to: pt(8.770, 18.134), control1: pt(8.231, 18.275), control2: pt(8.529, 18.275))
        p.addLine(to: pt(14.613, 14.765))
        p.addLine(to: pt(14.613, 17.097))
        p.addCurve(to: pt(14.580, 17.159), control1: pt(14.612, 17.122), control2: pt(14.600, 17.145))
        p.addLine(to: pt(9.740, 19.950))
        p.addCurve(to: pt(3.599, 18.304), control1: pt(7.589, 21.189), control2: pt(4.842, 20.452))
        p.closeSubpath()
        p.move(to: pt(2.341, 7.896))
        p.addCurve(to: pt(4.706, 5.923), control1: pt(2.872, 6.979), control2: pt(3.710, 6.281))
        p.addLine(to: pt(4.706, 11.600))
        p.addCurve(to: pt(5.094, 12.277), control1: pt(4.703, 11.879), control2: pt(4.851, 12.139))
        p.addLine(to: pt(10.909, 15.631))
        p.addLine(to: pt(8.889, 16.799))
        p.addCurve(to: pt(8.818, 16.799), control1: pt(8.866, 16.811), control2: pt(8.840, 16.811))
        p.addLine(to: pt(3.987, 14.013))
        p.addCurve(to: pt(2.341, 7.872), control1: pt(1.841, 12.769), control2: pt(1.105, 10.023))
        p.closeSubpath()
        p.move(to: pt(18.937, 11.751))
        p.addLine(to: pt(13.104, 8.364))
        p.addLine(to: pt(15.119, 7.200))
        p.addCurve(to: pt(15.190, 7.200), control1: pt(15.141, 7.188), control2: pt(15.168, 7.188))
        p.addLine(to: pt(20.020, 9.991))
        p.addCurve(to: pt(22.253, 14.258), control1: pt(21.528, 10.861), control2: pt(22.398, 12.523))
        p.addCurve(to: pt(19.344, 18.096), control1: pt(22.108, 15.993), control2: pt(20.975, 17.488))
        p.addLine(to: pt(19.344, 12.418))
        p.addCurve(to: pt(18.937, 11.751), control1: pt(19.335, 12.140), control2: pt(19.181, 11.886))
        p.closeSubpath()
        p.move(to: pt(20.948, 8.728))
        p.addLine(to: pt(20.806, 8.643))
        p.addLine(to: pt(16.032, 5.861))
        p.addCurve(to: pt(15.247, 5.861), control1: pt(15.790, 5.719), control2: pt(15.489, 5.719))
        p.addLine(to: pt(9.409, 9.230))
        p.addLine(to: pt(9.409, 6.897))
        p.addCurve(to: pt(9.437, 6.836), control1: pt(9.406, 6.873), control2: pt(9.417, 6.850))
        p.addLine(to: pt(14.268, 4.049))
        p.addCurve(to: pt(19.088, 4.258), control1: pt(15.779, 3.179), control2: pt(17.657, 3.260))
        p.addCurve(to: pt(20.948, 8.709), control1: pt(20.518, 5.256), control2: pt(21.243, 6.990))
        p.closeSubpath()
        p.move(to: pt(8.306, 12.863))
        p.addLine(to: pt(6.287, 11.699))
        p.addCurve(to: pt(6.248, 11.643), control1: pt(6.266, 11.687), control2: pt(6.252, 11.666))
        p.addLine(to: pt(6.248, 6.074))
        p.addCurve(to: pt(8.840, 2.005), control1: pt(6.251, 4.330), control2: pt(7.260, 2.745))
        p.addCurve(to: pt(13.624, 2.620), control1: pt(10.419, 1.266), control2: pt(12.283, 1.506))
        p.addLine(to: pt(13.482, 2.701))
        p.addLine(to: pt(8.704, 5.459))
        p.addCurve(to: pt(8.311, 6.140), control1: pt(8.462, 5.601), control2: pt(8.313, 5.860))
        p.closeSubpath()
        p.move(to: pt(9.404, 10.498))
        p.addLine(to: pt(12.006, 8.998))
        p.addLine(to: pt(14.613, 10.498))
        p.addLine(to: pt(14.613, 13.497))
        p.addLine(to: pt(12.016, 14.997))
        p.addLine(to: pt(9.409, 13.497))
        p.closeSubpath()
        return p
    }
}

/// Google Gemini 官方圆角四角星矢量图标（24×24 归一化坐标）
struct GeminiLogoShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let ox = rect.midX - side / 2
        let oy = rect.midY - side / 2
        let s = side / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * s, y: oy + y * s)
        }
        var p = Path()
        p.move(to: pt(11.452, 0.394))
        p.addCurve(to: pt(12.514, 0.405), control1: pt(11.636, -0.103), control2: pt(12.342, -0.095))
        p.addLine(to: pt(12.996, 1.804))
        p.addCurve(to: pt(21.957, 10.909), control1: pt(14.455, 6.037), control2: pt(17.748, 9.383))
        p.addLine(to: pt(23.511, 11.472))
        p.addCurve(to: pt(23.513, 12.532), control1: pt(24.006, 11.652), control2: pt(24.007, 12.351))
        p.addLine(to: pt(21.954, 13.102))
        p.addCurve(to: pt(13.136, 21.912), control1: pt(17.863, 14.600), control2: pt(14.638, 17.822))
        p.addLine(to: pt(12.526, 23.573))
        p.addCurve(to: pt(11.468, 23.575), control1: pt(12.346, 24.065), control2: pt(11.651, 24.066))
        p.addLine(to: pt(10.832, 21.860))
        p.addCurve(to: pt(2.051, 13.109), control1: pt(9.324, 17.800), control2: pt(6.116, 14.603))
        p.addLine(to: pt(0.465, 12.526))
        p.addCurve(to: pt(0.463, 11.469), control1: pt(-0.026, 12.346), control2: pt(-0.028, 11.651))
        p.addLine(to: pt(2.080, 10.867))
        p.addCurve(to: pt(10.815, 2.117), control1: pt(6.128, 9.362), control2: pt(9.318, 6.167))
        p.addLine(to: pt(11.452, 0.394))
        p.closeSubpath()
        return p
    }
}

/// Anthropic Claude 官方 24×24 放射星芒矢量图标
struct ClaudeLogoShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let ox = rect.midX - side / 2
        let oy = rect.midY - side / 2
        let s = side / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * s, y: oy + y * s)
        }
        var p = Path()
        p.move(to: pt(4.714, 15.956))
        p.addLine(to: pt(9.432, 13.308))
        p.addLine(to: pt(9.511, 13.078))
        p.addLine(to: pt(9.431, 12.950))
        p.addLine(to: pt(9.201, 12.950))
        p.addLine(to: pt(8.411, 12.902))
        p.addLine(to: pt(5.716, 12.829))
        p.addLine(to: pt(3.379, 12.732))
        p.addLine(to: pt(1.114, 12.610))
        p.addLine(to: pt(0.544, 12.489))
        p.addLine(to: pt(0.009, 11.785))
        p.addLine(to: pt(0.064, 11.432))
        p.addLine(to: pt(0.544, 11.111))
        p.addLine(to: pt(1.229, 11.171))
        p.addLine(to: pt(2.747, 11.275))
        p.addLine(to: pt(5.024, 11.432))
        p.addLine(to: pt(6.675, 11.530))
        p.addLine(to: pt(9.122, 11.785))
        p.addLine(to: pt(9.511, 11.785))
        p.addLine(to: pt(9.565, 11.627))
        p.addLine(to: pt(9.432, 11.530))
        p.addLine(to: pt(9.329, 11.432))
        p.addLine(to: pt(6.973, 9.836))
        p.addLine(to: pt(4.423, 8.148))
        p.addLine(to: pt(3.087, 7.176))
        p.addLine(to: pt(2.365, 6.685))
        p.addLine(to: pt(2.000, 6.223))
        p.addLine(to: pt(1.842, 5.215))
        p.addLine(to: pt(2.498, 4.493))
        p.addLine(to: pt(3.378, 4.553))
        p.addLine(to: pt(3.602, 4.614))
        p.addLine(to: pt(4.495, 5.300))
        p.addLine(to: pt(6.401, 6.776))
        p.addLine(to: pt(8.891, 8.609))
        p.addLine(to: pt(9.255, 8.913))
        p.addLine(to: pt(9.401, 8.809))
        p.addLine(to: pt(9.419, 8.737))
        p.addLine(to: pt(9.255, 8.463))
        p.addLine(to: pt(7.901, 6.017))
        p.addLine(to: pt(6.456, 3.527))
        p.addLine(to: pt(5.812, 2.495))
        p.addLine(to: pt(5.642, 1.876))
        p.addCurve(to: pt(5.539, 1.147), control1: pt(5.578, 1.638), control2: pt(5.543, 1.393))
        p.addLine(to: pt(6.287, 0.133))
        p.addLine(to: pt(6.700, 0.000))
        p.addLine(to: pt(7.695, 0.134))
        p.addLine(to: pt(8.115, 0.498))
        p.addLine(to: pt(8.734, 1.913))
        p.addLine(to: pt(9.735, 4.140))
        p.addLine(to: pt(11.290, 7.170))
        p.addLine(to: pt(11.745, 8.068))
        p.addLine(to: pt(11.988, 8.900))
        p.addLine(to: pt(12.078, 9.155))
        p.addLine(to: pt(12.237, 9.155))
        p.addLine(to: pt(12.237, 9.010))
        p.addLine(to: pt(12.364, 7.304))
        p.addLine(to: pt(12.601, 5.209))
        p.addLine(to: pt(12.831, 2.514))
        p.addLine(to: pt(12.911, 1.754))
        p.addLine(to: pt(13.287, 0.844))
        p.addLine(to: pt(14.034, 0.352))
        p.addLine(to: pt(14.617, 0.632))
        p.addLine(to: pt(15.097, 1.317))
        p.addLine(to: pt(15.030, 1.761))
        p.addLine(to: pt(14.744, 3.612))
        p.addLine(to: pt(14.186, 6.515))
        p.addLine(to: pt(13.821, 8.457))
        p.addLine(to: pt(14.034, 8.457))
        p.addLine(to: pt(14.277, 8.215))
        p.addLine(to: pt(15.260, 6.909))
        p.addLine(to: pt(16.912, 4.845))
        p.addLine(to: pt(17.640, 4.025))
        p.addLine(to: pt(18.490, 3.121))
        p.addLine(to: pt(19.037, 2.690))
        p.addLine(to: pt(20.069, 2.690))
        p.addLine(to: pt(20.828, 3.819))
        p.addLine(to: pt(20.488, 4.985))
        p.addLine(to: pt(19.425, 6.332))
        p.addLine(to: pt(18.545, 7.474))
        p.addLine(to: pt(17.282, 9.174))
        p.addLine(to: pt(16.492, 10.534))
        p.addLine(to: pt(16.566, 10.644))
        p.addLine(to: pt(16.754, 10.624))
        p.addLine(to: pt(19.607, 10.018))
        p.addLine(to: pt(21.149, 9.738))
        p.addLine(to: pt(22.989, 9.423))
        p.addLine(to: pt(23.821, 9.811))
        p.addLine(to: pt(23.911, 10.206))
        p.addLine(to: pt(23.584, 11.013))
        p.addLine(to: pt(21.617, 11.499))
        p.addLine(to: pt(19.310, 11.961))
        p.addLine(to: pt(15.874, 12.774))
        p.addLine(to: pt(15.831, 12.804))
        p.addLine(to: pt(15.880, 12.865))
        p.addLine(to: pt(17.428, 13.011))
        p.addLine(to: pt(18.090, 13.047))
        p.addLine(to: pt(19.710, 13.047))
        p.addLine(to: pt(22.728, 13.272))
        p.addLine(to: pt(23.518, 13.794))
        p.addLine(to: pt(23.991, 14.432))
        p.addLine(to: pt(23.911, 14.917))
        p.addLine(to: pt(22.698, 15.537))
        p.addLine(to: pt(21.058, 15.148))
        p.addLine(to: pt(17.233, 14.238))
        p.addLine(to: pt(15.923, 13.909))
        p.addLine(to: pt(15.740, 13.909))
        p.addLine(to: pt(15.740, 14.019))
        p.addLine(to: pt(16.833, 15.087))
        p.addLine(to: pt(18.836, 16.897))
        p.addLine(to: pt(21.344, 19.227))
        p.addLine(to: pt(21.471, 19.805))
        p.addLine(to: pt(21.150, 20.260))
        p.addLine(to: pt(20.810, 20.211))
        p.addLine(to: pt(18.606, 18.554))
        p.addLine(to: pt(17.756, 17.807))
        p.addLine(to: pt(15.831, 16.187))
        p.addLine(to: pt(15.704, 16.187))
        p.addLine(to: pt(15.704, 16.357))
        p.addLine(to: pt(16.147, 17.006))
        p.addLine(to: pt(18.490, 20.527))
        p.addLine(to: pt(18.612, 21.607))
        p.addLine(to: pt(18.442, 21.960))
        p.addLine(to: pt(17.835, 22.173))
        p.addLine(to: pt(17.167, 22.051))
        p.addLine(to: pt(15.795, 20.127))
        p.addLine(to: pt(14.380, 17.959))
        p.addLine(to: pt(13.239, 16.016))
        p.addLine(to: pt(13.099, 16.096))
        p.addLine(to: pt(12.425, 23.350))
        p.addLine(to: pt(12.109, 23.720))
        p.addLine(to: pt(11.381, 24.000))
        p.addLine(to: pt(10.774, 23.539))
        p.addLine(to: pt(10.452, 22.792))
        p.addLine(to: pt(10.774, 21.316))
        p.addLine(to: pt(11.162, 19.392))
        p.addLine(to: pt(11.478, 17.862))
        p.addLine(to: pt(11.763, 15.962))
        p.addLine(to: pt(11.933, 15.330))
        p.addLine(to: pt(11.921, 15.288))
        p.addLine(to: pt(11.781, 15.306))
        p.addLine(to: pt(10.349, 17.273))
        p.addLine(to: pt(8.169, 20.218))
        p.addLine(to: pt(6.445, 22.063))
        p.addLine(to: pt(6.032, 22.227))
        p.addLine(to: pt(5.316, 21.857))
        p.addLine(to: pt(5.382, 21.195))
        p.addLine(to: pt(5.783, 20.606))
        p.addLine(to: pt(8.169, 17.570))
        p.addLine(to: pt(9.608, 15.688))
        p.addLine(to: pt(10.537, 14.602))
        p.addLine(to: pt(10.531, 14.444))
        p.addLine(to: pt(10.476, 14.444))
        p.addLine(to: pt(4.138, 18.560))
        p.addLine(to: pt(3.008, 18.706))
        p.addLine(to: pt(2.523, 18.250))
        p.addLine(to: pt(2.583, 17.504))
        p.addLine(to: pt(2.814, 17.261))
        p.addLine(to: pt(4.721, 15.949))
        p.closeSubpath()
        return p
    }
}

struct RingView: View {
    let r: Ring
    var circleSize: CGFloat = 54
    var colWidth: CGFloat = 64
    var monochromeGlass: Bool = false

    var compact: Bool { circleSize < 52 }
    var tint: Color {
        guard let p = r.pct else { return .clear }
        if monochromeGlass { return Color.white.opacity(0.80) }
        return p <= 20 ? lowRed : r.color
    }
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.white.opacity(monochromeGlass ? 0.16 : 0.16), lineWidth: compact ? 5.5 : 6)
                Circle()
                    .trim(from: 0, to: CGFloat((r.pct ?? 0) / 100))
                    .stroke(tint, style: StrokeStyle(lineWidth: compact ? 5.5 : 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: r.pct)
                let iconColor = Color.white.opacity(monochromeGlass ? 0.80 : 1.0)
                switch r.symbol {
                case codeSymbol:
                    let iconSize: CGFloat = compact ? 18 : 21
                    ChatGPTLogoShape()
                        .fill(iconColor, style: FillStyle(eoFill: true))
                        .frame(width: iconSize, height: iconSize)
                case geminiSymbol:
                    let iconSize: CGFloat = compact ? 17.5 : 20.5
                    GeminiLogoShape()
                        .fill(iconColor)
                        .frame(width: iconSize, height: iconSize)
                case claudeSymbol:
                    let iconSize: CGFloat = compact ? 18 : 21
                    ClaudeLogoShape()
                        .fill(iconColor)
                        .frame(width: iconSize, height: iconSize)
                default:
                    Image(systemName: r.symbol)
                        .font(.system(size: compact ? 15 : 17, weight: .medium))
                        .foregroundStyle(iconColor)
                }
            }
            .frame(width: circleSize, height: circleSize)
            Text(r.pct.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.system(size: compact ? 14.5 : 16, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(monochromeGlass ? 0.84 : 1.0))
            Text(r.label)
                .font(.system(size: compact ? 9.5 : 10, weight: .medium))
                .foregroundStyle(.white.opacity(monochromeGlass ? 0.66 : 0.70))
                .lineLimit(1)
            Text(r.sub)
                .font(.system(size: compact ? 8.5 : 9).monospacedDigit())
                .foregroundStyle(.white.opacity(monochromeGlass ? 0.48 : 0.48))
                .lineLimit(1)
                .frame(height: 11)
        }
        .frame(width: colWidth)
        .animation(.easeInOut(duration: 0.28), value: monochromeGlass)
    }
}

struct RingsRowView: View {
    let rings: [Ring]
    var circleSize: CGFloat = 54
    var colWidth: CGFloat = 64
    var spacing: CGFloat = 8
    var monochromeGlass: Bool = false

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(rings) { r in
                RingView(r: r, circleSize: circleSize, colWidth: colWidth, monochromeGlass: monochromeGlass)
                if r.id == "mac" && rings.count > 1 {
                    Rectangle()
                        .fill(Color.white.opacity(monochromeGlass ? 0.22 : 0.14))
                        .frame(width: 0.5, height: 70)
                }
            }
        }
    }
}

struct WidgetView: View {
    @ObservedObject var model: WidgetModel
    @ObservedObject var settings: WidgetSettings

    // 与 macOS 原生 Medium（344×164）或 3 格宽（524×164）严格对齐
    private var cardWidth: CGFloat {
        model.rings.count >= 6 ? nativeWideWidth : nativeMediumWidth
    }
    private var isFiveRingCompact: Bool {
        model.rings.count == 5
    }

    var body: some View {
        let glass = settings.isLiquidGlass
        ZStack(alignment: .topTrailing) {
            RingsRowView(
                rings: model.rings,
                circleSize: isFiveRingCompact ? 48 : 54,
                colWidth: isFiveRingCompact ? 58 : 64,
                spacing: isFiveRingCompact ? 6 : (model.rings.count <= 4 ? 10 : 8),
                monochromeGlass: glass
            )
            .frame(width: cardWidth, height: nativeWidgetHeight)

            if settings.locked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(glass ? 0.36 : 0.28))
                    .padding(.top, 10)
                    .padding(.trailing, 12)
            }
        }
        .frame(width: cardWidth, height: nativeWidgetHeight)
        .background(
            RoundedRectangle(cornerRadius: widgetCornerRadius, style: .continuous)
                .fill(glass ? Color.clear : Color(white: 0.08).opacity(0.28))
        )
        .overlay(
            RoundedRectangle(cornerRadius: widgetCornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: glass
                            ? [.white.opacity(0.42), .white.opacity(0.10), .white.opacity(0.32)]
                            : [.white.opacity(0.24), .white.opacity(0.08), .white.opacity(0.12)],
                        startPoint: glass ? .topLeading : .top,
                        endPoint: glass ? .bottomTrailing : .bottom
                    ),
                    lineWidth: 0.75
                )
        )
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.28), value: glass)
    }
}

struct PopoverIconButtonStyle: ButtonStyle {
    let active: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(active || configuration.isPressed ? Color.white : Color.white.opacity(0.72))
            .frame(width: 24, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? Color.white.opacity(0.24)
                            : (active ? Color.white.opacity(0.16) : Color.white.opacity(0.06))
                    )
            )
            .contentShape(Rectangle())
    }
}

struct PopoverIconButton: View {
    let systemName: String
    let active: Bool
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
        }
        .buttonStyle(PopoverIconButtonStyle(active: active))
        .help(help)
    }
}

struct PopoverWidgetView: View {
    @ObservedObject var model: WidgetModel
    @ObservedObject var settings: WidgetSettings
    let onToggleDesktop: () -> Void
    let onOpenMenu: () -> Void

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private var footerStatus: String {
        if model.isFetching { return "刷新中…" }
        if let t = model.lastUpdated { return "\(Self.timeFormatter.string(from: t)) 更新" }
        return "每分钟自动刷新"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Agent 额度")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.90))
                Spacer(minLength: 16)
                PopoverIconButton(
                    systemName: "arrow.clockwise",
                    active: false,
                    help: "立即刷新"
                ) { model.runFetcher(force: true) }
                .disabled(model.isFetching)
                .opacity(model.isFetching ? 0.45 : 1)

                PopoverIconButton(
                    systemName: settings.mode == .both ? "macwindow.on.rectangle" : "macwindow",
                    active: settings.mode == .both,
                    help: settings.mode == .both ? "隐藏桌面小组件" : "同时在桌面显示"
                ) { onToggleDesktop() }

                PopoverIconButton(
                    systemName: "ellipsis.circle",
                    active: false,
                    help: "模式与位置设置"
                ) { onOpenMenu() }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5)

            RingsRowView(rings: model.rings)
                .padding(.horizontal, 14)
                .padding(.vertical, 14)

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)

            HStack {
                Text(footerStatus)
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.45))
                Spacer(minLength: 12)
                if settings.mode == .both && settings.locked {
                    Label("桌面已锁定", systemImage: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45))
                } else {
                    Text(settings.mode == .both ? "状态栏 + 桌面" : "仅状态栏")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        }
        .fixedSize()
    }
}

// 生成与 SwiftUI Continuous 圆角完全一致的 9-patch 遮罩图，
// 供 NSVisualEffectView.maskImage 裁剪 WindowServer 背后的毛玻璃材质与窗口阴影
func makeContinuousSquircleMask(radius: CGFloat) -> NSImage {
    let cap = ceil(radius * 1.6)
    let edge = cap * 2 + 2
    let size = NSSize(width: edge, height: edge)
    let img = NSImage(size: size, flipped: false) { rect in
        NSColor.clear.setFill()
        rect.fill()
        let path = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
        }
        return true
    }
    img.capInsets = NSEdgeInsets(top: cap, left: cap, bottom: cap, right: cap)
    img.resizingMode = .stretch
    return img
}

struct SnapPreviewOverlayView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: widgetCornerRadius, style: .continuous)
            .fill(Color.white.opacity(0.14))
            .overlay(
                RoundedRectangle(cornerRadius: widgetCornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.75), lineWidth: 1.75)
            )
    }
}

// 菜单栏矢量圆环图标：正常使用模板渲染自动适配深浅色菜单栏；任一 AI 剩余 ≤20% 时标红提醒
func makeStatusBarRingImage(pct: Double?, isLow: Bool) -> NSImage {
    let size = NSSize(width: 16, height: 16)
    let img = NSImage(size: size, flipped: false) { rect in
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let radius: CGFloat = 6.0
        let lineWidth: CGFloat = 2.0

        let trackColor: NSColor = isLow
            ? NSColor.systemRed.withAlphaComponent(0.30)
            : NSColor.black.withAlphaComponent(0.28)
        trackColor.setStroke()
        let track = NSBezierPath()
        track.lineWidth = lineWidth
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.stroke()

        let frac = max(0, min(1, (pct ?? 0) / 100))
        if frac > 0.005 {
            (isLow ? NSColor.systemRed : NSColor.black).setStroke()
            let arc = NSBezierPath()
            arc.lineWidth = lineWidth
            arc.lineCapStyle = .round
            arc.appendArc(withCenter: center, radius: radius,
                          startAngle: 90, endAngle: 90 - 360 * CGFloat(frac), clockwise: true)
            arc.stroke()
        }

        (isLow ? NSColor.systemRed : NSColor.black).setFill()
        let dotR: CGFloat = 1.6
        NSBezierPath(ovalIn: NSRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2)).fill()
        return true
    }
    img.isTemplate = !isLow
    return img
}

// 客户端实时跟踪拖动（绕过 NSHostingView 拖区为空、以及 performDrag 异步返回无法驱动落点预览的问题）
final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    var isDragAllowed: ((NSEvent) -> Bool)?
    var onDragStart: ((NSPoint) -> Void)?
    var onDragMove: (() -> Void)?
    var onDragEnd: ((NSPoint) -> Void)?
    var contextMenuProvider: (() -> NSMenu)?

    private var isTrackingDrag = false
    private var didStartDrag = false
    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = contextMenuProvider?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }

    override func mouseDown(with event: NSEvent) {
        // Control + 左键弹出右键菜单
        if event.modifierFlags.contains(.control) {
            if let menu = contextMenuProvider?() {
                NSMenu.popUpContextMenu(menu, with: event, for: self)
            }
            return
        }
        guard isDragAllowed?(event) ?? true, let window else { return }
        isTrackingDrag = true
        didStartDrag = false
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window.frame.origin
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTrackingDrag, let window else { return }
        if NSEvent.pressedMouseButtons & 1 == 0 {
            finishDrag()
            return
        }
        let cur = NSEvent.mouseLocation
        let dx = cur.x - dragStartMouse.x
        let dy = cur.y - dragStartMouse.y
        if !didStartDrag {
            guard hypot(dx, dy) >= 3 else { return }
            didStartDrag = true
            onDragStart?(dragStartOrigin)
        }
        window.setFrameOrigin(NSPoint(x: round(dragStartOrigin.x + dx), y: round(dragStartOrigin.y + dy)))
        onDragMove?()
    }

    override func mouseUp(with event: NSEvent) {
        finishDrag()
    }

    private func finishDrag() {
        guard isTrackingDrag else { return }
        isTrackingDrag = false
        if didStartDrag {
            didStartDrag = false
            onDragEnd?(dragStartOrigin)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    private let frameName = "AgentWidget"
    private let edgeMargin: CGFloat = nativeEdgeMargin
    private let cellPitch: CGFloat = nativeCellPitch

    let model = WidgetModel()
    let settings = WidgetSettings()

    // 桌面小组件窗口（聚焦深色磨砂 + 未聚焦 NotificationCenter Liquid Glass 双背景层）及拖动吸附预览框
    var window: NSWindow!
    var container: NSView!
    var darkBackdrop: NSVisualEffectView!
    var glassBackdrop: NSView!
    var host: DraggableHostingView<WidgetView>!
    var previewWindow: NSWindow!

    // 状态栏图标及下拉面板
    var statusItem: NSStatusItem?
    var popover: NSPopover!
    var popoverHost: NSHostingController<PopoverWidgetView>!
    private var globalClickMonitor: Any?
    private var lastPopoverCloseTime: TimeInterval = 0

    private var cancellables = Set<AnyCancellable>()
    private var isUserDragging = false
    private var isDodging = false
    private var cachedNativeWidgetRects: [NSRect] = []
    private var lastPreviewFrame: NSRect = .zero
    private var overlapTimer: Timer?
    private var desktopMouseDownMonitor: Any?
    private var desktopMouseUpMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var lastClickHitDesktop = false
    private var lastDesktopClickTime: TimeInterval = 0
    private var exitingShowDesktopUntil: TimeInterval = 0
    private var finderWinCountAtDesktopClick = 0

    // MARK: - macOS 原生桌面小组件网格识别与吸附

    // 读取桌面上正在显示的系统原生小组件（天气、提醒事项等）的真实卡片位置，自动避让并像素级对齐
    private func allNativeDesktopWidgetCardRects() -> [NSRect] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var rects: [NSRect] = []
        for w in list {
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            guard layer < 0,
                  owner == "通知中心" || owner == "Notification Center",
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let cx = b["X"], let cy = b["Y"], let cw = b["Width"], let ch = b["Height"],
                  cw >= 140, ch >= 140 else { continue }
            // CG 全局坐标（左上原点）-> AppKit 坐标（主屏左下原点）
            let appKitRect = NSRect(x: cx, y: primaryHeight - cy - ch, width: cw, height: ch)
            // 系统小组件窗口每侧含 8pt 留白，向内缩 8pt 即为真实可见卡片区域
            rects.append(appKitRect.insetBy(dx: 8, dy: 8))
        }
        return rects
    }

    private func activeScreenForDrag() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? window.screen
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func clampedOrigin(for frame: NSRect, in screen: NSScreen) -> NSPoint {
        let vf = screen.visibleFrame
        let minX = vf.minX + edgeMargin
        let maxX = max(minX, vf.maxX - frame.width - edgeMargin)
        let minY = vf.minY + edgeMargin
        let maxY = max(minY, vf.maxY - frame.height - edgeMargin)
        let x = min(max(frame.origin.x, minX), maxX)
        let y = min(max(frame.origin.y, minY), maxY)
        return NSPoint(x: round(x), y: round(y))
    }

    // 生成与 macOS 原生桌面小组件一致的 180×180 网格槽位（左对齐列 + 右对齐列 + 上对齐行 + 底行），并跳过已被系统小组件占用的槽位
    private func findNativeGridSlot(for frame: NSRect, in screen: NSScreen, occupied: [NSRect]? = nil) -> (origin: NSPoint, isFree: Bool) {
        let vf = screen.visibleFrame
        let minX = vf.minX + edgeMargin
        let maxX = max(minX, vf.maxX - edgeMargin - frame.width)
        let minY = vf.minY + edgeMargin
        let maxY = max(minY, vf.maxY - edgeMargin - frame.height)

        var xs: [CGFloat] = []
        var col = 0
        while true {
            let x = round(minX + CGFloat(col) * cellPitch)
            if x > maxX + 0.5 { break }
            xs.append(x)
            col += 1
        }
        // 右侧靠边对齐列（与系统在右侧停靠小组件一致）
        for rCol in 0...1 {
            let rx = round(maxX - CGFloat(rCol) * cellPitch)
            if rx >= minX - 0.5 && !xs.contains(where: { abs($0 - rx) < 4 }) {
                xs.append(rx)
            }
        }
        if xs.isEmpty { xs = [round(minX)] }

        var ys: [CGFloat] = []
        var row = 0
        while true {
            let y = round(maxY - CGFloat(row) * cellPitch)
            if y < minY - 0.5 { break }
            ys.append(y)
            row += 1
        }
        let bottomY = round(minY)
        if !ys.contains(where: { abs($0 - bottomY) < 4 }) {
            ys.append(bottomY)
        }
        if ys.isEmpty { ys = [round(maxY)] }

        let nativeRects = (occupied ?? allNativeDesktopWidgetCardRects()).filter { screen.frame.intersects($0) }
        let cx = frame.midX
        let cy = frame.midY

        var bestFree: (origin: NSPoint, dist: CGFloat)?
        var bestAny: (origin: NSPoint, dist: CGFloat)?

        for x in xs {
            for y in ys {
                let candidate = NSRect(x: x, y: y, width: frame.width, height: frame.height)
                let dist = hypot(candidate.midX - cx, candidate.midY - cy)
                if bestAny == nil || dist < bestAny!.dist {
                    bestAny = (candidate.origin, dist)
                }
                let blocked = nativeRects.contains { $0.intersects(candidate.insetBy(dx: 4, dy: 4)) }
                if !blocked && (bestFree == nil || dist < bestFree!.dist) {
                    bestFree = (candidate.origin, dist)
                }
            }
        }
        if let bestFree { return (bestFree.origin, true) }
        return (bestAny?.origin ?? clampedOrigin(for: frame, in: screen), false)
    }

    private func snappedNativeGridOrigin(for frame: NSRect, in screen: NSScreen, occupied: [NSRect]? = nil) -> NSPoint {
        findNativeGridSlot(for: frame, in: screen, occupied: occupied).origin
    }

    // 当系统原生小组件被拖到当前小组件位置上时，自动平滑让位到最近的空闲网格槽位，避免被覆盖
    private func resolveNativeWidgetOverlap(animated: Bool) {
        guard settings.mode != .menubar, !isUserDragging, !isDodging, window.isVisible else { return }
        guard let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let nativeRects = allNativeDesktopWidgetCardRects().filter { screen.frame.intersects($0) }
        guard nativeRects.contains(where: { $0.intersects(window.frame.insetBy(dx: 8, dy: 8)) }) else { return }

        let (origin, isFree) = findNativeGridSlot(for: window.frame, in: screen, occupied: nativeRects)
        guard isFree else { return }
        var target = window.frame
        target.origin = origin
        guard abs(target.origin.x - window.frame.origin.x) > 0.5
            || abs(target.origin.y - window.frame.origin.y) > 0.5 else { return }

        if animated {
            isDodging = true
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.26
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(target, display: true)
            } completionHandler: { [weak self] in
                guard let self else { return }
                self.isDodging = false
                self.window.saveFrame(usingName: self.frameName)
            }
        } else {
            window.setFrame(target, display: true)
            window.saveFrame(usingName: frameName)
        }
    }

    // MARK: - 桌面聚焦状态检测与 macOS 27 Liquid Glass 切换

    // 返回正常可见的普通窗口，以及被「显示桌面」推到屏幕边缘的窗口数量
    private func normalWindowSnapshot() -> (visible: [(owner: String, rect: NSRect)], pushedAsideCount: Int) {
        guard let primaryH = NSScreen.screens.first?.frame.height,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return ([], 0)
        }
        let screens = NSScreen.screens
        var visible: [(owner: String, rect: NSRect)] = []
        var pushedAside = 0
        for w in list {
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            guard layer == 0 else { continue }
            let alpha = w[kCGWindowAlpha as String] as? Double ?? 1
            guard alpha > 0.01 else { continue }
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            if owner == "Window Server" || owner == "Dock" || owner == "程序坞"
                || owner == "Control Center" || owner == "控制中心"
                || owner == "Notification Center" || owner == "通知中心"
                || owner == "Spotlight" || owner == "聚焦"
                || owner == "AgentWidget" { continue }
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let cx = b["X"], let cy = b["Y"], let cw = b["Width"], let ch = b["Height"],
                  cw > 120, ch > 120 else { continue }
            let rect = NSRect(x: cx, y: primaryH - cy - ch, width: cw, height: ch)
            let area = cw * ch
            let center = NSPoint(x: rect.midX, y: rect.midY)
            // 窗口中心落在任一屏幕可见区域内，或可见交集面积 ≥ 35%，才算正常窗口（Show Desktop 推走的窗口 >85% 在屏外）
            let isNormal = screens.contains { s in
                if s.visibleFrame.contains(center) { return true }
                let inter = rect.intersection(s.visibleFrame)
                return !inter.isNull && (inter.width * inter.height) / area >= 0.35
            }
            if isNormal {
                visible.append((owner, rect))
            } else {
                pushedAside += 1
            }
        }
        return (visible, pushedAside)
    }

    private func isClickToShowDesktopEnabled() -> Bool {
        // 系统默认开启「点击壁纸以显示桌面」（未写入该键时默认为 true）
        return (UserDefaults(suiteName: "com.apple.WindowManager")?.object(forKey: "EnableStandardClickToShowDesktop") as? Bool) ?? true
    }

    private func computeDesktopFocused() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let snap = normalWindowSnapshot()
        let normalWins = snap.visible

        // 1. 正在取消「显示桌面」（0ms 同步切回 Liquid Glass，与原生小组件同步）
        if now < exitingShowDesktopUntil && snap.pushedAsideCount > 0 {
            return false
        }

        // 2. 所有屏幕上都没有正常可见的应用窗口（空桌面 / 显示桌面 / F11 / 全部最小化）-> 聚焦桌面（彩色）
        if normalWins.isEmpty {
            lastClickHitDesktop = false
            return true
        }

        // 3. 刚点击空白桌面壁纸的瞬间（0ms 同步，不等显示桌面滑出动画结束）
        if lastClickHitDesktop && (now - lastDesktopClickTime < 0.45) {
            return true
        }

        // 4. 开启「点击壁纸以显示桌面」（macOS 默认）时：
        //    只要屏幕上存在正常显示的普通应用窗口，系统原生小组件就会回到 Liquid Glass——
        //    即使二次点击壁纸退出「显示桌面」后前台仍停留在访达，也不能误判回彩色！
        if isClickToShowDesktopEnabled() {
            return false
        }

        // 5. 仅当用户关闭了「点击壁纸以显示桌面」时，按前台是否为访达桌面判断
        let frontBid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if frontBid == Bundle.main.bundleIdentifier {
            return settings.isDesktopFocused
        }
        if frontBid == "com.apple.finder" {
            let finderCount = normalWins.filter { $0.owner == "访达" || $0.owner == "Finder" }.count
            if lastClickHitDesktop && finderCount <= finderWinCountAtDesktopClick {
                return true
            }
            lastClickHitDesktop = false
            let topOwner = normalWins.first?.owner ?? ""
            return topOwner != "访达" && topOwner != "Finder"
        }

        return false
    }

    private func updateDesktopFocusState(animated: Bool = true) {
        guard settings.mode != .menubar else { return }
        let focused = computeDesktopFocused()
        if settings.isDesktopFocused != focused {
            settings.isDesktopFocused = focused
        }
        applyGlassAppearance(animated: animated)
    }

    private func applyGlassAppearance(animated: Bool) {
        guard darkBackdrop != nil, glassBackdrop != nil else { return }
        let glass = settings.isLiquidGlass
        let targetDarkAlpha: CGFloat = glass ? 0 : 1
        let targetGlassAlpha: CGFloat = glass ? 1 : 0
        // 与原生 Liquid Glass 小组件一致：未聚焦透明液态玻璃态不叠加外层暗黑窗口投影
        if window.hasShadow != !glass {
            window.hasShadow = !glass
        }

        if !animated {
            darkBackdrop.isHidden = glass
            darkBackdrop.alphaValue = targetDarkAlpha
            glassBackdrop.isHidden = !glass
            glassBackdrop.alphaValue = targetGlassAlpha
            if window.hasShadow { window.invalidateShadow() }
            return
        }

        if abs(darkBackdrop.alphaValue - targetDarkAlpha) < 0.01
            && abs(glassBackdrop.alphaValue - targetGlassAlpha) < 0.01
            && darkBackdrop.isHidden == glass
            && glassBackdrop.isHidden == !glass {
            return
        }

        darkBackdrop.isHidden = false
        glassBackdrop.isHidden = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.darkBackdrop.animator().alphaValue = targetDarkAlpha
            self.glassBackdrop.animator().alphaValue = targetGlassAlpha
        } completionHandler: { [weak self] in
            guard let self else { return }
            let nowGlass = self.settings.isLiquidGlass
            self.darkBackdrop.isHidden = nowGlass
            self.glassBackdrop.isHidden = !nowGlass
            if self.window.hasShadow { self.window.invalidateShadow() }
        }
    }

    private func handleGlobalMouseDown() {
        guard settings.mode != .menubar else { return }
        let pt = NSEvent.mouseLocation
        // 忽略点在菜单栏或程序坞区域的点击
        guard NSScreen.screens.contains(where: { $0.visibleFrame.contains(pt) }) else { return }
        // 若点在状态栏弹出面板里，不影响桌面聚焦判断
        if popover.isShown, let popFrame = popover.contentViewController?.view.window?.frame, popFrame.contains(pt) {
            return
        }
        let snap = normalWindowSnapshot()
        let wins = snap.visible
        let now = ProcessInfo.processInfo.systemUptime

        if wins.isEmpty {
            lastClickHitDesktop = false
            // 若当前处于「显示桌面」（有窗口被推到边缘），点击桌面小组件之外的区域会立即退出显示桌面
            if snap.pushedAsideCount > 0 {
                let hitWidget = window.frame.contains(pt)
                    || allNativeDesktopWidgetCardRects().contains(where: { $0.contains(pt) })
                if !hitWidget {
                    exitingShowDesktopUntil = now + 0.45
                }
            }
        } else {
            exitingShowDesktopUntil = 0
            let hitNormalWindow = wins.contains { $0.rect.contains(pt) }
            let hitWidget = window.frame.contains(pt)
                || allNativeDesktopWidgetCardRects().contains(where: { $0.contains(pt) })
            // 仅点击空白桌面壁纸（既不在普通窗口内、也不在桌面小组件上）才会触发显示桌面 / 聚焦桌面
            if !hitNormalWindow && !hitWidget {
                lastClickHitDesktop = true
                lastDesktopClickTime = now
                finderWinCountAtDesktopClick = wins.filter { $0.owner == "访达" || $0.owner == "Finder" }.count
            } else {
                lastClickHitDesktop = false
            }
        }
        updateDesktopFocusState(animated: true)
    }

    private func startNativeOverlapWatcher() {
        if overlapTimer == nil {
            let t = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                self?.resolveNativeWidgetOverlap(animated: true)
                self?.updateDesktopFocusState(animated: true)
            }
            t.tolerance = 0.15
            overlapTimer = t
        }
        if desktopMouseDownMonitor == nil {
            desktopMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                self?.handleGlobalMouseDown()
            }
        }
        if desktopMouseUpMonitor == nil {
            desktopMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    self?.updateDesktopFocusState(animated: true)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                    self?.resolveNativeWidgetOverlap(animated: true)
                    self?.updateDesktopFocusState(animated: true)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    self?.resolveNativeWidgetOverlap(animated: true)
                    self?.updateDesktopFocusState(animated: true)
                }
            }
        }
        if workspaceObservers.isEmpty {
            let wsnc = NSWorkspace.shared.notificationCenter
            let o1 = wsnc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let bid = app?.bundleIdentifier
                if bid != "com.apple.finder" && bid != "com.apple.notificationcenterui" && bid != Bundle.main.bundleIdentifier {
                    self.lastClickHitDesktop = false
                }
                self.updateDesktopFocusState(animated: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    self.updateDesktopFocusState(animated: true)
                }
            }
            let o2 = wsnc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.lastClickHitDesktop = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    self?.updateDesktopFocusState(animated: true)
                }
            }
            workspaceObservers = [o1, o2]
        }
    }

    private func stopNativeOverlapWatcher() {
        overlapTimer?.invalidate()
        overlapTimer = nil
        if let monitor = desktopMouseDownMonitor {
            NSEvent.removeMonitor(monitor)
            desktopMouseDownMonitor = nil
        }
        if let monitor = desktopMouseUpMonitor {
            NSEvent.removeMonitor(monitor)
            desktopMouseUpMonitor = nil
        }
        for obs in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }

    private func updateSnapPreview() {
        guard isUserDragging, settings.gridSnap, let screen = activeScreenForDrag() else { return }
        let cur = window.frame
        let targetOrigin = snappedNativeGridOrigin(for: cur, in: screen, occupied: cachedNativeWidgetRects)
        let targetRect = NSRect(origin: targetOrigin, size: cur.size)

        if !previewWindow.isVisible {
            lastPreviewFrame = targetRect
            previewWindow.setFrame(targetRect, display: true)
            previewWindow.alphaValue = 0
            previewWindow.orderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                previewWindow.animator().alphaValue = 1
            }
        } else if abs(targetRect.origin.x - lastPreviewFrame.origin.x) > 0.5
            || abs(targetRect.origin.y - lastPreviewFrame.origin.y) > 0.5
            || abs(targetRect.width - lastPreviewFrame.width) > 0.5 {
            lastPreviewFrame = targetRect
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                previewWindow.animator().setFrame(targetRect, display: true)
            }
        }
    }

    private func hideSnapPreview() {
        guard previewWindow.isVisible else { return }
        previewWindow.orderOut(nil)
        lastPreviewFrame = .zero
    }

    private func ensureVisibleOnScreen(animated: Bool = false, snapIfEnabled: Bool = false) {
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        var target = window.frame
        target.origin = (snapIfEnabled && settings.gridSnap)
            ? snappedNativeGridOrigin(for: target, in: screen)
            : clampedOrigin(for: target, in: screen)
        guard abs(target.origin.x - window.frame.origin.x) > 0.5
            || abs(target.origin.y - window.frame.origin.y) > 0.5 else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(target, display: true)
            } completionHandler: { [weak self] in
                guard let self else { return }
                self.window.saveFrame(usingName: self.frameName)
            }
        } else {
            window.setFrame(target, display: true)
            window.saveFrame(usingName: frameName)
        }
    }

    func dockDesktopWindow(to corner: DesktopCorner, animated: Bool = true) {
        guard let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let s = screen.visibleFrame
        var target = window.frame
        switch corner {
        case .topLeft:
            target.origin = NSPoint(x: round(s.minX + edgeMargin), y: round(s.maxY - target.height - edgeMargin))
        case .topRight:
            target.origin = NSPoint(x: round(s.maxX - target.width - edgeMargin), y: round(s.maxY - target.height - edgeMargin))
        case .bottomLeft:
            target.origin = NSPoint(x: round(s.minX + edgeMargin), y: round(s.minY + edgeMargin))
        case .bottomRight:
            target.origin = NSPoint(x: round(s.maxX - target.width - edgeMargin), y: round(s.minY + edgeMargin))
        }
        // 开启原生网格吸附时，若目标角落已被系统小组件占用，自动落到离该角落最近的空槽位
        if settings.gridSnap {
            target.origin = snappedNativeGridOrigin(for: target, in: screen)
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(target, display: true)
            } completionHandler: { [weak self] in
                guard let self else { return }
                self.window.saveFrame(usingName: self.frameName)
            }
        } else {
            window.setFrame(target, display: true)
            window.saveFrame(usingName: frameName)
        }
    }

    // 圆环数量跨过 5/6 档位时重新算窗口大小；智能判断靠左还是靠右，保持对应边缘不动
    func fitWindow() {
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        var f = window.frame
        guard abs(f.width - size.width) > 0.5 || abs(f.height - size.height) > 0.5 else { return }
        if let screen = window.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            let anchorRight = f.midX >= vf.midX
            let anchorTop = f.midY >= vf.midY
            if anchorRight { f.origin.x = f.maxX - size.width }
            if anchorTop { f.origin.y = f.maxY - size.height }
            f.size = size
            f.origin = settings.gridSnap
                ? snappedNativeGridOrigin(for: f, in: screen)
                : clampedOrigin(for: f, in: screen)
        } else {
            f.origin.x = f.maxX - size.width
            f.origin.y = f.maxY - size.height
            f.size = size
        }
        window.setFrame(f, display: true)
        window.invalidateShadow()
        window.saveFrame(usingName: frameName)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard settings.mode != .menubar else { return }
        // 拔掉外接显示器或改分辨率时，确保小组件不会留在屏幕外
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(window.frame) }) {
            dockDesktopWindow(to: .topRight, animated: false)
        } else {
            ensureVisibleOnScreen(animated: true, snapIfEnabled: true)
        }
    }

    // MARK: - 状态栏与下拉面板

    private func setupPopover() {
        popoverHost = NSHostingController(rootView: PopoverWidgetView(
            model: model,
            settings: settings,
            onToggleDesktop: { [weak self] in
                guard let self else { return }
                let next: DisplayMode = self.settings.mode == .both ? .menubar : .both
                self.setDisplayMode(next)
            },
            onOpenMenu: { [weak self] in
                self?.showMenuInsidePopover()
            }
        ))
        popoverHost.sizingOptions = .preferredContentSize

        popover = NSPopover()
        popover.contentViewController = popoverHost
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let aiPct = model.lowestAIPct
        let displayPct = aiPct ?? model.rings.compactMap(\.pct).min()
        let isLow = (aiPct ?? 100) <= 20

        button.image = makeStatusBarRingImage(pct: displayPct, isLow: isLow)
        switch settings.statusBarStyle {
        case .iconAndPercent:
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = displayPct.map { " \(Int($0.rounded()))%" } ?? " —"
            button.imagePosition = .imageLeading
        case .iconOnly:
            button.title = ""
            button.imagePosition = .imageOnly
        }

        let summary = model.rings.map { r in
            let v = r.pct.map { "\(Int($0.rounded()))%" } ?? "—"
            return "\(r.label): \(v)"
        }.joined(separator: "\n")
        button.toolTip = summary.isEmpty ? "Agent 额度" : summary
    }

    private func showPopover(from button: NSStatusBarButton) {
        popoverHost.view.layoutSubtreeIfNeeded()
        popover.contentSize = popoverHost.view.fittingSize
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        if globalClickMonitor == nil {
            globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.closePopover()
            }
        }
    }

    private func closePopover() {
        guard popover.isShown else { return }
        popover.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        lastPopoverCloseTime = ProcessInfo.processInfo.systemUptime
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func showMenuInsidePopover() {
        guard let view = popover.contentViewController?.view, let popWin = view.window else { return }
        let menu = makeMenu()
        let ptInWin = popWin.convertPoint(fromScreen: NSEvent.mouseLocation)
        let ptInView = view.convert(ptInWin, from: nil)
        popover.behavior = .applicationDefined
        menu.popUp(positioning: nil, at: ptInView, in: view)
        popover.behavior = .transient
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRight = event?.type == .rightMouseDown || (event?.modifierFlags.contains(.control) == true)
        if isRight {
            closePopover()
            let menu = makeMenu()
            let y: CGFloat = sender.isFlipped ? sender.bounds.height + 4 : -4
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: sender)
            return
        }
        if popover.isShown {
            closePopover()
        } else if ProcessInfo.processInfo.systemUptime - lastPopoverCloseTime > 0.15 {
            showPopover(from: sender)
        }
    }

    // MARK: - 统一右键 / 设置菜单与模式切换

    private func applyDisplayMode() {
        let showMenuBar = (settings.mode == .both || settings.mode == .menubar)
        let showDesktop = (settings.mode == .both || settings.mode == .desktop)

        if showMenuBar {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                if let button = item.button {
                    button.target = self
                    button.action = #selector(statusItemClicked(_:))
                    button.sendAction(on: [.leftMouseDown, .rightMouseDown])
                }
                statusItem = item
            }
            updateStatusItem()
        } else {
            closePopover()
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }

        if showDesktop {
            fitWindow()
            ensureVisibleOnScreen(animated: false)
            window.orderFront(nil)
            window.invalidateShadow()
            resolveNativeWidgetOverlap(animated: false)
            updateDesktopFocusState(animated: false)
            startNativeOverlapWatcher()
        } else {
            stopNativeOverlapWatcher()
            hideSnapPreview()
            window.orderOut(nil)
        }
    }

    func setDisplayMode(_ mode: DisplayMode) {
        guard settings.mode != mode else { return }
        settings.mode = mode
        settings.save()
        applyDisplayMode()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let refresh = NSMenuItem(title: "立即刷新", action: #selector(menuRefresh), keyEquivalent: "")
        refresh.target = self
        refresh.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        menu.addItem(refresh)

        menu.addItem(.separator())

        let modeHeader = NSMenuItem(title: "显示模式", action: nil, keyEquivalent: "")
        modeHeader.isEnabled = false
        menu.addItem(modeHeader)

        for mode in [DisplayMode.both, .menubar, .desktop] {
            let item = NSMenuItem(title: mode.title, action: #selector(menuSelectMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (settings.mode == mode) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        // 状态栏样式子菜单
        let barParent = NSMenuItem(title: "状态栏样式", action: nil, keyEquivalent: "")
        let barSub = NSMenu()
        for style in [StatusBarStyle.iconAndPercent, .iconOnly] {
            let item = NSMenuItem(title: style.title, action: #selector(menuSelectStatusBarStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = (settings.statusBarStyle == style) ? .on : .off
            barSub.addItem(item)
        }
        barParent.submenu = barSub
        barParent.isEnabled = (settings.mode != .desktop)
        menu.addItem(barParent)

        // 桌面小组件直接放顶层，1 键锁定/开启网格吸附
        let deskHeader = NSMenuItem(title: "桌面小组件", action: nil, keyEquivalent: "")
        deskHeader.isEnabled = false
        menu.addItem(deskHeader)

        let lockItem = NSMenuItem(title: "锁定位置（按住 ⌥ 可临时拖动）", action: #selector(menuToggleLock), keyEquivalent: "")
        lockItem.target = self
        lockItem.state = settings.locked ? .on : .off
        lockItem.isEnabled = (settings.mode != .menubar)
        menu.addItem(lockItem)

        let snapItem = NSMenuItem(title: "原生网格吸附（对齐系统小组件）", action: #selector(menuToggleGridSnap), keyEquivalent: "")
        snapItem.target = self
        snapItem.state = settings.gridSnap ? .on : .off
        snapItem.isEnabled = (settings.mode != .menubar)
        menu.addItem(snapItem)

        let glassItem = NSMenuItem(title: "未聚焦桌面时切换 Liquid Glass", action: #selector(menuToggleLiquidGlass), keyEquivalent: "")
        glassItem.target = self
        glassItem.state = settings.liquidGlassWhenUnfocused ? .on : .off
        glassItem.isEnabled = (settings.mode != .menubar)
        menu.addItem(glassItem)

        let dockParent = NSMenuItem(title: "快速停靠到角落", action: nil, keyEquivalent: "")
        let dockSub = NSMenu()
        let corners: [(String, Selector)] = [
            ("停靠到右上角", #selector(menuDockTopRight)),
            ("停靠到左上角", #selector(menuDockTopLeft)),
            ("停靠到右下角", #selector(menuDockBottomRight)),
            ("停靠到左下角", #selector(menuDockBottomLeft)),
        ]
        for (title, sel) in corners {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            dockSub.addItem(item)
        }
        dockParent.submenu = dockSub
        dockParent.isEnabled = (settings.mode != .menubar)
        menu.addItem(dockParent)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出小组件", action: #selector(menuQuit), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    @objc private func menuRefresh() { model.runFetcher(force: true) }

    @objc private func menuSelectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = DisplayMode(rawValue: raw) else { return }
        setDisplayMode(mode)
    }

    @objc private func menuSelectStatusBarStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let style = StatusBarStyle(rawValue: raw) else { return }
        settings.statusBarStyle = style
        settings.save()
        updateStatusItem()
    }

    @objc private func menuToggleLock() {
        settings.locked.toggle()
        settings.save()
    }

    @objc private func menuToggleGridSnap() {
        settings.gridSnap.toggle()
        settings.save()
        if settings.gridSnap && settings.mode != .menubar {
            ensureVisibleOnScreen(animated: true, snapIfEnabled: true)
        }
    }

    @objc private func menuToggleLiquidGlass() {
        settings.liquidGlassWhenUnfocused.toggle()
        settings.save()
        applyGlassAppearance(animated: true)
    }

    @objc private func menuDockTopRight() { dockDesktopWindow(to: .topRight) }
    @objc private func menuDockTopLeft() { dockDesktopWindow(to: .topLeft) }
    @objc private func menuDockBottomRight() { dockDesktopWindow(to: .bottomRight) }
    @objc private func menuDockBottomLeft() { dockDesktopWindow(to: .bottomLeft) }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    // MARK: - 启动初始化

    func applicationDidFinishLaunching(_ notification: Notification) {
        host = DraggableHostingView(rootView: WidgetView(model: model, settings: settings))
        let size = host.fittingSize
        let bounds = NSRect(origin: .zero, size: size)

        let squircleMask = makeContinuousSquircleMask(radius: widgetCornerRadius)

        container = NSView(frame: bounds)
        container.wantsLayer = true

        // 1. 桌面聚焦态：深色磨砂玻璃
        darkBackdrop = NSVisualEffectView(frame: bounds)
        darkBackdrop.material = .hudWindow
        darkBackdrop.blendingMode = .behindWindow
        darkBackdrop.state = .active
        darkBackdrop.appearance = NSAppearance(named: .darkAqua)
        darkBackdrop.maskImage = squircleMask
        darkBackdrop.autoresizingMask = [.width, .height]
        container.addSubview(darkBackdrop)

        // 2. 桌面未聚焦态：macOS 26+ 原生 NotificationCenter Liquid Glass（_variant = 9：25pt 边缘折射 + 深色清透玻璃）
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView(frame: bounds)
            g.style = .clear
            g.cornerRadius = widgetCornerRadius
            g.appearance = NSAppearance(named: .darkAqua)
            if g.responds(to: Selector(("set_variant:"))) {
                g.setValue(9, forKey: "_variant")
            }
            g.autoresizingMask = [.width, .height]
            glassBackdrop = g
        } else {
            let v = NSVisualEffectView(frame: bounds)
            v.material = .underWindowBackground
            v.blendingMode = .behindWindow
            v.state = .active
            v.appearance = NSAppearance(named: .darkAqua)
            v.maskImage = squircleMask
            v.autoresizingMask = [.width, .height]
            glassBackdrop = v
        }
        glassBackdrop.alphaValue = 0
        glassBackdrop.isHidden = true
        container.addSubview(glassBackdrop)

        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)

        window = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.delegate = self
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = container
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        // 与 macOS 原生桌面小组件同层（桌面图标层之上、普通窗口之下）
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        // 拖动落点虚影预览框（原生毛玻璃高亮 + 连续圆角白边，位于桌面小组件正下方 1 层）
        previewWindow = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        previewWindow.isOpaque = false
        previewWindow.backgroundColor = .clear
        previewWindow.hasShadow = false
        previewWindow.ignoresMouseEvents = true
        previewWindow.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        previewWindow.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let previewEffect = NSVisualEffectView(frame: bounds)
        previewEffect.material = .hudWindow
        previewEffect.blendingMode = .behindWindow
        previewEffect.state = .active
        previewEffect.appearance = NSAppearance(named: .darkAqua)
        previewEffect.maskImage = squircleMask
        let previewOverlay = NSHostingView(rootView: SnapPreviewOverlayView())
        previewOverlay.frame = bounds
        previewOverlay.autoresizingMask = [.width, .height]
        previewEffect.addSubview(previewOverlay)
        previewWindow.contentView = previewEffect

        host.contextMenuProvider = { [weak self] in
            self?.makeMenu() ?? NSMenu()
        }
        host.isDragAllowed = { [weak self] event in
            guard let self else { return false }
            return !self.settings.locked || event.modifierFlags.contains(.option)
        }
        host.onDragStart = { [weak self] _ in
            guard let self else { return }
            self.isUserDragging = true
            self.updateDesktopFocusState(animated: true)
            self.cachedNativeWidgetRects = self.allNativeDesktopWidgetCardRects()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                self.window.animator().alphaValue = 0.90
            }
            self.updateSnapPreview()
        }
        host.onDragMove = { [weak self] in
            self?.updateSnapPreview()
        }
        host.onDragEnd = { [weak self] _ in
            guard let self else { return }
            self.isUserDragging = false
            self.hideSnapPreview()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                self.window.animator().alphaValue = 1.0
            }
            self.updateDesktopFocusState(animated: true)
            if let screen = self.activeScreenForDrag() {
                var target = self.window.frame
                target.origin = self.settings.gridSnap
                    ? self.snappedNativeGridOrigin(for: target, in: screen, occupied: self.cachedNativeWidgetRects)
                    : self.clampedOrigin(for: target, in: screen)
                if abs(target.origin.x - self.window.frame.origin.x) > 0.5
                    || abs(target.origin.y - self.window.frame.origin.y) > 0.5 {
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.22
                        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        self.window.animator().setFrame(target, display: true)
                    } completionHandler: { [weak self] in
                        guard let self else { return }
                        self.window.saveFrame(usingName: self.frameName)
                    }
                    self.cachedNativeWidgetRects = []
                    return
                }
            }
            self.cachedNativeWidgetRects = []
            self.window.saveFrame(usingName: self.frameName)
        }

        if !window.setFrameUsingName(frameName), let s = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: round(s.maxX - size.width - edgeMargin),
                                          y: round(s.maxY - size.height - edgeMargin)))
        }
        window.setFrameAutosaveName(frameName)

        setupPopover()
        applyDisplayMode()
        if settings.mode != .menubar {
            ensureVisibleOnScreen(animated: false, snapIfEnabled: true)
        }

        model.$rings
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateStatusItem()
                if self.settings.mode != .menubar {
                    DispatchQueue.main.async { self.fitWindow() }
                }
                if self.popover.isShown {
                    DispatchQueue.main.async {
                        self.popoverHost.view.layoutSubtreeIfNeeded()
                        self.popover.contentSize = self.popoverHost.view.fittingSize
                    }
                }
            }
            .store(in: &cancellables)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

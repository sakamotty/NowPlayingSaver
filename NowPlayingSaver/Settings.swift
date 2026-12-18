import AppKit
import SwiftUI

/// 画面サイズに対する比率(0〜1)で表した矩形。原点は左上。
struct NormRect: Codable, Equatable {
    var x: Double
    var y: Double
    var w: Double
    var h: Double
}

struct RGBAColor: Codable, Equatable {
    var r: Double, g: Double, b: Double, a: Double

    static let white = RGBAColor(r: 1, g: 1, b: 1, a: 1)

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }

    init(r: Double, g: Double, b: Double, a: Double) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        r = Double(ns.redComponent)
        g = Double(ns.greenComponent)
        b = Double(ns.blueComponent)
        a = Double(ns.alphaComponent)
    }
}

enum TextAlign: String, Codable, CaseIterable, Identifiable {
    case leading, center, trailing
    var id: String { rawValue }
    var label: String {
        switch self {
        case .leading: String(localized: "左")
        case .center: String(localized: "中央")
        case .trailing: String(localized: "右")
        }
    }
    var horizontal: HorizontalAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
    var textAlignment: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

enum VerticalAlign: String, Codable, CaseIterable, Identifiable {
    case top, center, bottom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .top: String(localized: "上")
        case .center: String(localized: "中央")
        case .bottom: String(localized: "下")
        }
    }
    var vertical: VerticalAlignment {
        switch self {
        case .top: .top
        case .center: .center
        case .bottom: .bottom
        }
    }
}

/// 曲情報ブロック(ジャケット + 曲名 / アーティスト / アルバム [年])の設定
struct InfoBlockConfig: Codable, Equatable {
    var isVisible = true
    // 高さは画面の約1/3。ジャケットの高さに対して文字3行が6〜7割を占めるよう fontSize と合わせて調整
    var frame = NormRect(x: 0.04, y: 0.60, w: 0.70, h: 0.33)
    var showArtwork = true
    /// ジャケットの大きさ(ブロックの高さに対する比率 0.3〜1.0)
    var artworkScale: Double = 1.0
    var showTitle = true
    var showArtist = true
    var showAlbum = true
    /// 曲名の文字サイズ(画面の高さ 1000pt あたりの pt)。アーティストは 0.64 倍、アルバムは 0.5 倍
    var fontSize: Double = 76
    var color: RGBAColor = .white
    var backgroundOpacity: Double = 0.35
    var alignment: TextAlign = .leading
    /// 文字の縦位置(ジャケットに対して / ブロック内で)
    var verticalAlignment: VerticalAlign = .bottom
    var boldTitle = true
    /// フォントのファミリー名。nil はシステムフォント。曲名・アーティスト・アルバムの3行すべてに使う
    var fontFamily: String?

    static let artistScale = 0.64
    static let albumScale = 0.5

    init() {}

    // 項目が増えても古い保存データを読めるよう、欠けたキーは既定値で補う
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = InfoBlockConfig()
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? d.isVisible
        frame = try c.decodeIfPresent(NormRect.self, forKey: .frame) ?? d.frame
        showArtwork = try c.decodeIfPresent(Bool.self, forKey: .showArtwork) ?? d.showArtwork
        artworkScale = try c.decodeIfPresent(Double.self, forKey: .artworkScale) ?? d.artworkScale
        showTitle = try c.decodeIfPresent(Bool.self, forKey: .showTitle) ?? d.showTitle
        showArtist = try c.decodeIfPresent(Bool.self, forKey: .showArtist) ?? d.showArtist
        showAlbum = try c.decodeIfPresent(Bool.self, forKey: .showAlbum) ?? d.showAlbum
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? d.fontSize
        color = try c.decodeIfPresent(RGBAColor.self, forKey: .color) ?? d.color
        backgroundOpacity = try c.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? d.backgroundOpacity
        alignment = try c.decodeIfPresent(TextAlign.self, forKey: .alignment) ?? d.alignment
        verticalAlignment = try c.decodeIfPresent(VerticalAlign.self, forKey: .verticalAlignment) ?? d.verticalAlignment
        boldTitle = try c.decodeIfPresent(Bool.self, forKey: .boldTitle) ?? d.boldTitle
        fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily)
    }

    /// 旧形式(ブロックごとに別配置)の保存データから、全ブロックを囲む範囲と曲名の見た目を引き継ぐ
    static func migrated(fromLegacy data: Data) -> InfoBlockConfig? {
        guard let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        var config = InfoBlockConfig()
        var minX = 1.0, minY = 1.0, maxX = 0.0, maxY = 0.0
        var found = false
        for item in items {
            guard item["isVisible"] as? Bool ?? true,
                  let f = item["frame"] as? [String: Double],
                  let x = f["x"], let y = f["y"], let w = f["w"], let h = f["h"] else { continue }
            found = true
            minX = min(minX, x); minY = min(minY, y)
            maxX = max(maxX, x + w); maxY = max(maxY, y + h)
            if item["kind"] as? String == "title" {
                if let size = item["fontSize"] as? Double { config.fontSize = size }
                if let bg = item["backgroundOpacity"] as? Double { config.backgroundOpacity = bg }
                if let bold = item["bold"] as? Bool { config.boldTitle = bold }
                if let raw = item["alignment"] as? String, let a = TextAlign(rawValue: raw) { config.alignment = a }
                if let c = item["color"] as? [String: Double], let r = c["r"], let g = c["g"], let b = c["b"], let a = c["a"] {
                    config.color = RGBAColor(r: r, g: g, b: b, a: a)
                }
            }
        }
        if found, maxX > minX, maxY > minY {
            config.frame = NormRect(x: minX, y: minY, w: maxX - minX, h: maxY - minY)
        }
        return config
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let defaults: UserDefaults

    @Published var autoShowEnabled: Bool { didSet { defaults.set(autoShowEnabled, forKey: Keys.autoShowEnabled) } }
    @Published var idleMinutes: Double { didSet { defaults.set(idleMinutes, forKey: Keys.idleMinutes) } }
    @Published var slideInterval: Double { didSet { defaults.set(slideInterval, forKey: Keys.slideInterval) } }
    @Published var slowOnBattery: Bool { didSet { defaults.set(slowOnBattery, forKey: Keys.slowOnBattery) } }
    @Published var batteryMultiplier: Double { didSet { defaults.set(batteryMultiplier, forKey: Keys.batteryMultiplier) } }
    @Published var kenBurns: Bool { didSet { defaults.set(kenBurns, forKey: Keys.kenBurns) } }
    @Published var fillScreen: Bool { didSet { defaults.set(fillScreen, forKey: Keys.fillScreen) } }
    @Published var allScreens: Bool { didSet { defaults.set(allScreens, forKey: Keys.allScreens) } }
    @Published var showClock: Bool { didSet { defaults.set(showClock, forKey: Keys.showClock) } }
    @Published var clockAlignment: TextAlign { didSet { defaults.set(clockAlignment.rawValue, forKey: Keys.clockAlignment) } }
    @Published var respectAssertions: Bool { didSet { defaults.set(respectAssertions, forKey: Keys.respectAssertions) } }
    @Published var hideWhenPaused: Bool { didSet { defaults.set(hideWhenPaused, forKey: Keys.hideWhenPaused) } }
    @Published var folderBookmark: Data? { didSet { defaults.set(folderBookmark, forKey: Keys.folderBookmark) } }
    @Published var folderPath: String { didSet { defaults.set(folderPath, forKey: Keys.folderPath) } }
    @Published var hotKeyEnabled: Bool { didSet { defaults.set(hotKeyEnabled, forKey: Keys.hotKeyEnabled) } }
    @Published var hotKey: HotKeyCombo {
        didSet {
            if let data = try? JSONEncoder().encode(hotKey) { defaults.set(data, forKey: Keys.hotKey) }
        }
    }
    @Published var infoBlock: InfoBlockConfig {
        didSet {
            if let data = try? JSONEncoder().encode(infoBlock) { defaults.set(data, forKey: Keys.infoBlock) }
        }
    }

    @Published var clockFrame: NormRect {
        didSet {
            if let data = try? JSONEncoder().encode(clockFrame) { defaults.set(data, forKey: Keys.clockFrame) }
        }
    }

    private enum Keys {
        static let autoShowEnabled = "autoShowEnabled"
        static let idleMinutes = "idleMinutes"
        static let slideInterval = "slideInterval"
        static let slowOnBattery = "slowOnBattery"
        static let batteryMultiplier = "batteryMultiplier"
        static let kenBurns = "kenBurns"
        static let fillScreen = "fillScreen"
        static let allScreens = "allScreens"
        static let showClock = "showClock"
        static let clockFrame = "clockFrame"
        static let clockAlignment = "clockAlignment"
        static let respectAssertions = "respectAssertions"
        static let hideWhenPaused = "hideWhenPaused"
        static let folderBookmark = "folderBookmark"
        static let folderPath = "folderPath"
        static let infoBlock = "infoBlock"
        static let hotKeyEnabled = "hotKeyEnabled"
        static let hotKey = "hotKey"
        static let legacyBlocks = "blocks"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.autoShowEnabled: true,
            Keys.idleMinutes: 5.0,
            Keys.slideInterval: 5.0,
            Keys.slowOnBattery: true,
            Keys.batteryMultiplier: 3.0,
            Keys.kenBurns: false,
            Keys.fillScreen: true,
            Keys.allScreens: false,
            Keys.showClock: false,
            Keys.respectAssertions: true,
            Keys.hideWhenPaused: true,
            Keys.folderPath: "",
            Keys.hotKeyEnabled: true,
        ])
        autoShowEnabled = defaults.bool(forKey: Keys.autoShowEnabled)
        idleMinutes = defaults.double(forKey: Keys.idleMinutes)
        slideInterval = defaults.double(forKey: Keys.slideInterval)
        slowOnBattery = defaults.bool(forKey: Keys.slowOnBattery)
        batteryMultiplier = defaults.double(forKey: Keys.batteryMultiplier)
        kenBurns = defaults.bool(forKey: Keys.kenBurns)
        fillScreen = defaults.bool(forKey: Keys.fillScreen)
        allScreens = defaults.bool(forKey: Keys.allScreens)
        showClock = defaults.bool(forKey: Keys.showClock)
        clockAlignment = defaults.string(forKey: Keys.clockAlignment).flatMap(TextAlign.init(rawValue:)) ?? .center
        respectAssertions = defaults.bool(forKey: Keys.respectAssertions)
        hideWhenPaused = defaults.bool(forKey: Keys.hideWhenPaused)
        folderBookmark = defaults.data(forKey: Keys.folderBookmark)
        folderPath = defaults.string(forKey: Keys.folderPath) ?? ""
        hotKeyEnabled = defaults.bool(forKey: Keys.hotKeyEnabled)
        if let data = defaults.data(forKey: Keys.hotKey),
           let decoded = try? JSONDecoder().decode(HotKeyCombo.self, from: data) {
            hotKey = decoded
        } else {
            hotKey = .defaultCombo
        }

        if let data = defaults.data(forKey: Keys.clockFrame),
           let decoded = try? JSONDecoder().decode(NormRect.self, from: data) {
            clockFrame = ClockLayout.clamped(decoded)
        } else {
            clockFrame = ClockLayout.defaultFrame
        }

        if let data = defaults.data(forKey: Keys.infoBlock),
           let decoded = try? JSONDecoder().decode(InfoBlockConfig.self, from: data) {
            infoBlock = decoded
        } else if let legacy = defaults.data(forKey: Keys.legacyBlocks),
                  let migrated = InfoBlockConfig.migrated(fromLegacy: legacy) {
            infoBlock = migrated
            if let data = try? JSONEncoder().encode(migrated) { defaults.set(data, forKey: Keys.infoBlock) }
            defaults.removeObject(forKey: Keys.legacyBlocks)
        } else {
            infoBlock = InfoBlockConfig()
        }
    }

    func resetClockLayout() {
        clockFrame = ClockLayout.defaultFrame
        clockAlignment = .center
    }

    func resetInfoBlockLayout() {
        infoBlock.frame = InfoBlockConfig().frame
    }

    func resetInfoBlock() {
        infoBlock = InfoBlockConfig()
    }

    // MARK: - Folder (security-scoped bookmark)

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "選択")
        panel.message = String(localized: "スライドショーに使う写真のフォルダを選んでください")
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folderBookmark = Self.makeBookmark(url)
        folderPath = (url.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
    }

    func resolveFolderURL() -> URL? {
        if let demo = DemoMode.photosFolder { return demo }
        guard let data = folderBookmark else { return nil }
        var stale = false
        let url: URL
        if let u = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) {
            url = u
        } else if let u = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) {
            url = u
        } else {
            return nil
        }
        if stale, let fresh = Self.makeBookmark(url) {
            folderBookmark = fresh
        }
        return url
    }

    private static func makeBookmark(_ url: URL) -> Data? {
        if let data = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
            return data
        }
        return try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }
}

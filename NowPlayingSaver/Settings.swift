import AppKit
import SwiftUI

enum BlockKind: String, CaseIterable, Codable, Identifiable {
    case artwork, title, artist, album

    var id: String { rawValue }

    var label: String {
        switch self {
        case .artwork: "ジャケット"
        case .title: "曲名"
        case .artist: "アーティスト"
        case .album: "アルバム"
        }
    }

    var sampleText: String {
        switch self {
        case .artwork: ""
        case .title: "曲名"
        case .artist: "アーティスト名"
        case .album: "アルバム名 [2024]"
        }
    }

    var isText: Bool { self != .artwork }
}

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
        case .leading: "左"
        case .center: "中央"
        case .trailing: "右"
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

struct BlockConfig: Codable, Equatable, Identifiable {
    var kind: BlockKind
    var isVisible: Bool
    var frame: NormRect
    /// 画面の高さ 1000pt あたりの文字サイズ(pt)
    var fontSize: Double
    var color: RGBAColor
    var backgroundOpacity: Double
    var alignment: TextAlign
    var bold: Bool

    var id: BlockKind { kind }

    static func defaultConfig(_ kind: BlockKind) -> BlockConfig {
        func make(_ f: NormRect, _ size: Double, bold: Bool = false) -> BlockConfig {
            BlockConfig(kind: kind, isVisible: true, frame: f, fontSize: size, color: .white,
                        backgroundOpacity: 0.35, alignment: .leading, bold: bold)
        }
        switch kind {
        case .artwork: return make(NormRect(x: 0.04, y: 0.55, w: 0.18, h: 0.32), 0)
        case .title: return make(NormRect(x: 0.23, y: 0.60, w: 0.65, h: 0.10), 56, bold: true)
        case .artist: return make(NormRect(x: 0.23, y: 0.70, w: 0.65, h: 0.07), 36)
        case .album: return make(NormRect(x: 0.23, y: 0.77, w: 0.65, h: 0.06), 28)
        }
    }

    static var defaults: [BlockConfig] { BlockKind.allCases.map(defaultConfig) }
}

/// 未知の種別を含む要素だけを捨てて読み込むためのラッパー
private struct LossyBlock: Decodable {
    let value: BlockConfig?
    init(from decoder: Decoder) throws {
        value = try? BlockConfig(from: decoder)
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard

    @Published var autoShowEnabled: Bool { didSet { defaults.set(autoShowEnabled, forKey: Keys.autoShowEnabled) } }
    @Published var idleMinutes: Double { didSet { defaults.set(idleMinutes, forKey: Keys.idleMinutes) } }
    @Published var slideInterval: Double { didSet { defaults.set(slideInterval, forKey: Keys.slideInterval) } }
    @Published var slowOnBattery: Bool { didSet { defaults.set(slowOnBattery, forKey: Keys.slowOnBattery) } }
    @Published var batteryMultiplier: Double { didSet { defaults.set(batteryMultiplier, forKey: Keys.batteryMultiplier) } }
    @Published var kenBurns: Bool { didSet { defaults.set(kenBurns, forKey: Keys.kenBurns) } }
    @Published var fillScreen: Bool { didSet { defaults.set(fillScreen, forKey: Keys.fillScreen) } }
    @Published var allScreens: Bool { didSet { defaults.set(allScreens, forKey: Keys.allScreens) } }
    @Published var respectAssertions: Bool { didSet { defaults.set(respectAssertions, forKey: Keys.respectAssertions) } }
    @Published var hideWhenPaused: Bool { didSet { defaults.set(hideWhenPaused, forKey: Keys.hideWhenPaused) } }
    @Published var folderBookmark: Data? { didSet { defaults.set(folderBookmark, forKey: Keys.folderBookmark) } }
    @Published var folderPath: String { didSet { defaults.set(folderPath, forKey: Keys.folderPath) } }
    @Published var blocks: [BlockConfig] {
        didSet {
            if let data = try? JSONEncoder().encode(blocks) { defaults.set(data, forKey: Keys.blocks) }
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
        static let respectAssertions = "respectAssertions"
        static let hideWhenPaused = "hideWhenPaused"
        static let folderBookmark = "folderBookmark"
        static let folderPath = "folderPath"
        static let blocks = "blocks"
    }

    private init() {
        defaults.register(defaults: [
            Keys.autoShowEnabled: true,
            Keys.idleMinutes: 5.0,
            Keys.slideInterval: 30.0,
            Keys.slowOnBattery: true,
            Keys.batteryMultiplier: 3.0,
            Keys.kenBurns: false,
            Keys.fillScreen: true,
            Keys.allScreens: false,
            Keys.respectAssertions: true,
            Keys.hideWhenPaused: true,
            Keys.folderPath: "",
        ])
        autoShowEnabled = defaults.bool(forKey: Keys.autoShowEnabled)
        idleMinutes = defaults.double(forKey: Keys.idleMinutes)
        slideInterval = defaults.double(forKey: Keys.slideInterval)
        slowOnBattery = defaults.bool(forKey: Keys.slowOnBattery)
        batteryMultiplier = defaults.double(forKey: Keys.batteryMultiplier)
        kenBurns = defaults.bool(forKey: Keys.kenBurns)
        fillScreen = defaults.bool(forKey: Keys.fillScreen)
        allScreens = defaults.bool(forKey: Keys.allScreens)
        respectAssertions = defaults.bool(forKey: Keys.respectAssertions)
        hideWhenPaused = defaults.bool(forKey: Keys.hideWhenPaused)
        folderBookmark = defaults.data(forKey: Keys.folderBookmark)
        folderPath = defaults.string(forKey: Keys.folderPath) ?? ""

        var loaded: [BlockConfig] = []
        if let data = defaults.data(forKey: Keys.blocks),
           let decoded = try? JSONDecoder().decode([LossyBlock].self, from: data) {
            // 廃止したブロック種別(旧「年」など)は読み飛ばし、残りの配置は引き継ぐ
            loaded = decoded.compactMap(\.value)
        }
        // 新しいブロック種別が増えても欠けないように補完
        blocks = BlockKind.allCases.map { kind in
            loaded.first { $0.kind == kind } ?? BlockConfig.defaultConfig(kind)
        }
    }

    func binding(for kind: BlockKind) -> Binding<BlockConfig> {
        Binding(
            get: { self.blocks.first { $0.kind == kind } ?? BlockConfig.defaultConfig(kind) },
            set: { newValue in
                if let i = self.blocks.firstIndex(where: { $0.kind == kind }) {
                    self.blocks[i] = newValue
                }
            }
        )
    }

    func resetLayout(_ kind: BlockKind) {
        binding(for: kind).wrappedValue = BlockConfig.defaultConfig(kind)
    }

    func resetAllBlocks() {
        blocks = BlockConfig.defaults
    }

    // MARK: - Folder (security-scoped bookmark)

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "選択"
        panel.message = "スライドショーに使う写真のフォルダを選んでください"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folderBookmark = Self.makeBookmark(url)
        folderPath = (url.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
    }

    func resolveFolderURL() -> URL? {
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

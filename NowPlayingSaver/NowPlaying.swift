import AppKit
import Carbon
import os

let appLog = Logger(subsystem: "local.nowplayingsaver.app", category: "music")

enum PlayerState: String {
    case playing, paused, stopped, unknown
}

/// 曲情報の取得元のアプリ
enum PlayerSource: String, CaseIterable, Identifiable, Sendable {
    case music, spotify

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .music: String(localized: "ミュージック")
        case .spotify: "Spotify"
        }
    }

    var bundleID: String {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
    }

    /// 曲が変わったときにアプリが出す分散通知
    var notificationName: Notification.Name {
        switch self {
        case .music: Notification.Name("com.apple.Music.playerInfo")
        case .spotify: Notification.Name("com.spotify.client.PlaybackStateChanged")
        }
    }

    /// 年を取得できるか(Spotify の AppleScript には年が無い)
    var providesYear: Bool { self == .music }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}

struct TrackInfo: Equatable {
    var source: PlayerSource = .music
    var state: PlayerState = .unknown
    var name = ""
    var artist = ""
    var album = ""
    var year = ""
    var artwork: NSImage?

    var key: String { [source.rawValue, name, artist, album].joined(separator: "\u{1F}") }

    /// 「アルバム名 [年]」。年が無ければ括弧ごと省く
    var albumLine: String {
        guard !year.isEmpty else { return album }
        return album.isEmpty ? "[\(year)]" : "\(album) [\(year)]"
    }
}

/// ミュージックと Spotify の再生状態。
/// 曲の変化は分散通知で受け取り(ポーリングなし)、ジャケット(と年)は
/// 「表示中」かつ「曲が変わった」ときだけ AppleScript で取りに行く。
/// 両方のアプリに曲情報があるときは、再生中のもの(両方再生中なら最後に変わったもの)を表示する。
@MainActor
final class NowPlayingService: NSObject, ObservableObject {
    static let shared = NowPlayingService()

    /// 表示する曲(取得元のアプリから選んだもの)
    @Published private(set) var track = TrackInfo()

    private struct SourceState {
        var info: TrackInfo
        var updatedAt: Date
    }

    private var states: [PlayerSource: SourceState] = [:]
    private var isActive = false
    /// ジャケットなどを取得し終えた曲(取得元ごと)
    private var extrasKeys: [PlayerSource: String] = [:]
    private var permissionRequested: Set<PlayerSource> = []
    private var fetchScheduled: Set<PlayerSource> = []

    private let isDemo = DemoMode.isEnabled

    override init() {
        super.init()
        if isDemo {
            // デモモードでは架空の曲を表示し、音楽アプリには一切触れない
            track = DemoMode.track()
            return
        }
        for source in PlayerSource.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: source.notificationName, object: nil, queue: .main
            ) { [weak self] notification in
                let info = notification.userInfo ?? [:]
                let values = PlayerNotification(source: source, userInfo: info)
                MainActor.assumeIsolated { self?.playerInfoChanged(values) }
            }
        }
        // 分散通知はアプリが裏にあっても遅らせずに受け取る
        DistributedNotificationCenter.default().suspended = false
    }

    private func playerInfoChanged(_ values: PlayerNotification) {
        let source = values.source
        var t = states[source]?.info ?? TrackInfo(source: source)
        t.state = PlayerState(rawValue: values.state) ?? .unknown
        if t.state != .stopped {
            let newKey = TrackInfo(source: source, name: values.name, artist: values.artist, album: values.album).key
            if newKey != t.key {
                t.name = values.name
                t.artist = values.artist
                t.album = values.album
                t.year = values.year
                t.artwork = nil
            } else if t.year.isEmpty {
                t.year = values.year
            }
        }
        states[source] = SourceState(info: t, updatedAt: Date())
        updateTrack()
        if isActive {
            fetchExtrasIfNeeded(for: source)
        } else {
            requestPermissionIfNeeded()
        }
    }

    /// 取得元のアプリの中から、表示する曲を選ぶ
    private func updateTrack() {
        let all = states.values.sorted { $0.updatedAt > $1.updatedAt }
        if let playing = all.first(where: { $0.info.state == .playing }) {
            track = playing.info
        } else if let paused = all.first(where: { $0.info.state == .paused }) {
            track = paused.info
        } else if let latest = all.first {
            track = latest.info
        } else {
            track = TrackInfo()
        }
    }

    /// オートメーションが未確認なら、表示中でないときにアプリごとに一度だけ許可ダイアログを出す。
    /// (全画面表示中に出すとダイアログが隠れてしまうため、表示中は出さない)
    func requestPermissionIfNeeded() {
        guard !isActive, !isDemo else { return }
        for source in PlayerSource.allCases where !permissionRequested.contains(source) && source.isRunning {
            // -1744 = errAEEventWouldRequireUserConsent(まだ許可も拒否もされていない)
            let status = PlayerScript.permissionStatus(for: source, ask: false)
            appLog.info("\(source.rawValue, privacy: .public) automation status(ask:false) = \(status, privacy: .public)")
            guard status == -1744 else { continue }
            permissionRequested.insert(source)
            Task.detached(priority: .utility) {
                let result = PlayerScript.permissionStatus(for: source, ask: true)
                appLog.info("\(source.rawValue, privacy: .public) automation status(ask:true) = \(result, privacy: .public)")
            }
        }
    }

    func activate() {
        isActive = true
        guard !isDemo else { return }
        for source in PlayerSource.allCases {
            fetchExtrasIfNeeded(for: source, force: states[source] == nil)
        }
    }

    func deactivate() {
        isActive = false
    }

    private func fetchExtrasIfNeeded(for source: PlayerSource, force: Bool = false) {
        let info = states[source]?.info
        guard force || (info.map { $0.state != .stopped } ?? false && extrasKeys[source] != info?.key) else { return }
        // 起動していないアプリを AppleScript で起こさない
        guard source.isRunning else {
            if var t = states[source]?.info, t.state == .unknown {
                t.state = .stopped
                states[source]?.info = t
                updateTrack()
            }
            return
        }
        // 未許可のときに表示中に許可ダイアログを出さない(設定画面から許可してもらう)
        let status = PlayerScript.permissionStatus(for: source, ask: false)
        guard status == noErr else {
            appLog.info("skip \(source.rawValue, privacy: .public) fetch: automation status = \(status, privacy: .public)")
            return
        }
        // 表示の切り替えを先に済ませてから取得する
        guard !fetchScheduled.contains(source) else { return }
        fetchScheduled.insert(source)
        Task { @MainActor in
            self.fetchScheduled.remove(source)
            guard self.isActive else { return }
            self.apply(PlayerScript.fetchCurrentTrack(from: source), from: source)
        }
    }

    private func apply(_ result: PlayerScript.Result?, from source: PlayerSource) {
        guard let result else { return }
        var t = states[source]?.info ?? TrackInfo(source: source)
        t.state = PlayerState(rawValue: result.state) ?? .unknown
        if t.state != .stopped {
            t.name = result.name
            t.artist = result.artist
            t.album = result.album
            t.year = result.year > 0 ? String(result.year) : ""
            t.artwork = result.artwork.flatMap { ImageLoader.image(from: $0, maxPixel: 1200) }
            extrasKeys[source] = t.key
        }
        // 通知より先に取得した場合も、更新時刻を入れて選択の対象にする
        states[source] = SourceState(info: t, updatedAt: states[source]?.updatedAt ?? Date())
        updateTrack()
        if let url = result.artworkURL, t.artwork == nil {
            loadArtwork(from: url, for: t.key, source: source)
        }
    }

    /// Spotify のジャケットは URL で返るので、表示中に一度だけダウンロードする
    private func loadArtwork(from url: URL, for key: String, source: PlayerSource) {
        Task {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = ImageLoader.image(from: data, maxPixel: 1200) else {
                appLog.info("artwork download failed for \(source.rawValue, privacy: .public)")
                return
            }
            guard var t = self.states[source]?.info, t.key == key else { return }
            t.artwork = image
            self.states[source]?.info = t
            self.updateTrack()
        }
    }
}

/// 分散通知の中身から、必要な値だけを取り出したもの(MainActor へ渡すため Sendable にする)
private struct PlayerNotification: Sendable {
    let source: PlayerSource
    let state: String
    let name: String
    let artist: String
    let album: String
    let year: String

    init(source: PlayerSource, userInfo: [AnyHashable: Any]) {
        self.source = source
        state = ((userInfo["Player State"] as? String) ?? "").lowercased()
        name = userInfo["Name"] as? String ?? ""
        artist = userInfo["Artist"] as? String ?? ""
        album = userInfo["Album"] as? String ?? ""
        year = source.providesYear ? Self.yearString(userInfo["Year"]) : ""
    }

    private static func yearString(_ value: Any?) -> String {
        if let n = value as? NSNumber, n.intValue > 0 { return String(n.intValue) }
        if let s = value as? String, !s.isEmpty, s != "0" { return s }
        return ""
    }
}

@MainActor
enum PlayerScript {
    struct Result {
        var state: String
        var name = ""
        var artist = ""
        var album = ""
        var year = 0
        /// ミュージックのジャケット(画像のデータ)
        var artwork: Data?
        /// Spotify のジャケット(画像の URL)
        var artworkURL: URL?
    }

    // 注意: "st" などの短い変数名はアプリの用語と衝突してコンパイルに失敗するので、np 接頭辞を付ける
    private static func source(for player: PlayerSource) -> String {
        switch player {
        case .music:
            """
            tell application "Music"
                set npState to (player state as string)
                if npState is "stopped" then return {npState}
                set npTrack to current track
                set npYear to 0
                try
                    set npYear to year of npTrack
                end try
                set npArt to missing value
                try
                    if (count of artworks of npTrack) > 0 then set npArt to raw data of artwork 1 of npTrack
                end try
                return {npState, name of npTrack, artist of npTrack, album of npTrack, npYear, npArt}
            end tell
            """
        case .spotify:
            """
            tell application "Spotify"
                set npState to (player state as string)
                if npState is "stopped" then return {npState}
                set npTrack to current track
                set npArt to ""
                try
                    set npArt to artwork url of npTrack
                end try
                return {npState, name of npTrack, artist of npTrack, album of npTrack, 0, npArt}
            end tell
            """
        }
    }

    private static var compiled: [PlayerSource: NSAppleScript] = [:]

    static func fetchCurrentTrack(from player: PlayerSource) -> Result? {
        if compiled[player] == nil {
            let script = NSAppleScript(source: source(for: player))
            var error: NSDictionary?
            script?.compileAndReturnError(&error)
            if let error {
                appLog.error("\(player.rawValue, privacy: .public) AppleScript compile error: \(String(describing: error), privacy: .public)")
                return nil
            }
            compiled[player] = script
        }
        guard let script = compiled[player] else { return nil }
        var error: NSDictionary?
        let desc = script.executeAndReturnError(&error)
        if let error {
            appLog.error("\(player.rawValue, privacy: .public) AppleScript error: \(String(describing: error), privacy: .public)")
            return nil
        }
        guard desc.numberOfItems >= 1, let state = desc.atIndex(1)?.stringValue else { return nil }
        var result = Result(state: state.lowercased())
        guard desc.numberOfItems >= 6 else { return result }
        result.name = desc.atIndex(2)?.stringValue ?? ""
        result.artist = desc.atIndex(3)?.stringValue ?? ""
        result.album = desc.atIndex(4)?.stringValue ?? ""
        result.year = Int(desc.atIndex(5)?.int32Value ?? 0)
        guard let art = desc.atIndex(6), art.descriptorType != typeNull, art.descriptorType != typeType else { return result }
        switch player {
        case .music:
            let data = art.data
            if !data.isEmpty { result.artwork = data }
        case .spotify:
            // https の画像だけを使う
            if let text = art.stringValue, let url = URL(string: text), url.scheme == "https" {
                result.artworkURL = url
            }
        }
        return result
    }

    /// オートメーション(Apple Events)の許可状態。ask=true なら必要に応じて許可ダイアログを出す(ブロックする)。
    nonisolated static func permissionStatus(for player: PlayerSource, ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: player.bundleID)
        guard let desc = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
    }
}

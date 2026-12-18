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

    struct Dependencies {
        var isRunning: @MainActor (PlayerSource) -> Bool = { $0.isRunning }
        var permission: @Sendable (PlayerSource, Bool) -> OSStatus = {
            PlayerScript.permissionStatus(for: $0, ask: $1)
        }
        var fetch: @Sendable (PlayerSource) async -> PlayerScript.Result? = {
            await PlayerScript.shared.fetchCurrentTrack(from: $0)
        }
        var artwork: @Sendable (URL) async -> CGImage? = { url in
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  !Task.isCancelled else { return nil }
            return ImageLoader.cgImage(from: data, maxPixel: 1200)
        }
    }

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
    /// 同じ内容の通知による失敗の繰り返しを抑える。曲・再生状態の変化か再表示で解除する。
    private var failedArtworkKeys: [PlayerSource: String] = [:]
    private var permissionRequested: Set<PlayerSource> = []
    private var fetchTasks: [PlayerSource: Task<Void, Never>] = [:]
    private var artworkTasks: [PlayerSource: Task<Void, Never>] = [:]
    private var session = 0
    private var revisions: [PlayerSource: Int] = [:]
    private let dependencies: Dependencies
    private let isDemo: Bool
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    override convenience init() {
        self.init(dependencies: Dependencies(), observePlayers: !DemoMode.isEnabled,
                  demoTrack: DemoMode.isEnabled ? DemoMode.track() : nil)
    }

    init(dependencies: Dependencies, observePlayers: Bool = true, demoTrack: TrackInfo? = nil) {
        self.dependencies = dependencies
        self.isDemo = demoTrack != nil
        super.init()
        if let demoTrack {
            // デモモードでは架空の曲を表示し、音楽アプリには一切触れない
            track = demoTrack
            return
        }
        guard observePlayers else { return }
        for source in PlayerSource.allCases {
            let token = DistributedNotificationCenter.default().addObserver(
                forName: source.notificationName, object: nil, queue: .main
            ) { [weak self] notification in
                let info = notification.userInfo ?? [:]
                let values = PlayerNotification(source: source, userInfo: info)
                MainActor.assumeIsolated { self?.playerInfoChanged(values) }
            }
            observers.append((DistributedNotificationCenter.default(), token))
        }
        // 分散通知はアプリが裏にあっても遅らせずに受け取る
        DistributedNotificationCenter.default().suspended = false
        let workspace = NSWorkspace.shared.notificationCenter
        let token = workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let source = PlayerSource.allCases.first(where: { $0.bundleID == app.bundleIdentifier }) else { return }
            MainActor.assumeIsolated { self?.playerDidTerminate(source) }
        }
        observers.append((workspace, token))
    }

    deinit {
        observers.forEach { $0.0.removeObserver($0.1) }
        fetchTasks.values.forEach { $0.cancel() }
        artworkTasks.values.forEach { $0.cancel() }
    }

    func playerInfoChanged(_ values: PlayerNotification) {
        let source = values.source
        let previous = states[source]?.info
        var t = previous ?? TrackInfo(source: source)
        t.state = PlayerState(rawValue: values.state) ?? .unknown
        if t.state != .stopped {
            let newKey = TrackInfo(source: source, name: values.name, artist: values.artist, album: values.album).key
            if newKey != t.key {
                t.name = values.name
                t.artist = values.artist
                t.album = values.album
                t.year = values.year
                t.artwork = nil
                extrasKeys[source] = nil
            } else if t.year.isEmpty {
                t.year = values.year
            }
        }
        if previous != t {
            revisions[source, default: 0] += 1
            failedArtworkKeys[source] = nil
            artworkTasks.removeValue(forKey: source)?.cancel()
        }
        if t.state == .stopped { extrasKeys[source] = nil }
        states[source] = SourceState(info: t, updatedAt: Date())
        updateTrack()
        if isActive {
            fetchExtrasIfNeeded(for: source)
        } else {
            requestPermissionIfNeeded()
        }
    }

    /// 終了通知が無い場合も、表示開始時に起動状態を再確認する。
    func playerDidTerminate(_ source: PlayerSource) {
        revisions[source, default: 0] += 1
        fetchTasks.removeValue(forKey: source)?.cancel()
        artworkTasks.removeValue(forKey: source)?.cancel()
        extrasKeys[source] = nil
        failedArtworkKeys[source] = nil
        states[source] = nil
        updateTrack()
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
        for source in PlayerSource.allCases where !permissionRequested.contains(source) && dependencies.isRunning(source) {
            // -1744 = errAEEventWouldRequireUserConsent(まだ許可も拒否もされていない)
            let status = dependencies.permission(source, false)
            appLog.info("\(source.rawValue, privacy: .public) automation status(ask:false) = \(status, privacy: .public)")
            guard status == -1744 else { continue }
            permissionRequested.insert(source)
            let permission = dependencies.permission
            Task.detached(priority: .utility) {
                let result = permission(source, true)
                appLog.info("\(source.rawValue, privacy: .public) automation status(ask:true) = \(result, privacy: .public)")
            }
        }
    }

    func activate() {
        guard !isActive else { return }
        isActive = true
        session += 1
        guard !isDemo else { return }
        for source in PlayerSource.allCases {
            fetchExtrasIfNeeded(for: source, force: states[source] == nil)
        }
    }

    func deactivate() {
        isActive = false
        session += 1
        failedArtworkKeys.removeAll()
        fetchTasks.values.forEach { $0.cancel() }
        fetchTasks.removeAll()
        artworkTasks.values.forEach { $0.cancel() }
        artworkTasks.removeAll()
    }

    private func fetchExtrasIfNeeded(for source: PlayerSource, force: Bool = false) {
        // キャッシュの判定より先に終了を検出する。
        guard dependencies.isRunning(source) else { playerDidTerminate(source); return }
        let info = states[source]?.info
        guard isActive, force || (info != nil && info?.state != .stopped && extrasKeys[source] != info?.key
                                  && failedArtworkKeys[source] != info?.key),
              fetchTasks[source] == nil, artworkTasks[source] == nil else { return }
        // 未許可のときに表示中に許可ダイアログを出さない(設定画面から許可してもらう)
        let status = dependencies.permission(source, false)
        guard status == noErr else {
            appLog.info("skip \(source.rawValue, privacy: .public) fetch: automation status = \(status, privacy: .public)")
            return
        }
        let requestedSession = session
        let revision = revisions[source, default: 0]
        let fetch = dependencies.fetch
        fetchTasks[source] = Task { [weak self] in
            let result = await fetch(source)
            guard let self, !Task.isCancelled else { return }
            self.fetchTasks[source] = nil
            guard self.isActive, self.session == requestedSession else { return }
            guard self.dependencies.isRunning(source) else { self.playerDidTerminate(source); return }
            // 初回取得には key がまだ無い。通知の世代で検証し、変わっていれば
            // 実行中だった取得の完了後に最新の情報を1回だけ取り直す。
            guard self.revisions[source, default: 0] == revision else {
                self.fetchExtrasIfNeeded(for: source, force: self.states[source] == nil)
                return
            }
            self.apply(result, from: source)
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
            t.artwork = result.artwork.map { NSImage(cgImage: $0, size: .zero) }
            // URL がある場合は画像取得の成功まで未完了にする。画像自体が無い曲は完了。
            extrasKeys[source] = result.artworkURL == nil || t.artwork != nil ? t.key : nil
        } else {
            extrasKeys[source] = nil
        }
        // 通知より先に取得した場合も、更新時刻を入れて選択の対象にする
        states[source] = SourceState(info: t, updatedAt: states[source]?.updatedAt ?? Date())
        updateTrack()
        if let url = result.artworkURL, t.state != .stopped, t.artwork == nil {
            loadArtwork(from: url, for: t.key, source: source)
        }
    }

    /// Spotify のジャケットは URL で返るので、表示中に一度だけダウンロードする
    private func loadArtwork(from url: URL, for key: String, source: PlayerSource) {
        let requestedSession = session
        let revision = revisions[source, default: 0]
        let load = dependencies.artwork
        artworkTasks[source] = Task { [weak self] in
            let image = await load(url)
            guard let self, !Task.isCancelled else { return }
            self.artworkTasks[source] = nil
            guard self.isActive, self.session == requestedSession,
                  self.revisions[source, default: 0] == revision,
                  var t = self.states[source]?.info, t.key == key else { return }
            guard self.dependencies.isRunning(source) else { self.playerDidTerminate(source); return }
            guard let image else {
                self.failedArtworkKeys[source] = key
                appLog.info("artwork download failed for \(source.rawValue, privacy: .public)")
                return
            }
            t.artwork = NSImage(cgImage: image, size: .zero)
            self.failedArtworkKeys[source] = nil
            self.extrasKeys[source] = key
            self.states[source]?.info = t
            self.updateTrack()
        }
    }
}

/// 分散通知の中身から、必要な値だけを取り出したもの(MainActor へ渡すため Sendable にする)
struct PlayerNotification: Sendable {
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

/// NSAppleScript の生成・キャッシュ・実行は同じ直列キュー内だけで行う。
final class PlayerScript: @unchecked Sendable {
    static let shared = PlayerScript()
    private let queue = DispatchQueue(label: "local.nowplayingsaver.player-script", qos: .utility)
    private var compiled: [PlayerSource: NSAppleScript] = [:]

    struct Result: Sendable {
        var state: String
        var name = ""
        var artist = ""
        var album = ""
        var year = 0
        /// ミュージックのジャケット(キュー上で縮小デコード済み)
        var artwork: CGImage?
        /// Spotify のジャケット(画像の URL)
        var artworkURL: URL?
    }

    // 注意: "st" などの短い変数名はアプリの用語と衝突してコンパイルに失敗するので、np 接頭辞を付ける
    private static func source(for player: PlayerSource) -> String {
        let body: String = switch player {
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
        // 各 Apple Event の応答待ちの上限。処理全体の所要時間ではない。
        return "with timeout of 5 seconds\n" + body + "\nend timeout"
    }

    func fetchCurrentTrack(from player: PlayerSource) async -> Result? {
        await perform { self.fetchSynchronously(from: player) }
    }

    func perform<T: Sendable>(_ operation: @escaping @Sendable () -> T?) async -> T? {
        let cancellation = ScriptCancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    guard !cancellation.isCancelled else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: autoreleasepool(invoking: operation))
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    private func fetchSynchronously(from player: PlayerSource) -> Result? {
        guard player.isRunning else { return Result(state: "stopped") }
        if compiled[player] == nil {
            let script = NSAppleScript(source: Self.source(for: player))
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
            if !data.isEmpty { result.artwork = ImageLoader.cgImage(from: data, maxPixel: 1200) }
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

/// キューに投入済みの処理を、メインスレッドを待たせずに取り消すためのフラグ。
private final class ScriptCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
    }
}

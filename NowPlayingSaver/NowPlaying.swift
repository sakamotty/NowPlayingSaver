import AppKit
import Carbon
import os

let appLog = Logger(subsystem: "local.nowplayingsaver.app", category: "music")

enum PlayerState: String {
    case playing, paused, stopped, unknown
}

struct TrackInfo: Equatable {
    var state: PlayerState = .unknown
    var name = ""
    var artist = ""
    var album = ""
    var year = ""
    var artwork: NSImage?

    var key: String { [name, artist, album].joined(separator: "\u{1F}") }

    func text(for kind: BlockKind) -> String {
        switch kind {
        case .artwork: ""
        case .title: name
        case .artist: artist
        case .album: year.isEmpty ? album : (album.isEmpty ? "[\(year)]" : "\(album) [\(year)]")
        }
    }
}

/// ミュージックアプリの再生状態。
/// 曲の変化は分散通知で受け取り(ポーリングなし)、年とジャケットは
/// 「表示中」かつ「曲が変わった」ときだけ AppleScript で取りに行く。
@MainActor
final class NowPlayingService: NSObject, ObservableObject {
    static let shared = NowPlayingService()
    nonisolated static let musicBundleID = "com.apple.Music"

    @Published private(set) var track = TrackInfo()

    private var isActive = false
    private var extrasKey: String?
    private var fetchScheduled = false
    private var permissionRequested = false

    override init() {
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(playerInfoChanged(_:)),
            name: Notification.Name("com.apple.Music.playerInfo"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func playerInfoChanged(_ notification: Notification) {
        guard let info = notification.userInfo else { return }
        var t = track
        let stateString = ((info["Player State"] as? String) ?? "").lowercased()
        t.state = PlayerState(rawValue: stateString) ?? .unknown

        if t.state != .stopped {
            let name = info["Name"] as? String ?? ""
            let artist = info["Artist"] as? String ?? ""
            let album = info["Album"] as? String ?? ""
            let newKey = [name, artist, album].joined(separator: "\u{1F}")
            if newKey != t.key {
                t.name = name
                t.artist = artist
                t.album = album
                t.year = Self.yearString(info["Year"])
                t.artwork = nil
            } else if t.year.isEmpty {
                t.year = Self.yearString(info["Year"])
            }
        }
        track = t
        if isActive {
            fetchExtrasIfNeeded()
        } else {
            requestPermissionIfNeeded()
        }
    }

    /// オートメーションが未確認なら、表示中でないときに一度だけ許可ダイアログを出す。
    /// (全画面表示中に出すとダイアログが隠れてしまうため、表示中は出さない)
    func requestPermissionIfNeeded() {
        guard !permissionRequested, !isActive, isMusicRunning else { return }
        // -1744 = errAEEventWouldRequireUserConsent(まだ許可も拒否もされていない)
        let status = MusicScript.permissionStatus(ask: false)
        appLog.info("automation status(ask:false) = \(status, privacy: .public)")
        guard status == -1744 else { return }
        permissionRequested = true
        Task.detached(priority: .utility) {
            let result = MusicScript.permissionStatus(ask: true)
            appLog.info("automation status(ask:true) = \(result, privacy: .public)")
        }
    }

    func activate() {
        isActive = true
        fetchExtrasIfNeeded(force: track.state == .unknown)
    }

    func deactivate() {
        isActive = false
    }

    private static func yearString(_ value: Any?) -> String {
        if let n = value as? NSNumber, n.intValue > 0 { return String(n.intValue) }
        if let s = value as? String, !s.isEmpty, s != "0" { return s }
        return ""
    }

    private var isMusicRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.musicBundleID).isEmpty
    }

    private func fetchExtrasIfNeeded(force: Bool = false) {
        guard force || (track.state != .stopped && extrasKey != track.key) else { return }
        guard isMusicRunning else {
            // 起動していないミュージックを AppleScript で起こさない
            if track.state == .unknown { track.state = .stopped }
            return
        }
        // 未許可のときに表示中に許可ダイアログを出さない(設定画面から許可してもらう)
        let status = MusicScript.permissionStatus(ask: false)
        guard status == noErr else {
            appLog.info("skip fetch: automation status = \(status, privacy: .public)")
            return
        }
        guard !fetchScheduled else { return }
        fetchScheduled = true
        Task { @MainActor in
            self.fetchScheduled = false
            guard self.isActive else { return }
            self.apply(MusicScript.fetchCurrentTrack())
        }
    }

    private func apply(_ result: MusicScript.Result?) {
        guard let result else { return }
        var t = track
        t.state = PlayerState(rawValue: result.state) ?? .unknown
        if t.state == .stopped {
            track = t
            return
        }
        t.name = result.name
        t.artist = result.artist
        t.album = result.album
        t.year = result.year > 0 ? String(result.year) : ""
        t.artwork = result.artwork.flatMap { ImageLoader.image(from: $0, maxPixel: 1200) }
        extrasKey = t.key
        track = t
    }
}

@MainActor
enum MusicScript {
    struct Result {
        var state: String
        var name = ""
        var artist = ""
        var album = ""
        var year = 0
        var artwork: Data?
    }

    // 注意: "st" などの短い変数名はミュージックの用語と衝突してコンパイルに失敗するので、np 接頭辞を付ける
    private static let source = """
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

    private static var compiled: NSAppleScript?

    static func fetchCurrentTrack() -> Result? {
        if compiled == nil {
            let script = NSAppleScript(source: source)
            var error: NSDictionary?
            script?.compileAndReturnError(&error)
            if let error {
                appLog.error("AppleScript compile error: \(String(describing: error), privacy: .public)")
                return nil
            }
            compiled = script
        }
        guard let script = compiled else { return nil }
        var error: NSDictionary?
        let desc = script.executeAndReturnError(&error)
        if let error {
            appLog.error("AppleScript error: \(String(describing: error), privacy: .public)")
            return nil
        }
        guard desc.numberOfItems >= 1, let state = desc.atIndex(1)?.stringValue else { return nil }
        var result = Result(state: state.lowercased())
        guard desc.numberOfItems >= 6 else { return result }
        result.name = desc.atIndex(2)?.stringValue ?? ""
        result.artist = desc.atIndex(3)?.stringValue ?? ""
        result.album = desc.atIndex(4)?.stringValue ?? ""
        result.year = Int(desc.atIndex(5)?.int32Value ?? 0)
        if let art = desc.atIndex(6), art.descriptorType != typeNull, art.descriptorType != typeType {
            let data = art.data
            if !data.isEmpty { result.artwork = data }
        }
        return result
    }

    /// オートメーション(Apple Events)の許可状態。ask=true なら必要に応じて許可ダイアログを出す(ブロックする)。
    nonisolated static func permissionStatus(ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: NowPlayingService.musicBundleID)
        guard let desc = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
    }
}

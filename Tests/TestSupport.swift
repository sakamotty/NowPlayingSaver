import AppKit
import XCTest
@testable import NowPlayingSaverCore

@MainActor
final class TestSettings {
    let domain = "NowPlayingSaverTests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let store: SettingsStore

    init() {
        defaults = UserDefaults(suiteName: domain)!
        store = SettingsStore(defaults: defaults)
        store.slowOnBattery = false
    }

    deinit { defaults.removePersistentDomain(forName: domain) }
}

@MainActor
func mainTurn() async {
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
    }
}

@MainActor
func eventually(file: StaticString = #filePath, line: UInt = #line,
                _ condition: @escaping @MainActor () async -> Bool) async {
    for _ in 0..<3000 {
        if await condition() { return }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    XCTFail("条件が満たされませんでした", file: file, line: line)
}

func testImage(red: CGFloat = 1, green: CGFloat = 0, blue: CGFloat = 0) -> CGImage {
    let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    return context.makeImage()!
}

actor Requests<Value: Sendable> {
    private(set) var count = 0
    private(set) var returned = 0
    private var pending: [Int: CheckedContinuation<Value?, Never>] = [:]

    func request() async -> Value? {
        let id = count
        count += 1
        let value = await withCheckedContinuation { pending[id] = $0 }
        returned += 1
        return value
    }

    func finish(_ id: Int, with value: Value?) {
        pending.removeValue(forKey: id)?.resume(returning: value)
    }
}

@MainActor
final class MusicFixture {
    var running: Set<PlayerSource> = [.music]
    let scripts = Requests<PlayerScript.Result>()
    let artwork = Requests<CGImage>()
    lazy var service = NowPlayingService(dependencies: .init(
        isRunning: { [unowned self] in self.running.contains($0) },
        permission: { _, _ in noErr },
        fetch: { [scripts] _ in await scripts.request() },
        artwork: { [artwork] _ in await artwork.request() }
    ), observePlayers: false)

    func notify(_ name: String, state: String = "Playing", source: PlayerSource = .music) {
        service.playerInfoChanged(PlayerNotification(source: source,
            userInfo: ["Player State": state, "Name": name]))
    }

    func result(_ name: String, state: String = "playing", image: CGImage? = nil,
                url: URL? = nil) -> PlayerScript.Result {
        PlayerScript.Result(state: state, name: name, artwork: image, artworkURL: url)
    }
}

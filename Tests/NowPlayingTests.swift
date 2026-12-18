import AppKit
import XCTest
@testable import NowPlayingSaverCore

@MainActor
final class NowPlayingTests: XCTestCase {
    func testInitialFetchWorksWithoutPlayerNotification() async {
        let f = MusicFixture()
        defer { f.service.deactivate() }
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: f.result("A", image: testImage()))
        await eventually { f.service.track.name == "A" && f.service.track.artwork != nil }
    }

    func testABAWhileInactiveRefetchesArtwork() async {
        let f = MusicFixture()
        defer { f.service.deactivate() }
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: f.result("A", image: testImage()))
        await eventually { f.service.track.artwork != nil }
        f.service.deactivate()
        f.notify("B")
        f.notify("A")
        XCTAssertNil(f.service.track.artwork)
        f.service.activate()
        await eventually { await f.scripts.count == 2 }
        await f.scripts.finish(1, with: f.result("A", image: testImage()))
        await eventually { f.service.track.name == "A" && f.service.track.artwork != nil }
    }

    func testFailedSpotifyArtworkRetriesOnNextDisplay() async {
        let f = MusicFixture()
        f.running = [.spotify]
        defer { f.service.deactivate() }
        let result = f.result("A", url: URL(string: "https://example.invalid/artwork")!)
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: result)
        await eventually { await f.artwork.count == 1 }
        await f.artwork.finish(0, with: nil)
        await eventually { await f.artwork.returned == 1 }
        await mainTurn()
        XCTAssertNil(f.service.track.artwork)
        f.service.deactivate()
        f.service.activate()
        await eventually { await f.scripts.count == 2 }
        await f.scripts.finish(1, with: result)
        await eventually { await f.artwork.count == 2 }
        await f.artwork.finish(1, with: testImage())
        await eventually { f.service.track.artwork != nil }
    }

    func testCancelledSpotifyDownloadRetriesWhenDisplayReopens() async {
        let f = MusicFixture()
        f.running = [.spotify]
        defer { f.service.deactivate() }
        let result = f.result("A", url: URL(string: "https://example.invalid/artwork")!)
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: result)
        await eventually { await f.artwork.count == 1 }
        f.service.deactivate()
        f.service.activate()
        await eventually { await f.scripts.count == 2 }
        await f.scripts.finish(1, with: result)
        await eventually { await f.artwork.count == 2 }
        await f.artwork.finish(0, with: testImage())
        await eventually { await f.artwork.returned == 1 }
        await mainTurn()
        XCTAssertNil(f.service.track.artwork, "前回表示のキャンセル済み画像は反映しない")
        await f.artwork.finish(1, with: testImage(red: 0, blue: 1))
        await eventually { f.service.track.artwork != nil }
    }

    func testRepeatedUnchangedNotificationsDoNotRetryFailedArtwork() async {
        let f = MusicFixture()
        f.running = [.spotify]
        defer { f.service.deactivate() }
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: f.result("A", url: URL(string: "https://example.invalid/artwork")!))
        await eventually { await f.artwork.count == 1 }
        await f.artwork.finish(0, with: nil)
        await eventually { await f.artwork.returned == 1 }
        await mainTurn()
        for _ in 0..<20 { f.notify("A", source: .spotify) }
        await mainTurn()
        let count = await f.scripts.count
        XCTAssertEqual(count, 1, "失敗後の同じ内容の通知では取得を繰り返さない")
        // 修正前のコードでこのテストが失敗した場合も、待ち合わせを残さない。
        for id in 1..<max(count, 1) { await f.scripts.finish(id, with: nil) }
    }

    func testPlaybackChangeRetriesFailedArtwork() async {
        let f = MusicFixture()
        f.running = [.spotify]
        defer { f.service.deactivate() }
        let url = URL(string: "https://example.invalid/artwork")!
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: f.result("A", url: url))
        await eventually { await f.artwork.count == 1 }
        await f.artwork.finish(0, with: nil)
        await eventually { await f.artwork.returned == 1 }
        await mainTurn()
        f.notify("A", state: "Paused", source: .spotify)
        await eventually { await f.scripts.count == 2 }
        await f.scripts.finish(1, with: f.result("A", state: "paused", url: url))
        await eventually { await f.artwork.count == 2 }
        await f.artwork.finish(1, with: testImage())
        await eventually { f.service.track.artwork != nil }
        XCTAssertEqual(f.service.track.state, .paused)
    }

    func testScriptFailureWaitsForNextActivationInsteadOfPolling() async {
        let f = MusicFixture()
        defer { f.service.deactivate() }
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: nil)
        await eventually { await f.scripts.returned == 1 }
        await mainTurn()
        let count = await f.scripts.count
        XCTAssertEqual(count, 1)
        XCTAssertEqual(f.service.track.state, .unknown)
        f.service.deactivate()
        f.service.activate()
        await eventually { await f.scripts.count == 2 }
        await f.scripts.finish(1, with: f.result("Recovered"))
        await eventually { f.service.track.name == "Recovered" }
    }

    func testNotificationsDuringFetchDiscardOldResultAndCoalesceRefresh() async {
        let f = MusicFixture()
        defer { f.service.deactivate() }
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        f.notify("B")
        f.notify("C")
        await f.scripts.finish(0, with: f.result("A", image: testImage()))
        await eventually { await f.scripts.count == 2 }
        XCTAssertEqual(f.service.track.name, "C")
        XCTAssertNil(f.service.track.artwork)
        await f.scripts.finish(1, with: f.result("C", image: testImage()))
        await eventually { f.service.track.name == "C" && f.service.track.artwork != nil }
        let count = await f.scripts.count
        XCTAssertEqual(count, 2)
    }

    func testStoppedNotificationRejectsPendingFetchWithoutRetrying() async {
        let f = MusicFixture()
        defer { f.service.deactivate() }
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        f.notify("", state: "Stopped")
        await f.scripts.finish(0, with: f.result("Old", image: testImage()))
        await eventually { await f.scripts.returned == 1 }
        await mainTurn()
        XCTAssertEqual(f.service.track.state, .stopped)
        let count = await f.scripts.count
        XCTAssertEqual(count, 1)
    }

    func testOldDisplaySessionCannotOverwriteNewSession() async {
        let f = MusicFixture()
        defer { f.service.deactivate() }
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        f.service.deactivate()
        f.service.activate()
        await eventually { await f.scripts.count == 2 }
        await f.scripts.finish(1, with: f.result("New", image: testImage()))
        await eventually { f.service.track.name == "New" }
        await f.scripts.finish(0, with: f.result("Old", image: testImage()))
        await eventually { await f.scripts.returned == 2 }
        await mainTurn()
        XCTAssertEqual(f.service.track.name, "New")
    }

    func testMissingPlayerIsPrunedBeforeCacheCheckAndOtherPlayerSelected() async {
        let f = MusicFixture()
        defer { f.service.deactivate() }
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: f.result("Music", image: testImage()))
        await eventually { f.service.track.artwork != nil }
        f.service.deactivate()
        f.running = [.spotify]
        f.notify("Spotify", state: "Paused", source: .spotify)
        XCTAssertEqual(f.service.track.source, .music)
        f.service.activate()
        XCTAssertEqual(f.service.track.source, .spotify)
        XCTAssertEqual(f.service.track.state, .paused)
        await eventually { await f.scripts.count == 2 }
        await f.scripts.finish(1, with: f.result("Spotify", state: "paused"))
        f.service.playerDidTerminate(.spotify)
        XCTAssertEqual(f.service.track.state, .unknown)
    }

    func testTerminationAndRelaunchInvalidatePendingResult() async {
        let f = MusicFixture()
        defer { f.service.deactivate() }
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        f.running = []
        f.service.playerDidTerminate(.music)
        XCTAssertEqual(f.service.track.state, .unknown)
        f.running = [.music]
        f.notify("New")
        await eventually { await f.scripts.count == 2 }
        await f.scripts.finish(1, with: f.result("New", image: testImage()))
        await eventually { f.service.track.name == "New" && f.service.track.artwork != nil }
        await f.scripts.finish(0, with: f.result("Old", image: testImage()))
        await eventually { await f.scripts.returned == 2 }
        await mainTurn()
        XCTAssertEqual(f.service.track.name, "New")
    }

    func testOldSpotifyDownloadCannotReplaceNewArtwork() async {
        let f = MusicFixture()
        f.running = [.spotify]
        defer { f.service.deactivate() }
        let url = URL(string: "https://example.invalid/artwork")!
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: f.result("A", url: url))
        await eventually { await f.artwork.count == 1 }
        f.notify("B", source: .spotify)
        await eventually { await f.scripts.count == 2 }
        await f.scripts.finish(1, with: f.result("B", url: url))
        await eventually { await f.artwork.count == 2 }
        await f.artwork.finish(1, with: testImage(red: 0, green: 1))
        await eventually { f.service.track.name == "B" && f.service.track.artwork != nil }
        let displayed = f.service.track.artwork
        await f.artwork.finish(0, with: testImage())
        await eventually { await f.artwork.returned == 2 }
        await mainTurn()
        XCTAssertTrue(f.service.track.artwork === displayed)
    }

    func testTrackWithoutArtworkIsCachedAndDemoDoesNotFetch() async {
        let f = MusicFixture()
        f.service.activate()
        await eventually { await f.scripts.count == 1 }
        await f.scripts.finish(0, with: f.result("No artwork"))
        await eventually { f.service.track.name == "No artwork" }
        f.service.deactivate()
        f.service.activate()
        await mainTurn()
        let count = await f.scripts.count
        XCTAssertEqual(count, 1)
        f.service.deactivate()

        let demo = TrackInfo(state: .playing, name: "Demo")
        let service = NowPlayingService(dependencies: .init(
            isRunning: { _ in XCTFail("デモ中は音楽アプリを照会しない"); return false }
        ), observePlayers: false, demoTrack: demo)
        service.activate()
        service.requestPermissionIfNeeded()
        XCTAssertEqual(service.track, demo)
        service.deactivate()
    }
}

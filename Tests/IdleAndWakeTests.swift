import AppKit
import XCTest
@testable import NowPlayingSaverCore

@MainActor
final class IdleAndWakeTests: XCTestCase {
    func testWillSleepBlocksDeferredResumeInEitherObserverOrder() async {
        for dismissFirst in [true, false] {
            let settings = TestSettings()
            let center = NotificationCenter()
            let monitor = IdleMonitor(center: center, idleSeconds: { 600 },
                                      screenLocked: { false }, displayAssertion: { false })
            var shows = 0
            monitor.onIdle = { shows += 1; monitor.pause() }
            var token: NSObjectProtocol?
            func observeDismiss() {
                token = center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { monitor.resume() }
                }
            }
            if dismissFirst { observeDismiss() }
            monitor.start(settings: settings.store)
            if !dismissFirst { observeDismiss() }
            XCTAssertEqual(shows, 1)
            center.post(name: NSWorkspace.willSleepNotification, object: nil)
            await mainTurn()
            XCTAssertEqual(shows, 1)
            center.post(name: NSWorkspace.didWakeNotification, object: nil)
            XCTAssertEqual(shows, 2)
            center.removeObserver(token!)
            monitor.stop()
        }
    }

    func testSystemDisplayAndSessionSuspensionsAreIndependent() async {
        let settings = TestSettings()
        let center = NotificationCenter()
        let monitor = IdleMonitor(center: center, idleSeconds: { 600 },
                                  screenLocked: { false }, displayAssertion: { false })
        defer { monitor.stop() }
        var shows = 0
        monitor.onIdle = { shows += 1; monitor.pause() }
        monitor.start(settings: settings.store)
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        monitor.resume()
        await mainTurn()
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        XCTAssertEqual(shows, 1, "システムのスリープは別の復帰通知で解除しない")
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        XCTAssertEqual(shows, 2)

        center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        monitor.resume()
        await mainTurn()
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        XCTAssertEqual(shows, 2, "ディスプレイ復帰では非アクティブセッションを再開しない")
        center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        XCTAssertEqual(shows, 3)
    }

    func testPendingResumeCannotUndoNewPause() async {
        let settings = TestSettings()
        let center = NotificationCenter()
        var idle: TimeInterval = 0
        let monitor = IdleMonitor(center: center, idleSeconds: { idle },
                                  screenLocked: { false }, displayAssertion: { false })
        defer { monitor.stop() }
        var shows = 0
        monitor.onIdle = { shows += 1 }
        monitor.start(settings: settings.store)
        monitor.pause()
        monitor.resume()
        monitor.pause() // 再開の実行前に次の表示が始まった場合
        idle = 600
        await mainTurn()
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        XCTAssertEqual(shows, 0)
    }

    func testAutomaticDisplayDisabledStaysDisabledAfterResume() async {
        let settings = TestSettings()
        settings.store.autoShowEnabled = false
        let center = NotificationCenter()
        let monitor = IdleMonitor(center: center, idleSeconds: { 600 },
                                  screenLocked: { false }, displayAssertion: { false })
        defer { monitor.stop() }
        monitor.onIdle = { XCTFail("自動表示をオフにした場合は再表示しない") }
        monitor.start(settings: settings.store)
        monitor.resume()
        await mainTurn()
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
    }

    func testFirstWakeInputContinuesButContinuousInputDoesNotExtendGrace() {
        var state = WakeInputState(lastInputAt: Date(timeIntervalSince1970: 0), dimThreshold: 60)
        XCTAssertTrue(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 100)))
        let deadline = state.graceUntil
        for step in 1...14 {
            XCTAssertTrue(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 100 + Double(step) * 0.1)))
            XCTAssertEqual(state.graceUntil, deadline)
        }
        XCTAssertFalse(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 101.6)))
    }

    func testDuplicateHIDEventCannotExtendGraceOrMoveLastInputBackwards() {
        var state = WakeInputState(lastInputAt: Date(timeIntervalSince1970: 0), dimThreshold: 60)
        XCTAssertTrue(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 100)))
        XCTAssertTrue(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 101)))
        XCTAssertTrue(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 100)))
        XCTAssertEqual(state.lastInputAt, Date(timeIntervalSince1970: 101))
        XCTAssertEqual(state.graceUntil, Date(timeIntervalSince1970: 101.5))
        XCTAssertFalse(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 102)))
        XCTAssertTrue(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 200)))
        XCTAssertEqual(state.graceUntil, Date(timeIntervalSince1970: 201.5))
    }

    func testNormalInputAndDisabledDimmingAreNotWakeInput() {
        var state = WakeInputState(lastInputAt: Date(timeIntervalSince1970: 90), dimThreshold: 60)
        XCTAssertFalse(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 100)))
        state.dimThreshold = .infinity
        XCTAssertFalse(state.consumeIfNeeded(at: Date(timeIntervalSince1970: 1000)))
    }
}

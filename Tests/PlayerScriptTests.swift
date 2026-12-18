import Foundation
import XCTest
@testable import NowPlayingSaverCore

/// テスト用の処理順だけを記録し、音楽アプリにはアクセスしない。
private final class ExecutionLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [Int] = []
    func append(_ value: Int) {
        lock.lock()
        defer { lock.unlock() }
        entries.append(value)
    }
    var values: [Int] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }
}

@MainActor
final class PlayerScriptTests: XCTestCase {
    func testWorkerIsSerialAndDoesNotBlockMainActor() async {
        let runner = PlayerScript()
        let log = ExecutionLog()
        let started = expectation(description: "バックグラウンド処理開始")
        let release = DispatchSemaphore(value: 0)
        let first = Task {
            await runner.perform { () -> Bool? in
                log.append(1)
                started.fulfill()
                _ = release.wait(timeout: .now() + 5)
                log.append(2)
                return !Thread.isMainThread
            }
        }
        await fulfillment(of: [started], timeout: 3)
        let second = Task {
            await runner.perform { () -> Bool? in
                log.append(3)
                return !Thread.isMainThread
            }
        }
        // 最初の処理が待っていても、この MainActor の処理は進められる。
        await mainTurn()
        XCTAssertEqual(log.values, [1])
        release.signal()
        let firstResult = await first.value
        let secondResult = await second.value
        XCTAssertEqual(firstResult, true)
        XCTAssertEqual(secondResult, true)
        XCTAssertEqual(log.values, [1, 2, 3])
    }

    func testCancelledQueuedWorkDoesNotRun() async {
        let runner = PlayerScript()
        let log = ExecutionLog()
        let started = expectation(description: "先行処理開始")
        let release = DispatchSemaphore(value: 0)
        let first = Task {
            await runner.perform { () -> Int? in
                started.fulfill()
                _ = release.wait(timeout: .now() + 5)
                return 1
            }
        }
        await fulfillment(of: [started], timeout: 3)
        let second = Task {
            await runner.perform { () -> Int? in log.append(2); return 2 }
        }
        await mainTurn()
        second.cancel()
        release.signal()
        _ = await first.value
        let result = await second.value
        XCTAssertNil(result)
        XCTAssertEqual(log.values, [])
    }
}

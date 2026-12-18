import AppKit
import Combine
import CoreGraphics
import IOKit.pwr_mgt

/// 操作が一定時間ないことを検出する。
/// 常時ポーリングはせず、「残り時間」後に1回だけ発火するタイマーを都度張り直す。
@MainActor
final class IdleMonitor {
    var onIdle: (() -> Void)?

    private var timer: Timer?
    private var paused = false
    private var displaysAsleep = false
    private var systemAsleep = false
    private var sessionInactive = false
    private var resumeGeneration = 0
    private var observers: [NSObjectProtocol] = []
    private var cancellables: Set<AnyCancellable> = []
    private weak var settings: SettingsStore?
    private let center: NotificationCenter
    private let idleSeconds: () -> TimeInterval
    private let screenLocked: () -> Bool
    private let displayAssertion: () -> Bool

    init(center: NotificationCenter = NSWorkspace.shared.notificationCenter,
         idleSeconds: @escaping () -> TimeInterval = IdleMonitor.secondsSinceLastInput,
         screenLocked: @escaping () -> Bool = IdleMonitor.isScreenLocked,
         displayAssertion: @escaping () -> Bool = IdleMonitor.someoneHoldsDisplayAssertion) {
        self.center = center
        self.idleSeconds = idleSeconds
        self.screenLocked = screenLocked
        self.displayAssertion = displayAssertion
    }

    private var threshold: TimeInterval {
        max(60, (settings?.idleMinutes ?? 5) * 60)
    }

    func start(settings: SettingsStore) {
        self.settings = settings

        func observe(_ name: Notification.Name, _ block: @escaping @MainActor (IdleMonitor) -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if let self { block(self) }
                }
            })
        }
        observe(NSWorkspace.screensDidSleepNotification) { $0.displaysAsleep = true; $0.cancelTimer() }
        observe(NSWorkspace.screensDidWakeNotification) { $0.displaysAsleep = false; $0.schedule() }
        observe(NSWorkspace.willSleepNotification) { $0.systemAsleep = true; $0.cancelTimer() }
        observe(NSWorkspace.didWakeNotification) { $0.systemAsleep = false; $0.schedule() }
        observe(NSWorkspace.sessionDidResignActiveNotification) { $0.sessionInactive = true; $0.cancelTimer() }
        observe(NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionInactive = false; $0.schedule() }

        settings.$idleMinutes
            .dropFirst()
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.schedule() }
            }
            .store(in: &cancellables)
        settings.$autoShowEnabled
            .dropFirst()
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.schedule() }
            }
            .store(in: &cancellables)

        schedule()
    }

    func pause() {
        resumeGeneration += 1
        paused = true
        cancelTimer()
    }

    func resume() {
        resumeGeneration += 1
        let generation = resumeGeneration
        // 同じシステム通知を受けた全オブザーバーが停止理由を記録してから再開する。
        // その間に別の表示が始まった場合は pause() がこの再開を無効にする。
        DispatchQueue.main.async { [weak self] in
            guard let self, self.resumeGeneration == generation else { return }
            self.paused = false
            self.schedule()
        }
    }

    func stop() {
        pause()
        observers.forEach { center.removeObserver($0) }
        observers.removeAll()
        cancellables.removeAll()
        settings = nil
    }

    private func cancelTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func schedule() {
        cancelTimer()
        // 自動表示オフのときはタイマー自体を張らない(待機中の処理ゼロ)
        guard !paused, !displaysAsleep, !systemAsleep, !sessionInactive,
              settings?.autoShowEnabled ?? true else { return }
        let remaining = threshold - idleSeconds()
        if remaining <= 1 {
            evaluate()
        } else {
            arm(after: remaining)
        }
    }

    private func arm(after seconds: TimeInterval) {
        let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule() }
        }
        // 発火タイミングは多少ずれてよいので tolerance を大きく取り、CPU の起床をまとめてもらう
        t.tolerance = min(max(seconds * 0.1, 5), 30)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func evaluate() {
        let blockedByAssertion = (settings?.respectAssertions ?? true) && displayAssertion()
        if screenLocked() || blockedByAssertion {
            arm(after: 60)
            return
        }
        onIdle?()
    }

    // MARK: - System queries

    nonisolated static func secondsSinceLastInput() -> TimeInterval {
        // kCGAnyInputEventType (~0)
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any)
    }

    nonisolated static func secondsSince(_ type: CGEventType) -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: type)
    }

    nonisolated static func isScreenLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    /// 動画再生などでディスプレイのスリープ防止アサーションを持つアプリがあるか
    nonisolated static func someoneHoldsDisplayAssertion() -> Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == 0,
              let dict = status?.takeRetainedValue() as? [String: Any] else { return false }
        let keys = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]
        return keys.contains { ((dict[$0] as? NSNumber)?.intValue ?? 0) > 0 }
    }
}

import Foundation

/// 暗転から復帰させた最初の操作だけが猶予期限を決める。
/// イベント監視と HID の補助確認の両方から呼ばれても期限を延ばさない。
struct WakeInputState {
    var lastInputAt: Date
    var dimThreshold: TimeInterval = .infinity
    private(set) var graceUntil = Date.distantPast

    mutating func consumeIfNeeded(at time: Date) -> Bool {
        if time <= graceUntil {
            lastInputAt = max(lastInputAt, time)
            return true
        }
        guard time.timeIntervalSince(lastInputAt) >= dimThreshold else { return false }
        graceUntil = time.addingTimeInterval(1.5)
        lastInputAt = max(lastInputAt, time)
        return true
    }
}

import Foundation

/// 時計の位置と大きさを画面に対する比率で保存する。
enum ClockLayout {
    static let defaultFrame = NormRect(x: 0.25, y: 0.085, w: 0.50, h: 0.22)
    static let minWidth = 0.15
    static let minHeight = 0.08

    static func clamped(_ frame: NormRect) -> NormRect {
        guard [frame.x, frame.y, frame.w, frame.h].allSatisfy({ $0.isFinite }) else { return defaultFrame }
        let w = min(max(frame.w, minWidth), 1)
        let h = min(max(frame.h, minHeight), 1)
        return NormRect(x: min(max(frame.x, 0), 1 - w),
                        y: min(max(frame.y, 0), 1 - h), w: w, h: h)
    }

    static func moved(_ frame: NormRect, by translation: CGSize, in canvas: CGSize) -> NormRect {
        let start = clamped(frame)
        guard canvas.width > 0, canvas.height > 0 else { return start }
        return clamped(NormRect(x: start.x + translation.width / canvas.width,
                                y: start.y + translation.height / canvas.height, w: start.w, h: start.h))
    }

    static func resized(_ frame: NormRect, by translation: CGSize, in canvas: CGSize) -> NormRect {
        var result = clamped(frame)
        guard canvas.width > 0, canvas.height > 0 else { return result }
        result.w = min(max(result.w + translation.width / canvas.width, minWidth), 1 - result.x)
        result.h = min(max(result.h + translation.height / canvas.height, minHeight), 1 - result.y)
        return result
    }
}

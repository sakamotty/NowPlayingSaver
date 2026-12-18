import SwiftUI

/// 標準スクリーンセーバーに近い、上部中央の日付と大きな時計。
/// 表示中だけ分の境界で更新し、秒単位のタイマーやアニメーションは使わない。
struct ClockOverlay: View {
    let size: CGSize

    private var scale: CGFloat { min(size.width / 1440, size.height / 900) }

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 0) {
                Text(context.date, format: .dateTime.month(.wide).day().weekday(.wide))
                    .font(.system(size: 26 * scale, weight: .semibold))
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 120 * scale, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 8 * scale, y: 2 * scale)
            .padding(.horizontal, 24 * scale)
            .padding(.top, size.height * 0.1)
            .frame(width: size.width, height: size.height, alignment: .top)
            .accessibilityElement(children: .combine)
        }
        .allowsHitTesting(false)
    }
}

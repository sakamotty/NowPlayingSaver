import SwiftUI

/// 分の境界だけで更新する時計。編集中の操作は完了時だけ保存する。
struct ClockOverlay: View {
    @Binding var frame: NormRect
    let size: CGSize
    let editing: Bool
    let alignment: TextAlign

    @State private var liveFrame: NormRect?
    @State private var moveStart: NormRect?
    @State private var resizeStart: NormRect?

    var body: some View {
        let f = ClockLayout.clamped(liveFrame ?? frame)
        let width = f.w * size.width
        let height = f.h * size.height
        TimelineView(.everyMinute) { context in
            ClockFace(date: context.date, width: width, height: height, alignment: alignment)
        }
        .overlay { if editing { editChrome } }
        .contentShape(Rectangle())
        .gesture(moveGesture, including: editing ? .all : .none)
        .position(x: (f.x + f.w / 2) * size.width, y: (f.y + f.h / 2) * size.height)
        .allowsHitTesting(editing)
    }

    private var editChrome: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .foregroundStyle(.white.opacity(0.9))
            Text("時計")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.85), in: RoundedRectangle(cornerRadius: 4))
                .padding(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .offset(y: -24)
            RoundedRectangle(cornerRadius: 3)
                .fill(.white)
                .frame(width: 16, height: 16)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(.black.opacity(0.4)))
                .offset(x: 6, y: 6)
                .gesture(resizeGesture)
        }
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("overlay"))
            .onChanged { value in
                let start = moveStart ?? frame
                moveStart = start
                liveFrame = ClockLayout.moved(start, by: value.translation, in: size)
            }
            .onEnded { _ in commit() }
    }

    private var resizeGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("overlay"))
            .onChanged { value in
                let start = resizeStart ?? frame
                resizeStart = start
                liveFrame = ClockLayout.resized(start, by: value.translation, in: size)
            }
            .onEnded { _ in commit() }
    }

    private func commit() {
        if let liveFrame { frame = liveFrame }
        liveFrame = nil
        moveStart = nil
        resizeStart = nil
    }
}

/// 時計の見た目を、レイアウト操作と分ごとの更新から分離する。
struct ClockFace: View {
    let date: Date
    let width: CGFloat
    let height: CGFloat
    let alignment: TextAlign
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        let scale = min(width / 720, height / 198)
        let glyphs = ClockGlyphs(text: formatted(Self.timeFormat))
        let dateGlyphs = ClockGlyphs(text: formatted(.dateTime.month(.wide).day().weekday(.abbreviated)),
                                    font: .systemFont(ofSize: 26, weight: .regular),
                                    tracking: 0, softening: 0)
        let availableWidth = max(1, width - 24 * scale)
        let dateScale = min(scale, availableWidth / max(1, dateGlyphs.bounds.width))
        VStack(alignment: alignment.horizontal, spacing: 12 * scale) {
            GlassClockText(glyphs: dateGlyphs, scale: dateScale)
                .frame(height: max(31 * scale, dateGlyphs.bounds.height * dateScale))
            GlassClockText(glyphs: glyphs, scale: min(scale, availableWidth / max(1, glyphs.bounds.width)))
        }
        .padding(.horizontal, 12 * scale)
        .padding(.vertical, 4 * scale)
        .frame(width: width, height: height, alignment: Alignment(horizontal: alignment.horizontal, vertical: .top))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date, format: .dateTime.month(.wide).day().weekday(.wide).hour().minute()))
    }

    /// macOS 標準のロック画面の時計と同じく、12 時間表示でも AM/PM は出さず数字だけにする。
    /// 読み上げ用のラベルには AM/PM を残す。
    static let timeFormat = Date.FormatStyle.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()

    private func formatted(_ format: Date.FormatStyle) -> String {
        Self.text(date, format: format, locale: locale, calendar: calendar, timeZone: timeZone)
    }

    static func text(_ date: Date, format: Date.FormatStyle, locale: Locale, calendar: Calendar, timeZone: TimeZone) -> String {
        var style = format
        style.locale = locale
        style.calendar = calendar
        style.timeZone = timeZone
        return date.formatted(style)
    }
}

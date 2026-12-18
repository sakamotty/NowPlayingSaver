import AppKit
import CoreText
import SwiftUI

/// 文字の輪郭そのものをガラスの形にする。背景パネルは作らない。
struct ClockGlyphs: Shape {
    let outline: CGPath
    let bounds: CGRect

    init(text: String) {
        let base = NSFont.monospacedDigitSystemFont(ofSize: 120, weight: .semibold)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 120) } ?? base
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = attributes[kCTFontAttributeName] as! CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for index in 0..<count {
                if let glyph = CTFontCreatePathForGlyph(runFont, glyphs[index], nil) {
                    path.addPath(glyph, transform: CGAffineTransform(translationX: positions[index].x, y: positions[index].y))
                }
            }
        }
        outline = path
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let advance = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        // インクの輪郭ではなく行のメトリクスで揃え、分が変わっても数字が横に跳ねないようにする。
        bounds = CGRect(x: 0, y: -descent, width: advance, height: ascent + descent)
    }

    func path(in rect: CGRect) -> Path {
        let bounds = bounds
        guard bounds.width > 0, bounds.height > 0 else { return Path() }
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        // Core Text の上向きの Y 軸を SwiftUI に合わせ、中央に収める。
        let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale,
                                         tx: rect.midX - bounds.midX * scale,
                                         ty: rect.midY + bounds.midY * scale)
        return Path(outline).applying(transform)
    }
}

struct GlassClockText: View {
    let glyphs: ClockGlyphs
    let scale: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if reduceTransparency {
                glyphs.fill(.white)
            } else if #available(macOS 26.0, *) {
                Color.clear
                    .glassEffect(.clear.tint(.white.opacity(0.18)), in: glyphs)
                    .overlay { highlights }
            } else {
                glyphs.fill(.ultraThinMaterial)
                    .overlay {
                        glyphs.fill(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.12), .white.opacity(0.3)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    .overlay { highlights }
            }
        }
        .frame(width: max(1, glyphs.bounds.width * scale), height: max(1, glyphs.bounds.height * scale))
        .shadow(color: .black.opacity(0.35), radius: 3 * scale, y: 2 * scale)
        .accessibilityHidden(true)
    }

    private var highlights: some View {
        glyphs.stroke(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.15), .white.opacity(0.6)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(0.5, scale))
    }
}

import AppKit
import CoreText
import SwiftUI

/// 文字の輪郭そのものをガラスの形にする。背景パネルは作らない。
struct ClockGlyphs: Shape {
    let outline: CGPath
    let bounds: CGRect

    init(text: String, font: NSFont = .monospacedDigitSystemFont(ofSize: 128, weight: .semibold)) {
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
        let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
        let ink = path.boundingBoxOfPath
        // 等幅の行幅は保ち、上部・下部の大きな行間だけを取り除く。
        // AM/PM や代替フォントの字形も実際の輪郭まで含めて欠けを防ぐ。
        let inset = font.pointSize / 64
        let bottom = min(-inset, ink.isNull ? 0 : ink.minY)
        let top = max(font.capHeight + inset, ink.isNull ? font.capHeight : ink.maxY)
        let left = min(0, ink.isNull ? 0 : ink.minX)
        let right = max(advance, ink.isNull ? advance : ink.maxX)
        bounds = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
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
                    .overlay { sheen }
                    .overlay { highlights }
            } else {
                glyphs.fill(.thinMaterial)
                    .environment(\.colorScheme, .light)
                    .overlay { sheen }
                    .overlay { highlights }
            }
        }
        .frame(width: max(1, glyphs.bounds.width * scale), height: max(1, glyphs.bounds.height * scale))
        .shadow(color: .black.opacity(0.16), radius: 1.2 * scale, y: 0.8 * scale)
        .accessibilityHidden(true)
    }

    private var sheen: some View {
        glyphs.fill(LinearGradient(stops: [
            .init(color: .white.opacity(0.60), location: 0),
            .init(color: .white.opacity(0.36), location: 0.45),
            .init(color: .white.opacity(0.50), location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing))
        .blendMode(.plusLighter)
    }

    private var highlights: some View {
        glyphs.stroke(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.12), .white.opacity(0.55)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(0.3, 0.45 * scale))
    }
}

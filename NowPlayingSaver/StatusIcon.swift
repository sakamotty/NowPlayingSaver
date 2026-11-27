import AppKit

/// メニューバー用のアイコン。アプリアイコン(写真 2 枚 + 音符)と同じ形を 1 色で描いたテンプレート画像。
/// 寸法はアプリアイコン(1024px)上の値で書き、メニューバーの大きさに縮小して描く。
enum StatusIcon {
    /// メニューバーでの大きさ(pt)
    private static let pointSize = NSSize(width: 18, height: 18)
    /// アイコン上の座標 1 単位あたりの pt
    private static let unit: CGFloat = 17.2 / 644
    /// 絵全体の中心(アイコン上の座標)
    private static let artCenter = CGPoint(x: 502, y: 534)
    /// 線の太さとすき間(アイコン上の座標)。小さく表示するので、アプリアイコンより太めにする
    private static let line: CGFloat = 1.4 / unit
    private static let gap: CGFloat = 1.0 / unit
    /// 小さく表示しても音符が見分けられるよう、写真を少し小さく、音符を大きくする
    private static let photoScale: CGFloat = 0.92
    private static let noteScale: CGFloat = 1.3

    static func image() -> NSImage {
        let image = NSImage(size: pointSize)
        for scale in [1, 2, 3] {
            guard let cg = render(scale: CGFloat(scale)) else { continue }
            let rep = NSBitmapImageRep(cgImage: cg)
            rep.size = pointSize
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        image.accessibilityDescription = "Now Playing Saver"
        return image
    }

    private static func render(scale: CGFloat) -> CGImage? {
        let width = Int(pointSize.width * scale), height = Int(pointSize.height * scale)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // 左上原点にして、アイコン上の座標で描けるようにする
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: pointSize.width / 2, y: pointSize.height / 2)
        ctx.scaleBy(x: unit, y: unit)
        ctx.translateBy(x: -artCenter.x, y: -artCenter.y)
        draw(in: ctx)
        return ctx.makeImage()
    }

    private static func draw(in ctx: CGContext) {
        let black = CGColor(gray: 0, alpha: 1)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        /// 拡大縮小中でも、線の太さとすき間は見た目で一定にする
        var currentScale: CGFloat = 1
        func scaled(_ scale: CGFloat, around center: CGPoint, _ body: () -> Void) {
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -center.x, y: -center.y)
            currentScale = scale
            body()
            currentScale = 1
            ctx.restoreGState()
        }
        func stroke(_ path: CGPath) {
            ctx.addPath(path)
            ctx.setStrokeColor(black)
            ctx.setLineWidth(line / currentScale)
            ctx.strokePath()
        }
        /// 下にある線を、すき間を空けて透明に抜く
        func knockout(_ path: CGPath, width: CGFloat) {
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setLineWidth(width / currentScale)
            ctx.strokePath()
            ctx.restoreGState()
        }

        // 写真は左上を基準に縮小する
        scaled(photoScale, around: CGPoint(x: 240, y: 260)) {
        // 後ろの写真(右上がりに傾ける)
        var back = CGAffineTransform(translationX: 447, y: 433).rotated(by: -10.5 * .pi / 180)
        stroke(CGPath(roundedRect: CGRect(x: -224, y: -165, width: 448, height: 330),
                      cornerWidth: 45, cornerHeight: 45, transform: &back))

        // 手前の写真
        let front = CGRect(x: 311, y: 367, width: 463, height: 360)
        let frontPath = CGPath(roundedRect: front, cornerWidth: 42, cornerHeight: 42, transform: nil)
        knockout(frontPath, width: line + gap * 2)
        stroke(frontPath)

        // 山(左下の角から 45° で上がる、大小 2 つの山)
        ctx.saveGState()
        ctx.addPath(frontPath)
        ctx.clip()
        let mountain = CGMutablePath()
        mountain.move(to: CGPoint(x: 311, y: 727))
        mountain.addLine(to: CGPoint(x: 508, y: 530))
        mountain.addLine(to: CGPoint(x: 580, y: 602))
        mountain.addLine(to: CGPoint(x: 650, y: 532))
        mountain.addLine(to: CGPoint(x: 774, y: 656))
        stroke(mountain)
        ctx.restoreGState()
        }

        // 音符は右下を基準に拡大する
        scaled(noteScale, around: CGPoint(x: 824, y: 854)) {
        // 音符(連桁の付いた 8 分音符 2 つ)
        let headRadius = CGSize(width: 49, height: 43)
        let tilt: CGFloat = -20 * .pi / 180
        func head(_ center: CGPoint) -> CGPath {
            var t = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: tilt)
            return CGPath(ellipseIn: CGRect(x: -headRadius.width, y: -headRadius.height,
                                            width: headRadius.width * 2, height: headRadius.height * 2), transform: &t)
        }
        // 傾けた楕円のいちばん右の点。符尾の右端をここにそろえ、玉が線より右に出ないようにする
        let rightmost: CGPoint = {
            var best = CGPoint(x: -CGFloat.infinity, y: 0)
            for i in 0..<720 {
                let a = CGFloat(i) / 720 * 2 * .pi
                let x = headRadius.width * cos(a), y = headRadius.height * sin(a)
                let p = CGPoint(x: x * cos(tilt) - y * sin(tilt), y: x * sin(tilt) + y * cos(tilt))
                if p.x > best.x { best = p }
            }
            return best
        }()
        let head1 = CGPoint(x: 630, y: 810), head2 = CGPoint(x: 775, y: 769)
        let stemWidth: CGFloat = 30
        let right1 = head1.x + rightmost.x, right2 = head2.x + rightmost.x
        let beamThickness: CGFloat = 56
        let beamTopLeft = CGPoint(x: right1 - stemWidth, y: 642)
        let beamTopRight = CGPoint(x: right2, y: 591)

        let note = CGMutablePath()
        note.addPath(head(head1))
        note.addPath(head(head2))
        note.addRect(CGRect(x: right1 - stemWidth, y: beamTopLeft.y, width: stemWidth,
                            height: head1.y + rightmost.y - beamTopLeft.y))
        note.addRect(CGRect(x: right2 - stemWidth, y: beamTopRight.y, width: stemWidth,
                            height: head2.y + rightmost.y - beamTopRight.y))
        let beam = CGMutablePath()
        beam.move(to: beamTopLeft)
        beam.addLine(to: beamTopRight)
        beam.addLine(to: CGPoint(x: beamTopRight.x, y: beamTopRight.y + beamThickness))
        beam.addLine(to: CGPoint(x: beamTopLeft.x, y: beamTopLeft.y + beamThickness))
        beam.closeSubpath()
        note.addPath(beam)

        // 符尾と連桁で囲まれた内側も含めて、写真の線を抜く
        let area = CGMutablePath()
        area.move(to: beamTopLeft)
        area.addLine(to: beamTopRight)
        area.addLine(to: CGPoint(x: beamTopRight.x, y: head2.y))
        area.addLine(to: CGPoint(x: beamTopLeft.x, y: head1.y))
        area.closeSubpath()
        area.addPath(head(head1))
        area.addPath(head(head2))
        knockout(area, width: gap * 2)

        ctx.addPath(note)
        ctx.setFillColor(black)
        ctx.fillPath()
        }
    }
}

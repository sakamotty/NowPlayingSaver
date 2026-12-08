import AppKit

/// スクリーンショット用のデモモード。
/// 起動時の引数 `-DemoMode YES` で、ミュージックや Spotify の代わりに架空の曲を表示する。
/// 曲名などは `-DemoTitle` `-DemoArtist` `-DemoAlbum` `-DemoYear` で変えられる。
/// `-DemoPhotos <フォルダ>` で写真フォルダを(保存された設定を変えずに)差し替え、
/// `-DemoShowAfter <秒>` で起動してから指定の秒数後に表示する。
/// ジャケットはコードで描くので、著作権のある画像を使わずに撮影できる。
enum DemoMode {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "DemoMode") }

    static var photosFolder: URL? {
        guard isEnabled, let path = UserDefaults.standard.string(forKey: "DemoPhotos"), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    static var showAfter: TimeInterval? {
        guard isEnabled, UserDefaults.standard.object(forKey: "DemoShowAfter") != nil else { return nil }
        return max(0, UserDefaults.standard.double(forKey: "DemoShowAfter"))
    }

    static func track() -> TrackInfo {
        let defaults = UserDefaults.standard
        var t = TrackInfo()
        t.state = .playing
        t.name = defaults.string(forKey: "DemoTitle") ?? "Morning Light"
        t.artist = defaults.string(forKey: "DemoArtist") ?? "Quiet Harbor"
        t.album = defaults.string(forKey: "DemoAlbum") ?? "Coastlines"
        t.year = defaults.string(forKey: "DemoYear") ?? "2024"
        t.artwork = DemoArtwork.image(pixels: 1000)
        return t
    }
}

/// 夜明けの海をイメージした、抽象的なジャケット画像
enum DemoArtwork {
    static func image(pixels: Int) -> NSImage? {
        guard let cg = cgImage(pixels: pixels) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: pixels, height: pixels))
    }

    static func cgImage(pixels: Int) -> CGImage? {
        let s = CGFloat(pixels)
        guard let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // 座標は 0〜1(左下が原点)で考える
        ctx.scaleBy(x: s, y: s)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        }

        // 空: 上の藍色から、水平線近くの桃色へ
        let sky = CGGradient(colorsSpace: space,
                             colors: [color(0x1E2A4A), color(0x4B4F7C), color(0xB0789A), color(0xF2B48C)] as CFArray,
                             locations: [0, 0.4, 0.75, 1])!
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0.5, y: 1), end: CGPoint(x: 0.5, y: 0.42), options: [.drawsAfterEndLocation])

        // 太陽のにじみ
        let glow = CGGradient(colorsSpace: space,
                              colors: [color(0xFFE3B0, 0.95), color(0xFFC48A, 0.45), color(0xF2B48C, 0)] as CFArray,
                              locations: [0, 0.35, 1])!
        let sun = CGPoint(x: 0.5, y: 0.47)
        ctx.drawRadialGradient(glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 0.42, options: [])
        ctx.setFillColor(color(0xFFF0D2))
        ctx.fillEllipse(in: CGRect(x: sun.x - 0.11, y: sun.y - 0.11, width: 0.22, height: 0.22))

        // 海: 重なった波(奥ほど明るく)
        let waves: [(y: CGFloat, amp: CGFloat, phase: CGFloat, hex: UInt32)] = [
            (0.44, 0.012, 0.0, 0x8C6F98),
            (0.38, 0.018, 1.3, 0x5E5B8C),
            (0.30, 0.024, 2.4, 0x3C4573),
            (0.20, 0.030, 0.7, 0x27325A),
            (0.09, 0.034, 3.1, 0x18213F),
        ]
        for w in waves {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: 0))
            let steps = 120
            for i in 0...steps {
                let x = CGFloat(i) / CGFloat(steps)
                let y = w.y + w.amp * sin(x * .pi * 3 + w.phase) + w.amp * 0.4 * sin(x * .pi * 7 + w.phase * 2)
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: 1, y: 0))
            path.closeSubpath()
            ctx.addPath(path)
            ctx.setFillColor(color(w.hex))
            ctx.fillPath()
        }

        // 水面に映る光の筋
        for (i, y) in stride(from: CGFloat(0.405), to: 0.2, by: -0.035).enumerated() {
            let width = 0.17 - CGFloat(i) * 0.024
            let rect = CGRect(x: 0.5 - width / 2, y: y, width: width, height: 0.007)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 0.0035, cornerHeight: 0.0035, transform: nil))
            ctx.setFillColor(color(0xFFE6BC, 0.5 - CGFloat(i) * 0.07))
            ctx.fillPath()
        }
        return ctx.makeImage()
    }
}

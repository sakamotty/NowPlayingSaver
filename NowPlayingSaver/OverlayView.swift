import SwiftUI

struct OverlayView: View {
    @ObservedObject var slideshow: SlideshowModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var nowPlaying: NowPlayingService
    @ObservedObject var editState: EditState

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.black
                SlideshowLayer(
                    model: slideshow,
                    size: geo.size,
                    fill: settings.fillScreen,
                    kenBurns: settings.kenBurns,
                    showPlaceholder: editState.isEditing && settings.folderBookmark == nil
                )
                BlocksLayer(settings: settings, nowPlaying: nowPlaying, size: geo.size, editing: editState.isEditing)
                if settings.showClock {
                    ClockOverlay(frame: $settings.clockFrame, size: geo.size, editing: editState.isEditing, alignment: settings.clockAlignment)
                }
                if editState.isEditing {
                    EditToolbar()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(.top, 40)
                }
            }
            .coordinateSpace(name: "overlay")
        }
        .ignoresSafeArea()
    }
}

// MARK: - Slideshow

struct SlideshowLayer: View {
    @ObservedObject var model: SlideshowModel
    let size: CGSize
    let fill: Bool
    let kenBurns: Bool
    let showPlaceholder: Bool

    var body: some View {
        ZStack {
            if let slide = model.current {
                SlideView(slide: slide, size: size, fill: fill, kenBurns: kenBurns,
                          duration: model.effectiveInterval + SlideshowModel.crossfadeDuration)
                    .id(slide.id)
                    .transition(.opacity)
            } else if showPlaceholder {
                Text("写真フォルダが未設定です(設定 > 写真)")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

struct SlideView: View {
    let slide: SlideshowModel.Slide
    let size: CGSize
    let fill: Bool
    let kenBurns: Bool
    let duration: Double

    @State private var zoomed = false

    var body: some View {
        Image(decorative: slide.image, scale: 1)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: fill ? .fill : .fit)
            .frame(width: size.width, height: size.height)
            .scaleEffect(kenBurns && zoomed ? 1.08 : 1.0)
            .clipped()
            .onAppear {
                // Ken Burns は設定でオンのときだけ(常時アニメーションは電力を使うため既定オフ)
                guard kenBurns else { return }
                withAnimation(.linear(duration: duration)) { zoomed = true }
            }
    }
}

// MARK: - Info block

struct BlocksLayer: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var nowPlaying: NowPlayingService
    let size: CGSize
    let editing: Bool

    private var visible: Bool {
        switch nowPlaying.track.state {
        case .playing: true
        case .paused: !settings.hideWhenPaused
        case .stopped, .unknown: false
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if settings.infoBlock.isVisible {
                InfoBlockView(config: $settings.infoBlock, track: nowPlaying.track, canvas: size, editing: editing)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .opacity(editing || visible ? 1 : 0)
        .animation(.easeInOut(duration: 0.8), value: editing || visible)
    }
}

/// ジャケット + 曲名 / アーティスト / アルバム [年] を1つにまとめたブロック。
/// ジャケットが無いときはその分を詰めて文字だけを表示する。
struct InfoBlockView: View {
    @Binding var config: InfoBlockConfig
    let track: TrackInfo
    let canvas: CGSize
    let editing: Bool

    @State private var liveFrame: NormRect?
    @State private var moveStart: NormRect?
    @State private var resizeStart: NormRect?

    private var frame: NormRect { liveFrame ?? config.frame }
    private static let minSize = 0.05

    private struct Line: Identifiable {
        let id: Int
        let text: String
        let scale: Double
        let bold: Bool
        let lineLimit: Int
    }

    var body: some View {
        let f = frame
        let w = f.w * canvas.width
        let h = f.h * canvas.height
        content(size: CGSize(width: w, height: h))
            .frame(width: w, height: h)
            .overlay { if editing { editChrome } }
            .contentShape(Rectangle())
            .gesture(moveGesture, including: editing ? .all : .none)
            .position(x: (f.x + f.w / 2) * canvas.width, y: (f.y + f.h / 2) * canvas.height)
    }

    // MARK: Content

    private var lines: [Line] {
        func pick(_ value: String, _ sample: String) -> String {
            value.isEmpty && editing ? sample : value
        }
        var result: [Line] = []
        if config.showTitle {
            result.append(Line(id: 0, text: pick(track.name, String(localized: "曲名")), scale: 1, bold: config.boldTitle, lineLimit: 2))
        }
        if config.showArtist {
            result.append(Line(id: 1, text: pick(track.artist, String(localized: "アーティスト名")), scale: InfoBlockConfig.artistScale, bold: false, lineLimit: 1))
        }
        if config.showAlbum {
            result.append(Line(id: 2, text: pick(track.albumLine, String(localized: "アルバム名 [2024]")), scale: InfoBlockConfig.albumScale, bold: false, lineLimit: 1))
        }
        return result.filter { !$0.text.isEmpty }
    }

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        let titleSize = max(6, config.fontSize * canvas.height / 1000)
        let pad = titleSize * 0.3
        let artSide = max(0, size.height - pad * 2) * min(max(config.artworkScale, 0.3), 1.0)
        let artwork = config.showArtwork ? track.artwork : nil
        let showPlaceholder = config.showArtwork && artwork == nil && editing
        let lines = self.lines
        let vertical = config.verticalAlignment.vertical
        let anchor = Alignment(horizontal: config.alignment.horizontal, vertical: vertical)

        if artwork != nil || showPlaceholder || !lines.isEmpty {
            HStack(alignment: vertical, spacing: pad) {
                if let artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: artSide, height: artSide)
                        .clipShape(RoundedRectangle(cornerRadius: titleSize * 0.12))
                        .shadow(color: .black.opacity(0.5), radius: 10)
                } else if showPlaceholder {
                    RoundedRectangle(cornerRadius: titleSize * 0.12)
                        .fill(Color.white.opacity(0.15))
                        .overlay(
                            Image(systemName: "music.note")
                                .font(.system(size: artSide * 0.4))
                                .foregroundStyle(.white.opacity(0.6))
                        )
                        .frame(width: artSide, height: artSide)
                }
                if !lines.isEmpty {
                    let syntheticBold = FontCatalog.needsSyntheticBold(family: config.fontFamily, bold: true)
                    VStack(alignment: config.alignment.horizontal, spacing: titleSize * 0.18) {
                        ForEach(lines) { line in
                            let size = titleSize * line.scale
                            Text(line.text)
                                .font(FontCatalog.font(family: config.fontFamily, size: size, bold: line.bold))
                                .modifier(SyntheticBold(active: line.bold && syntheticBold, color: config.color.color, size: size))
                                .lineLimit(line.lineLimit)
                                .minimumScaleFactor(0.4)
                                .multilineTextAlignment(config.alignment.textAlignment)
                        }
                    }
                    .foregroundStyle(config.color.color)
                    .shadow(color: .black.opacity(0.6), radius: titleSize * 0.08)
                }
            }
            .padding(pad)
            .background(
                RoundedRectangle(cornerRadius: titleSize * 0.3)
                    .fill(Color.black.opacity(config.backgroundOpacity))
            )
            .frame(width: size.width, height: size.height, alignment: anchor)
        }
    }

    // MARK: Editing

    private var editChrome: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .foregroundStyle(.white.opacity(0.9))
            Text("曲情報")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.85), in: RoundedRectangle(cornerRadius: 4))
                .padding(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.white)
                .frame(width: 16, height: 16)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black.opacity(0.4)))
                .offset(x: 6, y: 6)
                .gesture(resizeGesture)
                .onHover { inside in
                    if inside { NSCursor.crosshair.push() } else { NSCursor.pop() }
                }
        }
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("overlay"))
            .onChanged { value in
                let start = moveStart ?? config.frame
                moveStart = start
                var f = start
                f.x = clamp(start.x + value.translation.width / canvas.width, 0, 1 - f.w)
                f.y = clamp(start.y + value.translation.height / canvas.height, 0, 1 - f.h)
                liveFrame = f
            }
            .onEnded { _ in commit() }
    }

    private var resizeGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("overlay"))
            .onChanged { value in
                let start = resizeStart ?? config.frame
                resizeStart = start
                var f = start
                f.w = clamp(start.w + value.translation.width / canvas.width, Self.minSize, 1 - f.x)
                f.h = clamp(start.h + value.translation.height / canvas.height, Self.minSize, 1 - f.y)
                liveFrame = f
            }
            .onEnded { _ in commit() }
    }

    private func commit() {
        if let liveFrame { config.frame = liveFrame }
        liveFrame = nil
        moveStart = nil
        resizeStart = nil
    }

    private func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(max(v, lo), max(lo, hi))
    }
}

struct EditToolbar: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.draw")
            Text("ドラッグで移動、右下の角でサイズ変更(Escで終了)")
            Button("設定…") { AppActions.shared.openSettings?() }
            Button("完了") { AppActions.shared.endEditing?() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
    }
}

/// 太字の無いフォントで太字にしたいとき、同じ色の文字をわずかにずらして重ね、太く見せる
struct SyntheticBold: ViewModifier {
    let active: Bool
    let color: Color
    let size: CGFloat

    func body(content: Content) -> some View {
        if active {
            let d = max(0.5, size * 0.022)
            content
                .shadow(color: color, radius: 0, x: d, y: 0)
                .shadow(color: color, radius: 0, x: 0, y: d * 0.5)
        } else {
            content
        }
    }
}

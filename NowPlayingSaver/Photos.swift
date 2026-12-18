import AppKit
import ImageIO
import IOKit.ps
import SwiftUI
import Combine

enum PowerSource {
    static func isOnBattery() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() else { return false }
        return (type as String) == "Battery Power"
    }
}

enum ImageLoader {
    /// ImageIO で画面サイズ程度に縮小して読み込む(元画像のフルデコードを避ける)。
    static func load(url: URL, targetPixelSize target: CGSize, fill: Bool) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              var w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              var h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              w > 0, h > 0 else { return nil }

        if let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue, orientation >= 5 {
            swap(&w, &h)
        }
        let scaleX = target.width / w
        let scaleY = target.height / h
        let scale = min(1, fill ? max(scaleX, scaleY) : min(scaleX, scaleY))
        var maxPixel = max(w, h) * scale
        // 極端なパノラマで巨大にならないよう上限
        maxPixel = min(maxPixel, max(target.width, target.height) * 2)

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixel.rounded(.up)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func image(from data: Data, maxPixel: Int) -> NSImage? {
        guard let cg = cgImage(from: data, maxPixel: maxPixel) else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }

    static func cgImage(from data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// 選択フォルダ内の画像一覧(シャッフル済み)。表示のたびにセキュリティスコープを開閉する。
@MainActor
final class PhotoLibrary {
    nonisolated static let extensions: Set<String> = ["jpg", "jpeg", "heic", "heif", "png"]

    private var files: [URL] = []
    private var index = 0
    private var cachedFolder: URL?
    private var cacheDate: Date?
    private var scopedURL: URL?
    private var generation = 0
    private var scanTask: Task<[URL], Never>?

    func begin(folder: URL?, completion: @escaping @MainActor () -> Void) {
        end()
        guard let folder else {
            files = []
            completion()
            return
        }
        if folder.startAccessingSecurityScopedResource() {
            scopedURL = folder
        }
        if cachedFolder == folder, let date = cacheDate, Date().timeIntervalSince(date) < 6 * 3600, !files.isEmpty {
            completion()
            return
        }
        let gen = generation
        let scan = Task.detached(priority: .utility) { Self.enumerate(folder) }
        scanTask = scan
        Task {
            let list = await scan.value
            guard gen == self.generation else { return }
            self.scanTask = nil
            self.files = list.shuffled()
            self.index = 0
            self.cachedFolder = folder
            self.cacheDate = Date()
            completion()
        }
    }

    func end() {
        generation += 1
        scanTask?.cancel()
        scanTask = nil
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
    }

    func invalidate() {
        end()
        cachedFolder = nil
        files = []
    }

    func next() -> URL? {
        guard !files.isEmpty else { return nil }
        if index >= files.count {
            files.shuffle()
            index = 0
        }
        defer { index += 1 }
        return files[index]
    }

    nonisolated static func enumerate(_ folder: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var result: [URL] = []
        for case let url as URL in enumerator {
            if Task.isCancelled { return [] }
            guard extensions.contains(url.pathExtension.lowercased()) else { continue }
            result.append(url)
        }
        return result
    }
}

/// 表示セッション中のフォルダ変更も扱う。設定の保存後に URL を解決し、
/// stale なブックマークの更新では同じフォルダを読み直さない。
@MainActor
final class SlideshowSession {
    private let settings: SettingsStore
    private let library = PhotoLibrary()
    private var models: [SlideshowModel] = []
    private var folder: URL?
    private var active = false
    private var loading = false
    private var generation = 0
    private var cancellable: AnyCancellable?

    init(settings: SettingsStore) {
        self.settings = settings
        cancellable = settings.$folderBookmark.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.folderChanged() }
            }
    }

    func makeSlideshow(pixelSize: CGSize) -> SlideshowModel {
        let model = SlideshowModel(pixelSize: pixelSize, library: library, settings: settings)
        models.append(model)
        if active && !loading { model.start() }
        return model
    }

    func begin() {
        active = true
        load(settings.resolveFolderURL())
    }

    func end() {
        active = false
        generation += 1
        removeSlideshows()
        library.end()
        folder = nil
        loading = false
    }

    func removeSlideshows() {
        models.forEach { $0.stop() }
        models.removeAll()
    }

    private func folderChanged() {
        guard active else { library.invalidate(); return }
        let resolved = settings.resolveFolderURL()
        guard resolved != folder else { return }
        load(resolved)
    }

    private func load(_ url: URL?) {
        generation += 1
        let gen = generation
        folder = url
        loading = true
        models.forEach { $0.pauseForReload() }
        library.begin(folder: url) { [weak self] in
            guard let self, self.active, self.generation == gen else { return }
            self.loading = false
            self.models.forEach { $0.start() }
        }
    }
}

/// 1画面ぶんのスライドショー。表示中だけタイマーを持ち、停止時は画像も解放する。
@MainActor
final class SlideshowModel: ObservableObject {
    struct Slide: Identifiable {
        let id = UUID()
        let image: CGImage
    }

    static let crossfadeDuration: Double = 1.5

    @Published private(set) var current: Slide?

    let pixelSize: CGSize
    private let library: PhotoLibrary
    private let settings: SettingsStore
    private var timer: Timer?
    private var running = false
    private var generation = 0

    init(pixelSize: CGSize, library: PhotoLibrary, settings: SettingsStore) {
        self.pixelSize = pixelSize
        self.library = library
        self.settings = settings
    }

    var effectiveInterval: TimeInterval {
        var interval = max(5, settings.slideInterval)
        if settings.slowOnBattery && PowerSource.isOnBattery() {
            interval *= max(1, settings.batteryMultiplier)
        }
        return interval
    }

    func start() {
        guard !running else { return }
        running = true
        generation += 1
        advance(animated: current != nil)
    }

    func stop() {
        pauseForReload()
        current = nil
    }

    func pauseForReload() {
        running = false
        generation += 1
        timer?.invalidate()
        timer = nil
    }

    private func advance(animated: Bool, attempts: Int = 0) {
        guard running else { return }
        guard let url = library.next() else {
            current = nil
            return
        }
        let gen = generation
        let size = pixelSize
        let fill = settings.fillScreen
        Task {
            let image = await Task.detached(priority: .utility) {
                ImageLoader.load(url: url, targetPixelSize: size, fill: fill)
            }.value
            guard self.running, gen == self.generation else { return }
            guard let image else {
                if attempts < 5 {
                    self.advance(animated: animated, attempts: attempts + 1)
                } else {
                    self.scheduleNext()
                }
                return
            }
            let slide = Slide(image: image)
            if animated {
                withAnimation(.easeInOut(duration: Self.crossfadeDuration)) { self.current = slide }
            } else {
                self.current = slide
            }
            self.scheduleNext()
        }
    }

    private func scheduleNext() {
        timer?.invalidate()
        let interval = effectiveInterval
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance(animated: true) }
        }
        t.tolerance = interval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}

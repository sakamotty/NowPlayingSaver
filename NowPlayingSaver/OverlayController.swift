import AppKit
import Combine
import SwiftUI

@MainActor
final class EditState: ObservableObject {
    @Published var isEditing = false
}

/// モニタのクロージャから MainActor へ渡すための、NSEvent の必要な値だけのコピー
struct InputEvent: Sendable {
    let type: NSEvent.EventType
    let keyCode: UInt16
    let deltaX: CGFloat
    let deltaY: CGFloat
    /// ⌘⌥⌃⇧ のどれかが押されているか
    let hasModifiers: Bool

    init(_ event: NSEvent) {
        type = event.type
        hasModifiers = !event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        keyCode = event.type == .keyDown ? event.keyCode : 0
        let isMove = [.mouseMoved, .leftMouseDragged, .rightMouseDragged].contains(event.type)
        deltaX = isMove ? event.deltaX : 0
        deltaY = isMove ? event.deltaY : 0
    }
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// 全画面ウィンドウの表示・終了を管理する。表示していない間は何も保持しない。
@MainActor
final class OverlayController {
    enum Mode { case screensaver, editing }

    private(set) var mode: Mode?
    var onDismiss: (() -> Void)?

    private let settings: SettingsStore
    private let nowPlaying: NowPlayingService
    private let library = PhotoLibrary()
    private let editState = EditState()

    private var windows: [NSWindow] = []
    private var slideshows: [SlideshowModel] = []
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var inputCheckTimer: Timer?
    private var shownAt = Date()
    private var mouseTravel: CGFloat = 0
    /// ショートカットで表示したとき、押したままの修飾キーを離すまでは閉じない
    private var ignoringHeldModifiers = false
    private var modifiersReleasedAt = Date.distantPast
    private var previousApp: NSRunningApplication?
    private var cancellables: Set<AnyCancellable> = []

    // ディスプレイがうっすら暗くなったあとの操作は「明るくするだけ」にして、表示を続ける
    /// この時刻までの操作は、画面を明るくした操作の続きとして無視する
    private var wakeGraceUntil = Date.distantPast
    /// 最後に操作があった時刻
    private var lastInputAt = Date()
    /// HID の確認で最後に数えた操作の時刻
    private var lastCheckedInputAt = Date()
    /// 操作が無いままこの秒数がたつと、ディスプレイが暗くなっている可能性がある
    private var dimThreshold: TimeInterval = .infinity

    private static let gracePeriod: TimeInterval = 0.8
    private static let mouseTravelThreshold: CGFloat = 12
    private static let wakeGrace: TimeInterval = 1.5

    init(settings: SettingsStore, nowPlaying: NowPlayingService) {
        self.settings = settings
        self.nowPlaying = nowPlaying
        settings.$folderBookmark
            .dropFirst()
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.library.invalidate() } }
            .store(in: &cancellables)
    }

    func show(_ newMode: Mode, ignoringHeldModifiers: Bool = false) {
        guard mode == nil, let primary = NSScreen.screens.first else { return }
        mode = newMode
        editState.isEditing = newMode == .editing
        shownAt = Date()
        mouseTravel = 0
        self.ignoringHeldModifiers = ignoringHeldModifiers
        modifiersReleasedAt = .distantPast
        wakeGraceUntil = .distantPast
        lastInputAt = Date().addingTimeInterval(-IdleMonitor.secondsSinceLastInput())
        lastCheckedInputAt = Date()
        dimThreshold = .infinity
        if newMode == .screensaver { updateDimThreshold() }

        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front

        buildWindows(primary: primary, mode: newMode)

        library.begin(folder: settings.resolveFolderURL()) { [weak self] in
            guard let self, self.mode != nil else { return }
            self.slideshows.forEach { $0.start() }
        }
        nowPlaying.activate()
        installMonitors()
        observeSystem()

        NSApp.activate()
        for window in windows { window.orderFrontRegardless() }
        windows.first?.makeKey()
        if newMode == .screensaver {
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    /// 編集モードのウィンドウが他のウィンドウの裏に回ったときに前面へ戻す
    func bringToFront() {
        NSApp.activate()
        for window in windows { window.orderFrontRegardless() }
        windows.first?.makeKey()
    }

    func dismiss() {
        guard let oldMode = mode else { return }
        mode = nil
        editState.isEditing = false

        removeMonitors()
        slideshows.forEach { $0.stop() }
        slideshows.removeAll()
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }
        windows.removeAll()
        library.end()
        nowPlaying.deactivate()

        if oldMode == .screensaver {
            previousApp?.activate()
        }
        previousApp = nil
        onDismiss?()
    }

    private func buildWindows(primary: NSScreen, mode: Mode) {
        let screens = mode == .editing ? [primary] : NSScreen.screens
        for screen in screens {
            let isPrimary = screen == primary
            let window = makeWindow(for: screen, mode: mode)
            if isPrimary || settings.allScreens {
                let scale = screen.backingScaleFactor
                let model = SlideshowModel(
                    pixelSize: CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale),
                    library: library,
                    settings: settings
                )
                slideshows.append(model)
                let view = OverlayView(slideshow: model, settings: settings, nowPlaying: nowPlaying, editState: editState)
                window.contentView = NSHostingView(rootView: view)
            }
            windows.append(window)
        }
    }

    /// ディスプレイの構成が変わったとき(つなぎ直し、スリープからの復帰など)、閉じずに作り直す
    private func rebuildWindows() {
        guard let mode, let primary = NSScreen.screens.first else { return }
        slideshows.forEach { $0.stop() }
        slideshows.removeAll()
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }
        windows.removeAll()
        buildWindows(primary: primary, mode: mode)
        slideshows.forEach { $0.start() }
        for window in windows { window.orderFrontRegardless() }
        windows.first?.makeKey()
    }

    private func makeWindow(for screen: NSScreen, mode: Mode) -> NSWindow {
        let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.setFrame(screen.frame, display: false)
        window.level = mode == .screensaver ? .screenSaver : .normal
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return window
    }

    // MARK: - Input handling

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [
            .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .scrollWheel, .mouseMoved, .leftMouseDragged, .rightMouseDragged,
        ]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let input = InputEvent(event)
            let consumed = MainActor.assumeIsolated { self?.handle(input) ?? false }
            return consumed ? nil : event
        }
        guard mode == .screensaver else { return }

        // 他アプリがアクティブなままでもマウス操作を拾う(マウスは権限不要)
        let globalMask: NSEvent.EventTypeMask = [
            .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .mouseMoved, .leftMouseDragged,
        ]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: globalMask) { [weak self] event in
            let input = InputEvent(event)
            MainActor.assumeIsolated { _ = self?.handle(input) }
        }
        startInputCheckTimer()
    }

    /// macOS 14 以降はアクティブ化が拒否されることがあり、その場合キー入力は他アプリへ行く。
    /// 表示中だけ、HID のキー/クリック入力の発生時刻を低頻度で確認する(ディスプレイのスリープ中は止める)。
    private func startInputCheckTimer() {
        inputCheckTimer?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkSystemInput() }
        }
        t.tolerance = 0.25
        RunLoop.main.add(t, forMode: .common)
        inputCheckTimer = t
    }

    private func removeMonitors() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
        inputCheckTimer?.invalidate()
        inputCheckTimer = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    /// 画面がうっすら暗くなっているときの操作なら true。この操作では閉じない
    private func isWakeInput(at time: Date) -> Bool {
        if time <= wakeGraceUntil { return true }
        return time.timeIntervalSince(lastInputAt) >= dimThreshold
    }

    /// 画面を明るくした操作として扱う。続く操作はしばらく無視し、スライドショーを続ける
    private func wake(at time: Date) {
        wakeGraceUntil = max(wakeGraceUntil, time.addingTimeInterval(Self.wakeGrace))
        lastInputAt = max(lastInputAt, time)
        mouseTravel = 0
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    /// - Returns: イベントを消費したら true
    private func handle(_ event: InputEvent) -> Bool {
        switch mode {
        case .editing:
            if event.type == .keyDown, event.keyCode == 53 { // Esc
                dismiss()
                return true
            }
            return false
        case .screensaver:
            let now = Date()
            let elapsed = now.timeIntervalSince(shownAt)
            if case .flagsChanged = event.type, ignoringHeldModifiers {
                if !event.hasModifiers { markModifiersReleased() }
                return true
            }
            if isWakeInput(at: now) {
                wake(at: now)
                return true
            }
            lastInputAt = now
            switch event.type {
            case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
                guard elapsed > Self.gracePeriod else { return true }
                mouseTravel += abs(event.deltaX) + abs(event.deltaY)
                if mouseTravel > Self.mouseTravelThreshold { dismiss() }
            default:
                dismiss()
            }
            return true
        case nil:
            return false
        }
    }

    private func checkSystemInput() {
        guard mode == .screensaver else { return }
        let now = Date()
        guard now.timeIntervalSince(shownAt) > Self.gracePeriod else { return }
        if ignoringHeldModifiers {
            let held = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
            if held.isEmpty { markModifiersReleased() }
        }
        // キー/クリック/スクロールの最後の発生時刻(修飾キーは、ショートカットのキーを離し終わったあとのものだけ)
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        var latest = now.addingTimeInterval(-(types.map(IdleMonitor.secondsSince).min() ?? .infinity))
        if !ignoringHeldModifiers {
            let flags = now.addingTimeInterval(-IdleMonitor.secondsSince(.flagsChanged))
            if flags > modifiersReleasedAt { latest = max(latest, flags) }
        }
        let floor = shownAt.addingTimeInterval(Self.gracePeriod)
        guard latest > floor, latest > lastCheckedInputAt.addingTimeInterval(0.05) else { return }
        lastCheckedInputAt = latest
        if isWakeInput(at: latest) {
            wake(at: latest)
            return
        }
        dismiss()
    }

    private func markModifiersReleased() {
        ignoringHeldModifiers = false
        modifiersReleasedAt = Date()
    }

    /// ディスプレイのスリープ設定から、画面が暗くなり始めるおおよその時間を求める。
    /// macOS はスリープの少し前に画面を暗くするので、スリープの 1 分前からを「暗いかもしれない」とみなす
    private func updateDimThreshold() {
        Task {
            let minutes = await Task.detached(priority: .utility) { DisplaySleepSetting.minutes() }.value
            guard let minutes, minutes > 0 else {
                dimThreshold = .infinity
                return
            }
            dimThreshold = max(30, minutes * 60 - 60)
        }
    }

    // MARK: - System events

    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (OverlayController) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    action(self)
                }
            }
            observers.append((center, token))
        }
        // ディスプレイが真っ暗になったら(スリープ)閉じる。システムのスリープ、ユーザーの切り替えでも閉じる
        observe(ws, NSWorkspace.screensDidSleepNotification) { $0.dismiss() }
        observe(ws, NSWorkspace.willSleepNotification) { $0.dismiss() }
        observe(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.dismiss() }
        // ディスプレイの構成が変わったら作り直す
        observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.rebuildWindows() }
        guard mode == .screensaver else { return }
        // 画面がロックされたら閉じる(ロックを解除したら、いつものデスクトップに戻る)
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")) { $0.dismiss() }
        // ほかのアプリが前面に来たら閉じる(画面を明るくした直後のものは除く)
        observe(.default, NSApplication.didResignActiveNotification) { controller in
            guard Date().timeIntervalSince(controller.shownAt) > Self.gracePeriod else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak controller] in
                MainActor.assumeIsolated {
                    guard let controller, controller.mode == .screensaver,
                          Date() > controller.wakeGraceUntil, !NSApp.isActive else { return }
                    controller.dismiss()
                }
            }
        }
    }
}

/// ディスプレイのスリープまでの時間(現在の電源の設定)
enum DisplaySleepSetting {
    /// 分。スリープしない設定や読み取れないときは nil
    nonisolated static func minutes() -> Double? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2, parts[0] == "displaysleep", let value = Double(parts[1]) {
                return value > 0 ? value : nil
            }
        }
        return nil
    }
}

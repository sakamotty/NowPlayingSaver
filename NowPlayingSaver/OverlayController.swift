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

    private static let gracePeriod: TimeInterval = 0.8
    private static let mouseTravelThreshold: CGFloat = 12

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

        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front

        let screens = newMode == .editing ? [primary] : NSScreen.screens
        for screen in screens {
            let isPrimary = screen == primary
            let window = makeWindow(for: screen, mode: newMode)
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

        // macOS 14 以降はアクティブ化が拒否されることがあり、その場合キー入力は他アプリへ行く。
        // 表示中だけ、HID のキー/クリック入力の発生時刻を低頻度で確認して確実に閉じる。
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
            let elapsed = Date().timeIntervalSince(shownAt)
            switch event.type {
            case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
                guard elapsed > Self.gracePeriod else { return true }
                mouseTravel += abs(event.deltaX) + abs(event.deltaY)
                if mouseTravel > Self.mouseTravelThreshold { dismiss() }
            case .flagsChanged where ignoringHeldModifiers:
                if !event.hasModifiers { markModifiersReleased() }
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
        let sinceShown = now.timeIntervalSince(shownAt) - Self.gracePeriod
        guard sinceShown > 0 else { return }
        if ignoringHeldModifiers {
            let held = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
            if held.isEmpty { markModifiersReleased() }
        }
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        let latest = types.map(IdleMonitor.secondsSince).min() ?? .infinity
        if latest < sinceShown { dismiss(); return }
        // 修飾キーの操作は、ショートカットのキーを離し終わったあとのものだけ数える
        guard !ignoringHeldModifiers else { return }
        let sinceAllowed = min(sinceShown, now.timeIntervalSince(modifiersReleasedAt))
        if IdleMonitor.secondsSince(.flagsChanged) < sinceAllowed { dismiss() }
    }

    private func markModifiersReleased() {
        ignoringHeldModifiers = false
        modifiersReleasedAt = Date()
    }

    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        for name in names {
            let token = ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss() }
            }
            observers.append((ws, token))
        }
        let nc = NotificationCenter.default
        let screenToken = nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
        observers.append((nc, screenToken))
        if mode == .screensaver {
            let resignToken = nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, Date().timeIntervalSince(self.shownAt) > Self.gracePeriod else { return }
                    self.dismiss()
                }
            }
            observers.append((nc, resignToken))
        }
    }
}

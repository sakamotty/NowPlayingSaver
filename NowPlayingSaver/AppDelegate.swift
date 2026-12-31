import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let settings = SettingsStore.shared
    private let nowPlaying = NowPlayingService.shared
    private lazy var overlay = OverlayController(settings: settings, nowPlaying: nowPlaying)
    private let idleMonitor = IdleMonitor()
    private var settingsWindow: NSWindow?
    private var autoShowItem: NSMenuItem?
    private var showNowItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()

        let actions = AppActions.shared
        actions.startEditing = { [weak self] in self?.startEditing() }
        actions.endEditing = { [weak self] in self?.overlay.dismiss() }
        actions.openSettings = { [weak self] in self?.openSettings() }
        actions.showNow = { [weak self] in self?.showScreensaver() }

        overlay.onDismiss = { [weak self] in self?.idleMonitor.resume() }
        idleMonitor.onIdle = { [weak self] in self?.showScreensaver() }
        idleMonitor.start(settings: settings)
        HotKeyManager.shared.onPressed = { [weak self] in self?.hotKeyPressed() }
        HotKeyManager.shared.start(settings: settings)
        nowPlaying.requestPermissionIfNeeded()

        // 初回起動時(フォルダ未設定)は設定を開く
        if settings.folderBookmark == nil, DemoMode.photosFolder == nil {
            openSettings()
        }
        // デモモードでの撮影用に、指定の秒数後に表示する
        if let delay = DemoMode.showAfter {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.showScreensaver() }
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            // アプリアイコンと同じ形のテンプレート画像(ライト/ダークで自動的に色が変わる)
            button.image = StatusIcon.image()
        }

        let menu = NSMenu()
        let showNow = item(String(localized: "今すぐ表示"), #selector(showNowAction), "")
        menu.addItem(showNow)
        showNowItem = showNow
        menu.addItem(item(String(localized: "レイアウトを編集"), #selector(editLayoutAction), ""))
        menu.addItem(.separator())
        let auto = item(String(localized: "操作がないときに自動で表示"), #selector(toggleAutoShowAction), "")
        menu.addItem(auto)
        autoShowItem = auto
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "設定…"), #selector(openSettingsAction), ","))
        menu.addItem(item(String(localized: "❤️ 開発を応援する"), #selector(sponsorAction), ""))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "終了"), #selector(quitAction), "q"))
        menu.delegate = self
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func showNowAction() { showScreensaver() }
    @objc private func editLayoutAction() { startEditing() }
    @objc private func openSettingsAction() { openSettings() }
    @objc private func sponsorAction() {
        if let url = URL(string: "https://github.com/sponsors/sakamotty") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc private func quitAction() { NSApp.terminate(nil) }
    @objc private func toggleAutoShowAction() { settings.autoShowEnabled.toggle() }

    func menuWillOpen(_ menu: NSMenu) {
        autoShowItem?.state = settings.autoShowEnabled ? .on : .off
        // グローバルショートカットを今すぐ表示の横に表示する(メニューのキー操作としては使わない)
        if let showNowItem {
            let hotKey = settings.hotKeyEnabled && HotKeyManager.shared.registrationError == nil
                ? "    " + settings.hotKey.displayString : ""
            let font = NSFont.menuFont(ofSize: 0)
            let title = NSMutableAttributedString(string: String(localized: "今すぐ表示"), attributes: [.font: font])
            if !hotKey.isEmpty {
                title.append(NSAttributedString(string: hotKey, attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            }
            showNowItem.attributedTitle = title
        }
    }

    private func showScreensaver(heldModifiers: Bool = false) {
        // メニューを操作できる = 全画面表示は見えていない。編集モードが裏に残っている場合などは閉じてから出し直す
        if overlay.mode != nil { overlay.dismiss() }
        idleMonitor.pause()
        overlay.show(.screensaver, ignoringHeldModifiers: heldModifiers)
    }

    /// ショートカットで表示。表示中にもう一度押したら閉じる
    private func hotKeyPressed() {
        if overlay.mode == .screensaver {
            overlay.dismiss()
        } else {
            showScreensaver(heldModifiers: true)
        }
    }

    private func startEditing() {
        if overlay.mode == .editing {
            overlay.bringToFront()
            return
        }
        if overlay.mode != nil { overlay.dismiss() }
        idleMonitor.pause()
        overlay.show(.editing)
    }

    private func openSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(settings: settings))
            let window = NSWindow(contentViewController: host)
            window.title = String(localized: "Now Playing Saver 設定")
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

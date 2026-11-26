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
        nowPlaying.requestPermissionIfNeeded()

        // 初回起動時(フォルダ未設定)は設定を開く
        if settings.folderBookmark == nil {
            openSettings()
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "photo.on.rectangle", accessibilityDescription: "Now Playing Saver")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        menu.addItem(item("今すぐ表示", #selector(showNowAction), ""))
        menu.addItem(item("レイアウトを編集", #selector(editLayoutAction), ""))
        menu.addItem(.separator())
        let auto = item("操作がないときに自動で表示", #selector(toggleAutoShowAction), "")
        menu.addItem(auto)
        autoShowItem = auto
        menu.addItem(.separator())
        menu.addItem(item("設定…", #selector(openSettingsAction), ","))
        menu.addItem(.separator())
        menu.addItem(item("終了", #selector(quitAction), "q"))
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
    @objc private func quitAction() { NSApp.terminate(nil) }
    @objc private func toggleAutoShowAction() { settings.autoShowEnabled.toggle() }

    func menuWillOpen(_ menu: NSMenu) {
        autoShowItem?.state = settings.autoShowEnabled ? .on : .off
    }

    private func showScreensaver() {
        // メニューを操作できる = 全画面表示は見えていない。編集モードが裏に残っている場合などは閉じてから出し直す
        if overlay.mode != nil { overlay.dismiss() }
        idleMonitor.pause()
        overlay.show(.screensaver)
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
            window.title = "Now Playing Saver 設定"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

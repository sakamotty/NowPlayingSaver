import AppKit
import Carbon
import Combine

/// グローバルショートカットのキーの組み合わせ。修飾キーは Carbon の形式(cmdKey など)で持つ。
struct HotKeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    /// 表示用のキーの名前(登録したときのキーボード配列で決まる)
    var keyLabel: String

    static let defaultCombo = HotKeyCombo(
        keyCode: UInt32(kVK_ANSI_S),
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "S"
    )

    static let modifierMask = UInt32(cmdKey | shiftKey | optionKey | controlKey)

    var displayString: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + keyLabel
    }

    init(keyCode: UInt32, modifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers & Self.modifierMask
        self.keyLabel = keyLabel
    }

    /// 設定画面でキーを押したときのイベントから作る
    init(event: NSEvent) {
        let flags = event.modifierFlags
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        let code = UInt32(event.keyCode)
        let label = Self.specialKeyNames[Int(code)]
            ?? event.charactersIgnoringModifiers?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(keyCode: code, modifiers: m, keyLabel: (label?.isEmpty ?? true) ? "#\(code)" : label!)
    }

    private static let specialKeyNames: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "Esc", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_ANSI_Keypad0: "Num0", kVK_ANSI_KeypadEnter: "⌤",
    ]
}

/// Carbon の RegisterEventHotKey でグローバルショートカットを登録する。
/// この方法はアクセシビリティや入力監視の許可が要らない。
@MainActor
final class HotKeyManager: ObservableObject {
    static let shared = HotKeyManager()

    /// 登録に失敗したときの理由(設定画面に表示する)
    @Published private(set) var registrationError: String?

    var onPressed: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var handlerInstalled = false
    private var suspended = false
    private weak var settings: SettingsStore?
    private var cancellables: Set<AnyCancellable> = []

    private static let signature: OSType = 0x4E505356 // 'NPSV'

    private init() {}

    func start(settings: SettingsStore) {
        self.settings = settings
        installHandlerIfNeeded()
        refresh()
        // @Published は値が変わる前に通知するので、次のループで登録し直す
        settings.$hotKeyEnabled.map { _ in () }
            .merge(with: settings.$hotKey.map { _ in () })
            .dropFirst(2)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
            .store(in: &cancellables)
    }

    /// 設定の内容に合わせて登録し直す
    func refresh() {
        unregister()
        registrationError = nil
        guard let settings, settings.hotKeyEnabled, !suspended else { return }
        let status = register(settings.hotKey)
        appLog.info("hot key \(settings.hotKey.displayString, privacy: .public) register status \(status)")
        if status != noErr {
            registrationError = Self.describe(status)
        }
    }

    /// 設定画面でキーを記録している間は、今のショートカットを外しておく(同じキーも記録できるように)
    func suspend() {
        suspended = true
        unregister()
    }

    func resume() {
        suspended = false
        refresh()
    }

    /// 新しい組み合わせを確認し、問題なければ設定に保存する。
    /// - Returns: 使えないときの理由。使えたら nil
    func apply(_ combo: HotKeyCombo) -> String? {
        if let reason = Self.validate(combo) { return reason }
        guard let settings else { return nil }
        // ほかのアプリが同じ組み合わせを登録していないかは、実際に登録してみて確かめる
        unregister()
        let status = register(combo)
        unregister()
        defer { refresh() } // 失敗したときは元の組み合わせを登録し直す
        if status != noErr { return Self.describe(status) }
        settings.hotKey = combo
        return nil
    }

    // MARK: - Validation

    /// 修飾キーの数とシステムのショートカットとの重なりを確認する
    static func validate(_ combo: HotKeyCombo) -> String? {
        let m = combo.modifiers
        let cmd = UInt32(cmdKey), shift = UInt32(shiftKey), opt = UInt32(optionKey), ctrl = UInt32(controlKey)
        if m & (cmd | opt | ctrl) == 0 {
            return String(localized: "⌘・⌥・⌃のどれかを含めてください(文字の入力とぶつかるため)")
        }
        if m & ~(cmd | shift) == 0 {
            return String(localized: "⌘だけ(または⌘⇧だけ)の組み合わせは、ほとんどのアプリで使われています。⌥か⌃も加えてください")
        }
        if reserved.contains(where: { $0.keyCode == combo.keyCode && $0.modifiers == m }) {
            return String(localized: "macOSで使われているショートカットです")
        }
        if combo.keyCode == UInt32(kVK_Tab), m & cmd != 0 {
            return String(localized: "macOSのアプリ切り替え(⌘Tab)で使われています")
        }
        if systemShortcuts().contains(where: { $0.keyCode == combo.keyCode && $0.modifiers == m }) {
            return String(localized: "macOSのキーボードショートカット(システム設定 > キーボード)で使われています")
        }
        return nil
    }

    /// システム設定の一覧に出てこないが、macOSが使っている組み合わせ
    private static let reserved: [(keyCode: UInt32, modifiers: UInt32)] = [
        (UInt32(kVK_ANSI_Q), UInt32(controlKey | cmdKey)),            // 画面をロック
        (UInt32(kVK_ANSI_Q), UInt32(shiftKey | cmdKey)),              // ログアウト
        (UInt32(kVK_ANSI_Q), UInt32(optionKey | shiftKey | cmdKey)),  // すぐにログアウト
        (UInt32(kVK_Escape), UInt32(optionKey | cmdKey)),             // 強制終了
        (UInt32(kVK_ANSI_F), UInt32(controlKey | cmdKey)),            // フルスクリーン
        (UInt32(kVK_Space), UInt32(controlKey | cmdKey)),             // 絵文字と記号
    ]

    /// 「システム設定 > キーボード > キーボードショートカット」で有効になっているもの
    private static func systemShortcuts() -> [(keyCode: UInt32, modifiers: UInt32)] {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr,
              let items = unmanaged?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard (item[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                  let code = (item[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value,
                  let mods = (item[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value else { return nil }
            return (code, mods & HotKeyCombo.modifierMask)
        }
    }

    private static func describe(_ status: OSStatus) -> String {
        if status == OSStatus(eventHotKeyExistsErr) {
            return String(localized: "ほかのアプリがこのショートカットを使っています")
        }
        return String(localized: "ショートカットを登録できませんでした (\(status))")
    }

    // MARK: - Carbon

    private func register(_ combo: HotKeyCombo) -> OSStatus {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        if status == noErr { hotKeyRef = ref }
        return status
    }

    private func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == HotKeyManager.signature else { return OSStatus(eventNotHandledErr) }
            // アプリのイベントターゲットのハンドラはメインスレッドで呼ばれる
            appLog.info("hot key pressed")
            MainActor.assumeIsolated { HotKeyManager.shared.onPressed?() }
            return noErr
        }, 1, &spec, nil, nil)
        handlerInstalled = status == noErr
    }
}

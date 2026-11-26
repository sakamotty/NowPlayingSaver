import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: SettingsStore

    var body: some View {
        TabView {
            GeneralTab(settings: settings)
                .tabItem { Label("一般", systemImage: "gearshape") }
            PhotosTab(settings: settings)
                .tabItem { Label("写真", systemImage: "photo") }
            BlocksTab(settings: settings)
                .tabItem { Label("曲情報ブロック", systemImage: "music.note") }
        }
        .frame(width: 580, height: 620)
    }
}

// MARK: - General

private struct GeneralTab: View {
    @ObservedObject var settings: SettingsStore
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var automationStatus: String = ""
    @ObservedObject private var hotKeys = HotKeyManager.shared

    var body: some View {
        Form {
            Section("表示") {
                Toggle("操作がないときに自動で表示する", isOn: $settings.autoShowEnabled)
                Stepper(value: $settings.idleMinutes, in: 1...120, step: 1) {
                    Text("操作がない状態が \(Int(settings.idleMinutes)) 分続いたら表示")
                }
                .disabled(!settings.autoShowEnabled)
                Toggle("動画再生中など、スリープ防止中のアプリがあるときは表示しない", isOn: $settings.respectAssertions)
                    .disabled(!settings.autoShowEnabled)
                if !settings.autoShowEnabled {
                    Text("自動表示はオフです。メニューの「今すぐ表示」で表示できます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("今すぐ表示") { AppActions.shared.showNow?() }
            }
            Section("キーボードショートカット") {
                Toggle("ショートカットで表示する", isOn: $settings.hotKeyEnabled)
                LabeledContent("ショートカット") {
                    HotKeyRecorder(settings: settings, hotKeys: hotKeys)
                }
                .disabled(!settings.hotKeyEnabled)
                if settings.hotKeyEnabled, let error = hotKeys.registrationError {
                    Text("\(settings.hotKey.displayString) を使えません:\(error)。別の組み合わせを登録してください。")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Text("どのアプリを使っているときでも、このキーで表示します。表示中にもう一度押すと閉じます。macOSのショートカットと重なる組み合わせは登録できません。ほかの常駐アプリや、各アプリのメニューのショートカットと重なったときは確認できず、どちらかでそのキーが効かなくなります。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("起動") {
                Toggle("ログイン時に起動", isOn: $loginEnabled)
                    .onChange(of: loginEnabled) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            loginEnabled = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
            Section("ミュージックへのアクセス(オートメーション)") {
                Text("年とジャケット画像の取得に、ミュージックアプリの操作許可が必要です。ミュージックを起動した状態で押してください。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("許可を確認・リクエスト") { requestAutomation() }
                    Text(automationStatus).font(.caption)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { automationStatus = describe(MusicScript.permissionStatus(ask: false)) }
    }

    private func requestAutomation() {
        automationStatus = "確認中…"
        Task {
            let status = await Task.detached { MusicScript.permissionStatus(ask: true) }.value
            automationStatus = describe(status)
        }
    }

    private func describe(_ status: OSStatus) -> String {
        switch Int(status) {
        case Int(noErr): "許可されています"
        case -1743: "拒否されています(システム設定 > プライバシーとセキュリティ > オートメーション)"
        case -1744: "未確認です"
        case -600: "ミュージックが起動していません"
        default: "状態不明 (\(status))"
        }
    }
}

// MARK: - Photos

private struct PhotosTab: View {
    @ObservedObject var settings: SettingsStore

    private let intervals: [Double] = [10, 15, 30, 60, 120, 300, 600]
    private let multipliers: [Double] = [2, 3, 5, 10]

    var body: some View {
        Form {
            Section("フォルダ") {
                HStack {
                    Image(systemName: "folder")
                    Text(settings.folderPath.isEmpty ? "未選択" : settings.folderPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(settings.folderPath.isEmpty ? .secondary : .primary)
                    Spacer()
                    Button("選択…") { settings.chooseFolder() }
                }
                Text("jpg / heic / png をサブフォルダも含めてシャッフル表示します。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("切り替え") {
                Picker("切り替え間隔", selection: $settings.slideInterval) {
                    ForEach(intervals, id: \.self) { Text(label(for: $0)).tag($0) }
                }
                Toggle("バッテリー駆動中は間隔を長くする", isOn: $settings.slowOnBattery)
                Picker("バッテリー駆動中の倍率", selection: $settings.batteryMultiplier) {
                    ForEach(multipliers, id: \.self) { Text("×\(Int($0))").tag($0) }
                }
                .disabled(!settings.slowOnBattery)
            }
            Section("表示") {
                Toggle("画面いっぱいに表示(はみ出す部分は切り取り)", isOn: $settings.fillScreen)
                Toggle("すべてのディスプレイにスライドショーを表示", isOn: $settings.allScreens)
                Text("オフのときはメインディスプレイ以外を黒で覆います(省電力)。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("ゆっくりズーム(Ken Burns)", isOn: $settings.kenBurns)
                Text("常にアニメーションするため電力を多く使います。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func label(for seconds: Double) -> String {
        seconds < 60 ? "\(Int(seconds)) 秒" : "\(Int(seconds / 60)) 分"
    }
}

// MARK: - Blocks

private struct BlocksTab: View {
    @ObservedObject var settings: SettingsStore

    var body: some View {
        let block = $settings.infoBlock
        Form {
            Section("曲情報ブロック") {
                Toggle("表示する", isOn: block.isVisible)
                Text("ジャケット・曲名・アーティスト・アルバム [年] を1つのブロックにまとめて表示します。ジャケットが無い曲は、その分を詰めて文字だけを表示します。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("表示する項目") {
                Toggle("ジャケット", isOn: block.showArtwork)
                Toggle("曲名", isOn: block.showTitle)
                Toggle("アーティスト", isOn: block.showArtist)
                Toggle("アルバム [年]", isOn: block.showAlbum)
            }
            .disabled(!settings.infoBlock.isVisible)
            Section("見た目") {
                LabeledContent("ジャケットの大きさ") {
                    HStack {
                        Slider(value: block.artworkScale, in: 0.3...1.0)
                        Text("\(Int((settings.infoBlock.artworkScale * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                .disabled(!settings.infoBlock.showArtwork)
                Text("ブロックの高さに対する比率です。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent("文字の大きさ") {
                    HStack {
                        Slider(value: block.fontSize, in: 10...200)
                        Text("\(Int(settings.infoBlock.fontSize))").monospacedDigit().frame(width: 36, alignment: .trailing)
                    }
                }
                Text("曲名の大きさです。アーティストとアルバムはこれに比例して小さくなります。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ColorPicker("文字の色", selection: Binding(
                    get: { settings.infoBlock.color.color },
                    set: { settings.infoBlock.color = RGBAColor($0) }
                ), supportsOpacity: true)
                Toggle("曲名を太字にする", isOn: block.boldTitle)
                LabeledContent("背景の濃さ") {
                    Slider(value: block.backgroundOpacity, in: 0...1)
                }
                Picker("横の揃え", selection: block.alignment) {
                    ForEach(TextAlign.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("縦の揃え", selection: block.verticalAlignment) {
                    ForEach(VerticalAlign.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("文字をジャケットの上端・中央・下端のどこにそろえるかです。ジャケットが無いときは、ブロックの中での位置になります。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.infoBlock.isVisible)
            Section("レイアウト") {
                LabeledContent("位置・大きさ") {
                    let f = settings.infoBlock.frame
                    Text("左 \(pct(f.x))  上 \(pct(f.y))  幅 \(pct(f.w))  高さ \(pct(f.h))")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Toggle("一時停止中はブロックを隠す", isOn: $settings.hideWhenPaused)
                Text("文字の大きさは画面の高さに対する比率、位置と大きさは画面サイズに対する比率で保存されます。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("レイアウトを編集…") { AppActions.shared.startEditing?() }
                    Button("配置を初期値に戻す") { settings.resetInfoBlockLayout() }
                    Spacer()
                    Button("すべて初期値に戻す") { settings.resetInfoBlock() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}

// MARK: - Hot key recorder

/// ボタンを押してからキーを押すと、その組み合わせを登録する
private struct HotKeyRecorder: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var hotKeys: HotKeyManager
    @State private var recording = false
    @State private var monitor: Any?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Button {
                    recording ? stop() : start()
                } label: {
                    Text(recording ? "キーを押してください…" : settings.hotKey.displayString)
                        .monospacedDigit()
                        .frame(minWidth: 120)
                }
                .help("クリックしてから新しい組み合わせを押します(Escでキャンセル)")
                Button("初期値に戻す") {
                    stop()
                    message = hotKeys.apply(.defaultCombo)
                }
                .disabled(settings.hotKey == .defaultCombo)
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.trailing)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        message = nil
        recording = true
        hotKeys.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { record(event) }
            return nil
        }
    }

    private func record(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags.isEmpty, event.keyCode == 53 { // Esc だけならキャンセル
            stop()
            return
        }
        let combo = HotKeyCombo(event: event)
        stop()
        message = hotKeys.apply(combo).map { "\(combo.displayString) は登録できません:\($0)" }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            hotKeys.resume()
        }
    }
}

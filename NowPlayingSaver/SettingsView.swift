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
    @State private var automationStatus: [PlayerSource: String] = [:]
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
            Section("音楽アプリへのアクセス(オートメーション)") {
                Text("ミュージックとSpotifyの曲情報を表示します。ジャケット画像(ミュージックは年も)の取得に、各アプリの操作許可が必要です。使うアプリを起動した状態で押してください。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(PlayerSource.allCases) { source in
                    HStack {
                        Text(source.displayName).frame(width: 80, alignment: .leading)
                        Button("許可を確認・リクエスト") { requestAutomation(source) }
                        Text(automationStatus[source] ?? "").font(.caption)
                    }
                }
                Text("Spotifyには年の情報がないため、アルバム名だけを表示します。ジャケット画像はSpotifyのサーバーから取得します。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            for source in PlayerSource.allCases {
                automationStatus[source] = describe(PlayerScript.permissionStatus(for: source, ask: false), source: source)
            }
        }
    }

    private func requestAutomation(_ source: PlayerSource) {
        automationStatus[source] = String(localized: "確認中…")
        Task {
            let status = await Task.detached { PlayerScript.permissionStatus(for: source, ask: true) }.value
            automationStatus[source] = describe(status, source: source)
        }
    }

    private func describe(_ status: OSStatus, source: PlayerSource) -> String {
        switch Int(status) {
        case Int(noErr): String(localized: "許可されています")
        case -1743: String(localized: "拒否されています(システム設定 > プライバシーとセキュリティ > オートメーション)")
        case -1744: String(localized: "未確認です")
        case -600: String(localized: "\(source.displayName)が起動していません")
        default: String(localized: "状態不明 (\(status))")
        }
    }
}

// MARK: - Photos

private struct PhotosTab: View {
    @ObservedObject var settings: SettingsStore

    private let intervals: [Double] = [5, 10, 15, 30, 60, 120, 300, 600]
    private let multipliers: [Double] = [2, 3, 5, 10]

    var body: some View {
        Form {
            Section("フォルダ") {
                HStack {
                    Image(systemName: "folder")
                    Text(settings.folderPath.isEmpty ? String(localized: "未選択") : settings.folderPath)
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
            Section("時計") {
                Toggle("時計を表示", isOn: $settings.showClock)
                Picker("横の揃え", selection: $settings.clockAlignment) {
                    ForEach(TextAlign.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!settings.showClock)
                HStack {
                    Button("レイアウトを編集…") { AppActions.shared.startEditing?() }
                    Button("配置を初期値に戻す") { settings.resetClockLayout() }
                }
                .disabled(!settings.showClock)
            }
        }
        .formStyle(.grouped)
    }

    private func label(for seconds: Double) -> String {
        seconds < 60 ? String(localized: "\(Int(seconds)) 秒") : String(localized: "\(Int(seconds / 60)) 分")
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
                LabeledContent("フォント") {
                    FontPickerButton(selection: block.fontFamily)
                }
                FontSampleView(config: settings.infoBlock)
                if let family = FontCatalog.family(named: settings.infoBlock.fontFamily), !family.supportsJapanese {
                    Label("このフォントには日本語の文字がありません。日本語の曲名などは、その部分だけシステムのフォントで表示されます。",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Text("曲名・アーティスト・アルバムのすべてに使います。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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
                    Text(recording ? String(localized: "キーを押してください…") : settings.hotKey.displayString)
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
        message = hotKeys.apply(combo).map { String(localized: "\(combo.displayString) は登録できません:\($0)") }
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

// MARK: - Font picker

/// 今のフォント名を表示し、押すとフォントの一覧を開くボタン
private struct FontPickerButton: View {
    @Binding var selection: String?
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            HStack(spacing: 4) {
                Text(selection ?? String(localized: "システム(初期値)"))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .popover(isPresented: $showing, arrowEdge: .trailing) {
            FontPickerList(selection: $selection, isPresented: $showing)
        }
    }
}

/// フォント名をそのフォント自体で並べた一覧。日本語の無いフォントには印を付ける
private struct FontPickerList: View {
    @Binding var selection: String?
    @Binding var isPresented: Bool
    @State private var query = ""
    @AppStorage("fontPickerJapaneseOnly") private var japaneseOnly = false

    private var filtered: [FontCatalog.Family] {
        FontCatalog.families.filter { family in
            (!japaneseOnly || family.supportsJapanese)
                && (query.isEmpty || family.name.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            TextField("フォントを検索", text: $query)
                .textFieldStyle(.roundedBorder)
            Toggle("日本語に対応したフォントだけ表示", isOn: $japaneseOnly)
                .toggleStyle(.checkbox)
                .frame(maxWidth: .infinity, alignment: .leading)
            ScrollViewReader { proxy in
                List {
                    if query.isEmpty {
                        row(name: nil, label: Text("システム(初期値)"), japanese: true)
                    }
                    ForEach(filtered) { family in
                        row(name: family.name, label: label(for: family), japanese: family.supportsJapanese)
                    }
                }
                .listStyle(.plain)
                .onAppear {
                    if let selection { proxy.scrollTo(selection, anchor: .center) }
                }
            }
        }
        .padding(12)
        .frame(width: 340, height: 440)
    }

    private func label(for family: FontCatalog.Family) -> Text {
        guard family.canShowOwnName, let ns = FontCatalog.nsFont(family: family.name, size: 15, bold: false) else {
            return Text(family.name)
        }
        return Text(family.name).font(Font(ns as CTFont))
    }

    private func row(name: String?, label: Text, japanese: Bool) -> some View {
        Button {
            selection = name
            isPresented = false
        } label: {
            HStack {
                Image(systemName: "checkmark")
                    .opacity(selection == name ? 1 : 0)
                    .frame(width: 14)
                label
                    .lineLimit(1)
                Spacer()
                if !japanese {
                    Text("日本語なし")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(name ?? "")
    }
}

/// 選んでいるフォント・色・太字で、曲情報の見本を表示する
private struct FontSampleView: View {
    let config: InfoBlockConfig

    var body: some View {
        let title: CGFloat = 24
        let lines: [(String, CGFloat, Bool)] = [
            (String(localized: "曲名のサンプル Song Title"), title, config.boldTitle),
            (String(localized: "アーティスト名 Artist"), title * InfoBlockConfig.artistScale, false),
            (String(localized: "アルバム名 Album [2024]"), title * InfoBlockConfig.albumScale, false),
        ]
        let synthetic = FontCatalog.needsSyntheticBold(family: config.fontFamily, bold: true)
        VStack(alignment: config.alignment.horizontal, spacing: title * 0.18) {
            ForEach(lines.indices, id: \.self) { i in
                let (text, size, bold) = lines[i]
                Text(text)
                    .font(FontCatalog.font(family: config.fontFamily, size: size, bold: bold))
                    .modifier(SyntheticBold(active: bold && synthetic, color: config.color.color, size: size))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(config.color.color)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: config.alignment.horizontal, vertical: .center))
        .background {
            // 写真の上に背景の濃さを重ねたときの見え方
            ZStack {
                LinearGradient(colors: [Color(white: 0.35), Color(white: 0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Color.black.opacity(config.backgroundOpacity)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel("フォントの見本")
    }
}

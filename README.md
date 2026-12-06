# Now Playing Saver

写真のスライドショーの上に、ミュージックアプリや Spotify で再生中の曲の情報を重ねて表示する、スクリーンセーバー風のメニューバー常駐アプリです(macOS 14 以降)。

操作がない状態が一定時間続くと全画面で表示し、マウスやキーを操作すると閉じます。ノートパソコンで使うことを考えて、待機中も表示中もできるだけ電力を使わないように作っています。

## 主な機能

- **メニューバー常駐**:Dock にアイコンを出しません。メニューから「今すぐ表示」「レイアウトを編集」「操作がないときに自動で表示」(オン/オフ)「設定」「終了」を選べます
- **自動表示**:操作がない状態が設定した時間(初期値 5 分)続いたら全画面で表示します。オフにして手動でだけ表示することもできます
- **キーボードショートカット**:どのアプリを使っているときでも、⌃⌥⌘S(初期値)で表示します。表示中にもう一度押すと閉じます。組み合わせは設定で変えられます
- **写真のスライドショー**:選んだフォルダ(サブフォルダを含む)の jpg / heic / png をシャッフルし、クロスフェードで切り替えます(初期値 30 秒ごと)
- **曲情報ブロック**:ジャケット、曲名、アーティスト、「アルバム名 [年]」を 1 つのブロックにまとめて表示します
  - 年が登録されていない曲では `[]` ごと表示しません
  - ジャケットが無い曲では、その分を詰めて文字だけを表示します
  - ミュージックと Spotify の両方に対応しています。両方に曲があるときは、再生中のほう(両方再生中なら最後に曲が変わったほう)を表示します
  - Spotify には年の情報がないため、アルバム名だけを表示します。ジャケットは Spotify のサーバー(https)から取得します
  - 再生停止中(初期設定では一時停止中も)はブロックを隠します
- **レイアウト編集**:ブロックをドラッグで移動し、右下の角をドラッグして大きさを変えられます。位置と大きさは画面サイズに対する比率で保存するので、解像度の違うディスプレイでも崩れません

## 動作環境

- macOS 14 Sonoma 以降(Apple シリコン / Intel)
- ミュージックアプリまたは Spotify(曲情報の表示に使います)

## ダウンロードとインストール

1. [Releases](https://github.com/sakamotty/NowPlayingSaver/releases/latest) から `NowPlayingSaver.dmg` をダウンロードします
2. dmg を開き、`NowPlayingSaver.app` を隣の「Applications」フォルダにドラッグします
3. アプリケーションフォルダから Now Playing Saver を開きます

アプリは Apple の公証を受けていないので、初回は「開けません」という警告が出て起動を止められます。次の手順で開いてください。

1. 警告は「完了」で閉じます
2. 「システム設定 > プライバシーとセキュリティ」を開き、下の方にある「"NowPlayingSaver"は開かれませんでした」の横の「このまま開く」を押します
3. もう一度確認が出たら「開く」を押します

2 回目からは普通に起動できます。起動するとメニューバーにアイコンが出ます(Dock には出ません)。

ログイン時に自動で起動したい場合は、設定の「一般」タブで「ログイン時に起動」をオンにしてください。アプリの置き場所を変えたときは、一度オフにしてからオンにし直してください。

## ソースからビルドする

Xcode が必要です。コマンドラインでビルドする場合:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project NowPlayingSaver.xcodeproj -target NowPlayingSaver -configuration Release build
```

`xcode-select` が Xcode を指していれば、`DEVELOPER_DIR=…` は不要です。できあがったアプリは `build/Release/NowPlayingSaver.app` に出力されます。

Xcode で `NowPlayingSaver.xcodeproj` を開いてビルド・実行することもできます。

ビルドしたアプリは `/Applications` にコピーして使います。

```bash
ditto build/Release/NowPlayingSaver.app /Applications/NowPlayingSaver.app
```

## 初回起動時に必要な設定

1. **写真フォルダの選択**:初回起動時に設定画面が開くので、「写真」タブの「選択…」でフォルダを選びます
2. **ミュージック / Spotify の操作許可(オートメーション)**:ジャケット画像(ミュージックは年も)の取得に必要です
   - アプリごとに許可が要ります。そのアプリが起動していて全画面表示をしていないときに、許可を求めるダイアログが一度だけ出ます。「許可」を押してください
   - 設定の「一般」タブの「許可を確認・リクエスト」(アプリごと)からも確認できます
   - 許可しなくても、曲名・アーティスト・アルバムは表示されます
   - あとから変えるには「システム設定 > プライバシーとセキュリティ > オートメーション」を開きます

アクセシビリティや入力監視の許可は不要です。

> アプリはローカル用の簡易署名(ad-hoc)なので、ビルドし直すと署名が変わり、オートメーションの許可をもう一度求められることがあります。

## 設定項目

| タブ | 項目 |
|---|---|
| 一般 | 自動で表示するか、表示までの待機時間、スリープ防止中のアプリ(動画再生など)があるときは表示しない、今すぐ表示、キーボードショートカット(オン/オフ、組み合わせ)、ログイン時に起動、音楽アプリ(ミュージック / Spotify)へのアクセス |
| 写真 | フォルダ、切り替え間隔、バッテリー駆動中は間隔を長くする(倍率)、画面いっぱいに表示、すべてのディスプレイに表示、ゆっくりズーム(Ken Burns) |
| 曲情報ブロック | 表示する項目(ジャケット/曲名/アーティスト/アルバム [年])、ジャケットの大きさ、文字の大きさ、フォント(見本付き)、文字の色、曲名を太字、背景の濃さ、横の揃え、縦の揃え(上/中央/下、初期値は下)、一時停止中はブロックを隠す、レイアウト編集、初期値に戻す |

### フォント

設定の「曲情報ブロック」タブで選んだフォントを、曲名・アーティスト・アルバムの 3 行すべてに使います。一覧ではフォント名をそのフォントで表示し、日本語の文字が無いフォントには「日本語なし」と表示します(日本語に対応したフォントだけに絞り込むこともできます)。

- 日本語の無いフォントを選ぶと、日本語の部分だけシステムのフォントで表示されます
- 太字の無いフォントで「曲名を太字にする」をオンにすると、文字を少し太らせて表示します

### キーボードショートカットの登録

設定の「一般」タブでショートカットのボタンを押してから、新しい組み合わせを押します(Esc でキャンセル)。次の組み合わせは登録できません。

- ⌘・⌥・⌃をどれも含まないもの(文字の入力とぶつかるため)
- ⌘だけ、または⌘⇧だけのもの(ほとんどのアプリのメニューで使われているため)
- macOS のショートカット(「システム設定 > キーボード > キーボードショートカット」で有効なものと、画面のロック・強制終了・⌘Tab など)

ほかの常駐アプリのショートカットや、各アプリのメニューのショートカットとの重なりは確認できません。重なったときは、どちらかでそのキーが効かなくなります。ショートカットはアクセシビリティや入力監視の許可なしで使える方法(Carbon の `RegisterEventHotKey`)で登録しています。

## バッテリーへの配慮

- 待機中は、「設定時間から操作のない時間を引いた残り」で 1 回だけ発火するタイマー(誤差を大きめに許容)だけを動かします。決まった間隔で確認し続けることはしません。自動表示をオフにするとこのタイマーも止まります
- ディスプレイやシステムのスリープ中、ユーザー切り替え中はタイマーを止めます
- 表示していないときは、スライドショーのタイマーも描画も完全に止め、画像もメモリから解放します
- 電源アサーションは取らないので、表示中もディスプレイは通常どおり暗くなり、スリープします
- 画面がうっすら暗くなったあと(ディスプレイのスリープの 1 分前から)の最初の操作では閉じず、画面が明るくなってスライドショーが続きます。閉じるときは、もう一度操作します
- ディスプレイが真っ暗になった(スリープした)とき、画面がロックされたときは閉じます
- 写真は ImageIO で画面サイズに縮小してから読み込みます
- 常に動くアニメーション(Ken Burns)は初期設定でオフです
- バッテリー駆動中は写真の切り替え間隔を長くできます(初期設定でオン、3 倍)
- 初期設定ではメインディスプレイだけにスライドショーを表示し、ほかのディスプレイは黒で覆います
- 曲の変化はミュージックの分散通知 `com.apple.Music.playerInfo` で受け取ります(ポーリングなし)。年とジャケットは、表示中に曲が変わったときだけ AppleScript で取得します。Spotify も同様に分散通知 `com.spotify.client.PlaybackStateChanged` で受け取り、ジャケットは AppleScript で得た URL から表示中に一度だけダウンロードします。起動していないアプリには AppleScript を送りません

## リリースの作り方

配布用の dmg はリポジトリには入れず、GitHub の Releases に添付します(バイナリを Git の履歴に積み重ねないため)。

1. 版を上げます。`NowPlayingSaver.xcodeproj` の `MARKETING_VERSION`(表示される版、例: 1.1)と `CURRENT_PROJECT_VERSION`(ビルド番号)を書き換えてコミットします
2. Release でビルドします(「ソースからビルドする」を参照)
3. 次のコマンドで dmg を作ります。開いたときにアプリとアプリケーションフォルダへのショートカットが並び、ドラッグ&ドロップでインストールできる形になります

```bash
STAGE=$(mktemp -d)
ditto build/Release/NowPlayingSaver.app "$STAGE/src/NowPlayingSaver.app"
ln -s /Applications "$STAGE/src/Applications"
hdiutil create -srcfolder "$STAGE/src" -volname "Now Playing Saver" -fs HFS+ -format UDRW -ov "$STAGE/rw.dmg"
hdiutil attach -readwrite -noverify -noautoopen "$STAGE/rw.dmg"
osascript <<'EOF'
tell application "Finder"
    tell disk "Now Playing Saver"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 740, 480}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 128
        set position of item "NowPlayingSaver.app" of container window to {140, 160}
        set position of item "Applications" of container window to {400, 160}
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF
hdiutil detach "/Volumes/Now Playing Saver"
mkdir -p dist
hdiutil convert "$STAGE/rw.dmg" -format UDZO -imagekey zlib-level=9 -ov -o dist/NowPlayingSaver.dmg
```

`osascript` の行で Finder の操作許可を求められたら許可してください。`dist/` は `.gitignore` で除外しています。

4. タグを付けてリリースを作り、dmg を添付します(版の数字は 1 で決めたものに合わせます)

   ```bash
   gh release create v1.0 dist/NowPlayingSaver.dmg --title "Now Playing Saver 1.0" --notes "変更点を書く"
   ```

README の「ダウンロードとインストール」のリンクは常に最新のリリースを指すので、リリースのたびに書き換える必要はありません。

警告なしで開けるようにするには、Apple Developer Program(年額)に登録し、Developer ID で署名して公証を受ける必要があります。

## ファイル構成

```
NowPlayingSaver/
├── App.swift                エントリーポイント
├── HotKey.swift             キーボードショートカットの登録と重なりの確認
├── AppDelegate.swift        メニューバーとメニュー、設定ウィンドウ
├── IdleMonitor.swift        操作がない時間の判定
├── OverlayController.swift  全画面ウィンドウの表示と、操作で閉じる処理
├── OverlayView.swift        スライドショー、曲情報ブロック、レイアウト編集
├── Photos.swift             画像の縮小読み込み、シャッフル、電源の状態
├── NowPlaying.swift         分散通知の受け取りと AppleScript
├── Settings.swift           設定の保存
├── FontCatalog.swift        フォントの一覧(日本語の有無)と作成
├── SettingsView.swift       設定画面
├── StatusIcon.swift         メニューバーのアイコン(アプリアイコンと同じ形のテンプレート画像)
└── Assets.xcassets          アプリアイコン
Support/
├── Info.plist               LSUIElement、NSAppleEventsUsageDescription など
└── NowPlayingSaver.entitlements
```

アイコンを差し替えるときは、`.icns` を `iconutil -c iconset <ファイル>.icns` で書き出し、できた画像(ファイル名は同じ)で `NowPlayingSaver/Assets.xcassets/AppIcon.appiconset` の画像を置き換えます。

App Sandbox は無効にしています(ミュージック / Spotify への AppleScript と分散通知を使うため)。

## トラブルシューティング

- **年やジャケットが出ない**:使っているアプリの操作許可を確認してください(設定 > 一般 > 音楽アプリへのアクセス)。ログは次のコマンドで確認できます

  ```bash
  log stream --info --style compact --predicate 'subsystem == "local.nowplayingsaver.app"'
  ```

- **メニューバーにアイコンが見当たらない**:アイコンが多いと、ノッチの裏に隠れることがあります。⌘ キーを押しながらほかのアイコンをドラッグして並び順を変えてください
- **自動で表示されない**:動画を再生しているなど、ほかのアプリがディスプレイのスリープを止めているあいだは表示しません(設定 > 一般 で変更できます)。画面がロックされているときも表示しません

## ライセンス

[MIT License](LICENSE) です。

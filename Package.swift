// swift-tools-version: 5.9
import PackageDescription

// アプリを起動せず、Xcode と同じ実装コードを回帰テストするためのターゲット。
let package = Package(
    name: "NowPlayingSaverRegression",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "NowPlayingSaverCore",
            path: "NowPlayingSaver",
            exclude: ["App.swift", "AppDelegate.swift", "SettingsView.swift", "StatusIcon.swift",
                      "Assets.xcassets", "Localizable.xcstrings", "InfoPlist.xcstrings"]
        ),
        .testTarget(name: "NowPlayingSaverTests", dependencies: ["NowPlayingSaverCore"], path: "Tests")
    ]
)

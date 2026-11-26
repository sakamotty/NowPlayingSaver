import AppKit

@main
enum NowPlayingSaverMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

/// SwiftUI ビューなどから AppDelegate の操作を呼ぶための窓口。
@MainActor
final class AppActions {
    static let shared = AppActions()
    var startEditing: (() -> Void)?
    var endEditing: (() -> Void)?
    var openSettings: (() -> Void)?
    var showNow: (() -> Void)?
}

/// SwiftUI ビューなどから AppDelegate の操作を呼ぶための窓口。
@MainActor
final class AppActions {
    static let shared = AppActions()
    var startEditing: (() -> Void)?
    var endEditing: (() -> Void)?
    var openSettings: (() -> Void)?
    var showNow: (() -> Void)?
}

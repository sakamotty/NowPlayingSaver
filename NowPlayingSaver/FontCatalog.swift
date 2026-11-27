import AppKit
import SwiftUI

/// 曲情報ブロックで使えるフォントの一覧と、フォントの作成
@MainActor
enum FontCatalog {
    struct Family: Identifiable, Hashable {
        let name: String
        /// 日本語(ひらがな・漢字)を表示できるか
        let supportsJapanese: Bool
        /// 名前をそのフォント自体で表示できるか(記号フォントなどは表示できない)
        let canShowOwnName: Bool
        var id: String { name }
    }

    /// インストールされているフォントファミリー(システム用の隠しフォントを除く)。初めて使うときに一度だけ調べる
    static let families: [Family] = {
        let manager = NSFontManager.shared
        return manager.availableFontFamilies
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .compactMap { name in
                guard let font = manager.font(withFamily: name, traits: [], weight: 5, size: 12) else { return nil }
                let covered = font.coveredCharacterSet
                let japanese = "あ漢".unicodeScalars.allSatisfy { covered.contains($0) }
                let ownName = name.unicodeScalars.allSatisfy { $0 == " " || covered.contains($0) }
                    && "Aa".unicodeScalars.allSatisfy { covered.contains($0) }
                return Family(name: name, supportsJapanese: japanese, canShowOwnName: ownName)
            }
    }()

    static func family(named name: String?) -> Family? {
        guard let name else { return nil }
        return families.first { $0.name == name }
    }

    /// 指定したファミリーの NSFont。見つからない(アンインストールされたなど)ときは nil
    static func nsFont(family: String, size: CGFloat, bold: Bool) -> NSFont? {
        let manager = NSFontManager.shared
        if bold, let font = manager.font(withFamily: family, traits: .boldFontMask, weight: 9, size: size) {
            return font
        }
        return manager.font(withFamily: family, traits: [], weight: 5, size: size)
    }

    /// 曲情報の文字に使うフォント。family が nil か見つからないときはシステムフォント
    static func font(family: String?, size: CGFloat, bold: Bool) -> Font {
        guard let family, let ns = nsFont(family: family, size: size, bold: bold) else {
            return .system(size: size, weight: bold ? .bold : .regular)
        }
        return Font(ns as CTFont)
    }

    /// 太字にしたいのに、そのフォントに太字が無いとき true(このときは文字を少し太らせて見せる)
    static func needsSyntheticBold(family: String?, bold: Bool) -> Bool {
        guard bold, let family, let ns = nsFont(family: family, size: 12, bold: true) else { return false }
        return !NSFontManager.shared.traits(of: ns).contains(.boldFontMask)
    }
}

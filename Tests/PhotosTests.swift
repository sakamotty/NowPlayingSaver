import AppKit
import ImageIO
import XCTest
@testable import NowPlayingSaverCore

@MainActor
final class PhotosTests: XCTestCase {
    private func makeFolder(_ root: URL, name: String, red: CGFloat, blue: CGFloat) throws -> URL {
        let folder = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = CGImageDestinationCreateWithURL(folder.appendingPathComponent("photo.png") as CFURL,
                                                          "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, testImage(red: red, blue: blue), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return folder
    }

    private func isBlue(_ model: SlideshowModel) -> Bool {
        guard let image = model.current?.image else { return false }
        // ImageIO の出力順に依存せず NSBitmapImageRep で色を確認する。
        let rep = NSBitmapImageRep(cgImage: image)
        guard let color = rep.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB) else { return false }
        return color.blueComponent > 0.8 && color.redComponent < 0.2
    }

    func testFolderChangeReloadsAllDisplaysAfterSettingsAreSaved() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let red = try makeFolder(root, name: "red", red: 1, blue: 0)
        let blue = try makeFolder(root, name: "blue", red: 0, blue: 1)
        let settings = TestSettings()
        settings.store.folderBookmark = try red.bookmarkData()
        let session = SlideshowSession(settings: settings.store)
        defer { session.end() }
        let one = session.makeSlideshow(pixelSize: CGSize(width: 64, height: 64))
        let two = session.makeSlideshow(pixelSize: CGSize(width: 128, height: 128))
        session.begin()
        await eventually { one.current != nil && two.current != nil }
        XCTAssertFalse(isBlue(one))
        let oldID = one.current?.id
        settings.store.folderBookmark = try blue.bookmarkData()
        XCTAssertEqual(one.current?.id, oldID, "再読込中も直前の画像を保持する")
        await eventually { self.isBlue(one) && self.isBlue(two) }

        // ブックマークの自動更新と同様、同じ URL なら表示を作り直さない。
        let currentID = one.current?.id
        settings.store.folderBookmark = try blue.bookmarkData()
        await mainTurn()
        await mainTurn()
        XCTAssertEqual(one.current?.id, currentID)
    }

    func testEmptyFolderClearsImageAndLaterFolderChangeRecovers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let red = try makeFolder(root, name: "red", red: 1, blue: 0)
        let blue = try makeFolder(root, name: "blue", red: 0, blue: 1)
        let empty = root.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        let settings = TestSettings()
        settings.store.folderBookmark = try red.bookmarkData()
        let session = SlideshowSession(settings: settings.store)
        defer { session.end() }
        let model = session.makeSlideshow(pixelSize: CGSize(width: 64, height: 64))
        session.begin()
        await eventually { model.current != nil }
        settings.store.folderBookmark = try empty.bookmarkData()
        await eventually { model.current == nil }
        settings.store.folderBookmark = try blue.bookmarkData()
        await eventually { self.isBlue(model) }
    }

    func testRapidFolderChangesAndDisplayRebuildUseLatestFolder() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let red = try makeFolder(root, name: "red", red: 1, blue: 0)
        let blue = try makeFolder(root, name: "blue", red: 0, blue: 1)
        let settings = TestSettings()
        settings.store.folderBookmark = try red.bookmarkData()
        let session = SlideshowSession(settings: settings.store)
        defer { session.end() }
        let old = session.makeSlideshow(pixelSize: CGSize(width: 64, height: 64))
        session.begin()
        settings.store.folderBookmark = try blue.bookmarkData()
        settings.store.folderBookmark = try red.bookmarkData()
        settings.store.folderBookmark = try blue.bookmarkData()
        session.removeSlideshows()
        let replacement = session.makeSlideshow(pixelSize: CGSize(width: 128, height: 128))
        await eventually { self.isBlue(replacement) }
        XCTAssertNil(old.current)
    }

    func testEndingSessionDoesNotPublishPendingScanOrDecode() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try makeFolder(root, name: "photos", red: 1, blue: 0)
        let settings = TestSettings()
        settings.store.folderBookmark = try folder.bookmarkData()
        let session = SlideshowSession(settings: settings.store)
        let model = session.makeSlideshow(pixelSize: CGSize(width: 64, height: 64))
        session.begin()
        session.end()
        await mainTurn()
        await mainTurn()
        XCTAssertNil(model.current)
        // 同じセッションを開き直せることも確認する。
        let next = session.makeSlideshow(pixelSize: CGSize(width: 64, height: 64))
        session.begin()
        await eventually { next.current != nil }
        session.end()
        XCTAssertNil(next.current)
    }
}

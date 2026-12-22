import AppKit
import SwiftUI
import XCTest
@testable import NowPlayingSaverCore

final class ClockLayoutTests: XCTestCase {
    func testMoveUsesScreenProportionsAndKeepsEntireClockInsideScreen() {
        let original = ClockLayout.defaultFrame
        let moved = ClockLayout.moved(original, by: CGSize(width: 144, height: 90), in: CGSize(width: 1440, height: 900))
        XCTAssertEqual(moved.x, 0.35, accuracy: 0.0001)
        XCTAssertEqual(moved.y, 0.185, accuracy: 0.0001)
        let smallerScreen = ClockLayout.moved(original, by: CGSize(width: 72, height: 45), in: CGSize(width: 720, height: 450))
        XCTAssertEqual(moved, smallerScreen)
        let edge = ClockLayout.moved(moved, by: CGSize(width: 10000, height: -10000), in: CGSize(width: 720, height: 1280))
        XCTAssertEqual(edge.x + edge.w, 1, accuracy: 0.0001)
        XCTAssertEqual(edge.y, 0)
        XCTAssertEqual(edge.w, original.w)
        XCTAssertEqual(edge.h, original.h)
    }

    func testResizeKeepsOriginAndStopsAtScreenEdgeAndMinimumSize() {
        let start = NormRect(x: 0.4, y: 0.7, w: 0.5, h: 0.22)
        let large = ClockLayout.resized(start, by: CGSize(width: 10000, height: 10000), in: CGSize(width: 1440, height: 900))
        XCTAssertEqual(large.x, start.x)
        XCTAssertEqual(large.y, start.y)
        XCTAssertEqual(large.x + large.w, 1, accuracy: 0.0001)
        XCTAssertEqual(large.y + large.h, 1, accuracy: 0.0001)
        let small = ClockLayout.resized(start, by: CGSize(width: -10000, height: -10000), in: CGSize(width: 1440, height: 900))
        XCTAssertEqual(small.w, ClockLayout.minWidth)
        XCTAssertEqual(small.h, ClockLayout.minHeight)
        XCTAssertEqual(ClockLayout.moved(start, by: CGSize(width: 10, height: 10), in: .zero), start)
    }

    @MainActor
    func testSavedClockPlacementSurvivesReloadAndResetDoesNotChangeTrackLayout() {
        let settings = TestSettings()
        let trackLayout = settings.store.infoBlock.frame
        let placement = NormRect(x: 0.1, y: 0.5, w: 0.3, h: 0.18)
        settings.store.clockFrame = placement
        let restored = SettingsStore(defaults: settings.defaults)
        XCTAssertEqual(restored.clockFrame, placement)
        XCTAssertEqual(restored.clockAlignment, .center)
        for alignment in TextAlign.allCases {
            restored.clockAlignment = alignment
            XCTAssertEqual(SettingsStore(defaults: settings.defaults).clockAlignment, alignment)
        }
        XCTAssertFalse(restored.showClock)
        restored.resetClockLayout()
        XCTAssertEqual(SettingsStore(defaults: settings.defaults).clockFrame, ClockLayout.defaultFrame)
        XCTAssertEqual(SettingsStore(defaults: settings.defaults).clockAlignment, .center)
        XCTAssertEqual(restored.infoBlock.frame, trackLayout)
    }

    func testInvalidPlacementAndLocalizedGlyphsFitSafely() {
        XCTAssertEqual(ClockLayout.clamped(NormRect(x: .nan, y: 0, w: 1, h: 1)), ClockLayout.defaultFrame)
        // OS 標準の時計と同じくプロポーショナル数字なので、「1」の多い時刻は幅が狭くなる。
        XCTAssertLessThan(ClockGlyphs(text: "11:11").bounds.width, ClockGlyphs(text: "00:00").bounds.width)
        for text in ["11:54", "11:54 AM", "٢٣:٥٩", "23.59"] {
            let glyphs = ClockGlyphs(text: text)
            XCTAssertFalse(glyphs.outline.isEmpty, text)
            let target = CGRect(x: 0, y: 0, width: 300, height: 100)
            let bounds = glyphs.path(in: target).boundingRect
            XCTAssertGreaterThan(bounds.width, 0, text)
            XCTAssertGreaterThan(bounds.height, 0, text)
            XCTAssertGreaterThanOrEqual(bounds.minX, -0.001, text)
            XCTAssertGreaterThanOrEqual(bounds.minY, -0.001, text)
            XCTAssertLessThanOrEqual(bounds.maxX, target.maxX + 0.001, text)
            XCTAssertLessThanOrEqual(bounds.maxY, target.maxY + 0.001, text)
        }
    }
    func testTimeOmitsDayPeriodLikeTheSystemClock() {
        let zone = TimeZone(identifier: "Asia/Tokyo")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let afternoon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 15, minute: 5))!
        func time(_ id: String) -> String {
            ClockFace.text(afternoon, format: ClockFace.timeFormat, locale: Locale(identifier: id), calendar: calendar, timeZone: zone)
        }
        XCTAssertEqual(time("en_US"), "3:05")
        XCTAssertEqual(time("en_GB"), "15:05")
        XCTAssertEqual(time("ja_JP"), "15:05")
        for id in ["en_US", "ko_KR", "zh_Hans_CN", "ar_EG"] {
            let text = time(id)
            XCTAssertFalse(text.contains("PM") || text.contains("오후") || text.contains("下午") || text.contains("م"), "\(id): \(text)")
        }
    }

    func testSofteningRoundsCornersWithoutChangingWeight() {
        let sharp = ClockGlyphs(text: "14:44", softening: 0)
        let soft = ClockGlyphs(text: "14:44")
        // 角を丸めても外形はほぼ変わらない（太さを保つ）。
        XCTAssertEqual(soft.outline.boundingBoxOfPath.width, sharp.outline.boundingBoxOfPath.width, accuracy: 1)
        XCTAssertEqual(soft.outline.boundingBoxOfPath.height, sharp.outline.boundingBoxOfPath.height, accuracy: 1)
        // 長方形の字形「I」の左下の角は、角を丸めると塗られなくなる。
        let sharpI = ClockGlyphs(text: "I", softening: 0).outline
        let softI = ClockGlyphs(text: "I").outline
        let corner = sharpI.boundingBoxOfPath.origin
        let probe = CGPoint(x: corner.x + 0.3, y: corner.y + 0.3)
        XCTAssertTrue(sharpI.contains(probe))
        XCTAssertFalse(softI.contains(probe))
    }

    func testSofteningOnlyTrimsCornersOfEveryDigit() {
        // 輪郭が自己交差する 2・6・9 でも、線の途中が欠けたり内側に穴が開いたりしない。
        let expectedContours = [2, 1, 1, 1, 2, 1, 2, 1, 3, 2]
        for digit in 0...9 {
            let sharp = ClockGlyphs(text: "\(digit)", softening: 0).outline
            let soft = ClockGlyphs(text: "\(digit)").outline
            for path in [sharp, soft] {
                var contours = 0
                path.applyWithBlock { if $0.pointee.type == .moveToPoint { contours += 1 } }
                XCTAssertEqual(contours, expectedContours[digit], "\(digit)")
            }
            // 角の丸めで削れるのは縁から半径未満の範囲だけ。それより内側は必ず残る。
            let radius = ClockGlyphs.timeSoftening * ClockGlyphs.timeFont.pointSize
            let shape = sharp.normalized(using: .winding)
            let edge = shape.copy(strokingWithWidth: radius * 2.1, lineCap: .round, lineJoin: .round, miterLimit: 1)
            let box = shape.boundingBoxOfPath
            var core = 0, lost = 0
            for x in stride(from: box.minX, to: box.maxX, by: 0.5) {
                for y in stride(from: box.minY, to: box.maxY, by: 0.5) {
                    let point = CGPoint(x: x, y: y)
                    guard shape.contains(point), !edge.contains(point) else { continue }
                    core += 1
                    if !soft.contains(point) { lost += 1 }
                }
            }
            XCTAssertGreaterThan(core, 0, "\(digit)")
            XCTAssertEqual(lost, 0, "\(digit)")
        }
    }

    func testDateGlyphsIncludeJapaneseAndOtherFallbackFonts() {
        let font = NSFont.systemFont(ofSize: 26, weight: .regular)
        for text in ["12月18日(金)", "Fri, December 18", "الجمعة، ١٨ ديسمبر"] {
            let glyphs = ClockGlyphs(text: text, font: font, tracking: 0, softening: 0)
            XCTAssertFalse(glyphs.outline.isEmpty, text)
            let target = CGRect(x: 0, y: 0, width: 300, height: 60)
            let bounds = glyphs.path(in: target).boundingRect
            XCTAssertGreaterThan(bounds.width, 0, text)
            XCTAssertGreaterThan(bounds.height, 0, text)
            XCTAssertGreaterThanOrEqual(bounds.minX, -0.001, text)
            XCTAssertGreaterThanOrEqual(bounds.minY, -0.001, text)
            XCTAssertLessThanOrEqual(bounds.maxX, target.maxX + 0.001, text)
            XCTAssertLessThanOrEqual(bounds.maxY, target.maxY + 0.001, text)
        }
    }

}

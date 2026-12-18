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
        XCTAssertEqual(ClockGlyphs(text: "11:11").bounds.width, ClockGlyphs(text: "00:00").bounds.width, accuracy: 0.001)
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
    func testDateGlyphsIncludeJapaneseAndOtherFallbackFonts() {
        let font = NSFont.systemFont(ofSize: 26, weight: .regular)
        for text in ["12月18日(金)", "Fri, December 18", "الجمعة، ١٨ ديسمبر"] {
            let glyphs = ClockGlyphs(text: text, font: font)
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

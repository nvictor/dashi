import AppKit
import XCTest
@testable import Dashi

final class AppFontTests: XCTestCase {
    func testDefaultsMatchTheSystemTextStyles() {
        for style in [NSFont.TextStyle.title3, .headline, .body, .callout, .caption1] {
            XCTAssertEqual(AppFont().pointSize(style), NSFont.preferredFont(forTextStyle: style).pointSize)
        }
        XCTAssertNil(AppFont().customFont(.body, weight: .regular))
    }

    func testSizeScalesEveryStyleAndStaysInRange() {
        XCTAssertEqual(AppFont(size: 16).pointSize(.body), 16, accuracy: 0.01)
        XCTAssertGreaterThan(AppFont(size: 16).pointSize(.caption1), AppFont().pointSize(.caption1))
        XCTAssertEqual(AppFont(size: 400).pointSize(.body), 18, accuracy: 0.01)
        XCTAssertEqual(AppFont(size: 0).pointSize(.body), 11, accuracy: 0.01)
        XCTAssertEqual(AppFont(size: 11).layoutScale, 1)
    }

    func testWeightShiftsHeadingsAndBodyTogether() {
        XCTAssertEqual(TextWeight.light.applied(to: .regular), .light)
        XCTAssertEqual(TextWeight.light.applied(to: .bold), .semibold)
        XCTAssertEqual(TextWeight.regular.applied(to: .medium), .medium)
        XCTAssertEqual(TextWeight.semibold.applied(to: .bold), .black)
        for weight in TextWeight.allCases {
            XCTAssertGreaterThan(weight.applied(to: .bold).rawValue, weight.applied(to: .regular).rawValue)
        }
    }

    func testChosenFamilyIsUsedAndAMissingOneFallsBack() throws {
        let font = try XCTUnwrap(AppFont(family: "Menlo", size: 15).customFont(.body, weight: .regular))
        XCTAssertEqual(font.familyName, "Menlo")
        XCTAssertEqual(font.pointSize, 15, accuracy: 0.01)
        for family in ["Avenir Next", "Helvetica Neue"] {
            let weights: [NSFont.Weight] = [.ultraLight, .regular, .bold]
            let names = weights.compactMap { AppFont(family: family).customFont(.body, weight: $0)?.fontName }
            XCTAssertEqual(Set(names).count, 3, "\(names)")
            let light = try XCTUnwrap(AppFont(family: family).customFont(.body, weight: family == "Avenir Next" ? .ultraLight : .light))
            XCTAssertTrue(light.fontName.contains("Light"), light.fontName)
            XCTAssertFalse(light.fontName.contains("Italic"), light.fontName)
        }
        XCTAssertNil(AppFont(family: "No Such Family").customFont(.body, weight: .regular))
    }
}

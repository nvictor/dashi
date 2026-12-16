import AppKit
import XCTest
@testable import Dashi

final class AppFontTests: XCTestCase {
    func testRolesAreDistinctSizesWithOneWeight() throws {
        let sizes = TextRole.allCases.map { AppFont().pointSize($0) }
        XCTAssertEqual(sizes, sizes.sorted(by: >))
        XCTAssertEqual(Set(sizes).count, sizes.count)
        XCTAssertEqual(AppFont().pointSize(.body), NSFont.systemFontSize)
        for family in ["Avenir Next", "Helvetica Neue"] {
            for weight in TextWeight.allCases {
                let names = try TextRole.allCases.map { try XCTUnwrap(AppFont(family: family, weight: weight).customFont($0)).fontName }
                XCTAssertEqual(Set(names).count, 1, "\(names)")
            }
            let regular = try XCTUnwrap(AppFont(family: family).customFont(.title))
            XCTAssertFalse(NSFontManager.shared.traits(of: regular).contains(.boldFontMask))
        }
    }

    func testSizeScalesEveryRoleAndStaysInRange() {
        XCTAssertEqual(AppFont(size: 16).pointSize(.body), 16, accuracy: 0.01)
        XCTAssertGreaterThan(AppFont(size: 16).pointSize(.label), AppFont().pointSize(.label))
        XCTAssertEqual(AppFont(size: 400).pointSize(.body), 18, accuracy: 0.01)
        XCTAssertEqual(AppFont(size: 0).pointSize(.body), 11, accuracy: 0.01)
        XCTAssertEqual(AppFont(size: 11).layoutScale, 1)
    }

    func testChosenFamilyAndWeightAreUsedAndAMissingFamilyFallsBack() throws {
        let menlo = try XCTUnwrap(AppFont(family: "Menlo", size: 15).customFont(.body))
        XCTAssertEqual(menlo.familyName, "Menlo")
        XCTAssertEqual(menlo.pointSize, 15, accuracy: 0.01)
        let light = try XCTUnwrap(AppFont(family: "Helvetica Neue", weight: .light).customFont(.body))
        XCTAssertEqual(light.fontName, "HelveticaNeue-Light")
        XCTAssertNil(AppFont().customFont(.body))
        XCTAssertNil(AppFont(family: "No Such Family").customFont(.body))
    }
}

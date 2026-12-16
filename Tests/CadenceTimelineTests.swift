import Foundation
import XCTest
@testable import Dashi

final class CadenceTimelineTests: XCTestCase {
    private let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
    private func cadence(_ period: Calendar.Component, start: String = "2026-11-01T12:00:00Z", resumed: String? = nil, event: String? = nil) -> WorkCadence {
        WorkCadence(period: period, zone: losAngeles, start: date(start), resumed: resumed.map(date), event: event.map(date))
    }

    func testOverdueStartsWhenTheFirstMissedPeriodEnds() {
        // Completed Sunday, so all of Monday was missed and Tuesday began overdue.
        let now = date("2026-12-16T18:00:00Z")
        XCTAssertEqual(cadence(.day, event: "2026-12-13T20:00:00Z").overdueSince(now: now), date("2026-12-15T08:00:00Z"))
        XCTAssertNil(cadence(.day, event: "2026-12-15T20:00:00Z").overdueSince(now: now))
        XCTAssertNil(cadence(.day, event: "2026-12-16T17:00:00Z").overdueSince(now: now))
    }

    func testOverdueStartMatchesTheStateChange() throws {
        let now = date("2026-12-30T12:00:00Z")
        for item in [cadence(.weekOfYear), cadence(.weekOfYear, event: "2026-12-10T12:00:00Z"),
                     cadence(.weekOfYear, resumed: "2026-12-16T12:00:00Z", event: "2026-11-20T12:00:00Z"),
                     cadence(.day, start: "2026-12-20T08:00:00Z"), cadence(.day, event: "2026-12-27T12:00:00Z")] {
            let since = try XCTUnwrap(item.overdueSince(now: now))
            XCTAssertEqual(item.state(at: since), .overdue)
            XCTAssertEqual(item.state(at: since.addingTimeInterval(-1)), .due)
        }
    }

    func testDeadlineLabelsUseTheItemTimeZone() {
        // 10 PM Wednesday in Los Angeles is already Thursday in UTC.
        let late = date("2026-12-17T06:00:00Z")
        XCTAssertEqual(cadence(.day, event: "2026-12-15T20:00:00Z").deadlineLabel(at: late), "Due today")
        XCTAssertEqual(cadence(.weekOfYear, event: "2026-12-10T20:00:00Z").deadlineLabel(at: late), "Due Sunday")
        XCTAssertEqual(cadence(.weekOfYear, event: "2026-12-10T20:00:00Z").deadlineLabel(at: date("2026-12-14T09:00:00Z")), "Due Sunday")
        XCTAssertEqual(cadence(.month, event: "2026-11-10T20:00:00Z").deadlineLabel(at: late), "Due Dec 31")
        XCTAssertEqual(cadence(.day, event: "2026-12-13T20:00:00Z").deadlineLabel(at: late), "Overdue since Tuesday")
        XCTAssertNil(cadence(.day, event: "2026-12-17T05:00:00Z").deadlineLabel(at: late))
    }

    func testUrgencyKeepsBlockedAndIssuesVisible() {
        let now = date("2026-12-16T18:00:00Z")
        var item = DashboardItem(folder: URL(fileURLWithPath: "/work/a"), packageID: "a", name: "a", kind: .coach)
        item.status = "blocked"
        item.cadence = cadence(.day, event: "2026-12-15T20:00:00Z")
        XCTAssertEqual(item.urgency(now: now), "Blocked · Due today")
        item.attentionReason = "Decide"
        XCTAssertEqual(item.urgency(now: now), "Needs attention")
        item.diagnostics = ["Check cadence"]
        XCTAssertEqual(item.urgency(now: now), "Blocked · Has issues")
    }

    func testTimelineScaleClampsToVisibleDays() {
        let now = date("2026-12-16T18:00:00Z")
        let scale = TimelineScale(now: now, width: 700)
        XCTAssertEqual(scale.days.count, 14)
        XCTAssertEqual(scale.x(now.addingTimeInterval(-60 * 86_400)), 0)
        XCTAssertEqual(scale.x(now.addingTimeInterval(60 * 86_400)), 700)
        XCTAssertEqual(scale.x(Calendar.current.startOfDay(for: now)), 350, accuracy: 3)
    }
}

import Foundation
import XCTest
@testable import Dashi

final class DashboardQueryTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-15T17:00:00Z")!

    private func item(_ name: String, _ kind: PackageKind? = .workflow, status: String = "active", attention: String? = nil,
                      overdue: Bool = false, configured: Bool = false, issue: String? = nil, archived: Bool = false) -> DashboardItem {
        var item = DashboardItem(folder: URL(fileURLWithPath: "/work/\(name)"), packageID: name, name: name, kind: kind)
        item.status = status
        item.attentionReason = attention
        if overdue {
            item.cadence = WorkCadence(period: .weekOfYear, zone: TimeZone(identifier: "America/New_York")!,
                                       start: now.addingTimeInterval(-40 * 86_400), resumed: nil, event: nil)
        }
        item.cadenceConfigured = overdue || configured
        if let issue { item.diagnostics = [issue] }
        if archived { item.archivedAt = now }
        return item
    }

    private func names(_ items: [DashboardItem], _ query: DashboardQuery) -> [String: [String]] {
        Dictionary(uniqueKeysWithValues: query.sections(of: items).map { ($0.kind.rawValue, $0.items.map(\.name)) })
    }

    func testOverviewGroupsEachItemOnceInOrder() {
        let items = [item("finished", status: "completed"), item("dropped", status: "abandoned"),
                     item("other"), item("due", .coach, overdue: true),
                     item("both", .coach, attention: "Decide", overdue: true),
                     item("closed-request", status: "completed", attention: "Review the result"),
                     item("archived", archived: true)]
        let sections = DashboardQuery(now: now).sections(of: items)
        XCTAssertEqual(sections.map(\.kind), [.needsAttention, .due, .other, .finished])
        XCTAssertEqual(sections.map { $0.items.map(\.name) },
                       [["both", "closed-request"], ["due"], ["other"], ["dropped", "finished"]])
        XCTAssertEqual(DashboardQuery(now: now).sections(of: [items[2]]).map(\.kind), [.other])
        XCTAssertTrue(DashboardQuery(now: now).sections(of: []).isEmpty)
    }

    func testStateViewsAreIndependent() {
        let items = [item("request", attention: "Decide"), item("due", .task, status: "ready", overdue: true),
                     item("due-request", .coach, status: "blocked", attention: "Grant access", overdue: true),
                     item("paused-cadence", .coach, status: "paused", overdue: true),
                     item("archived", attention: "Old", archived: true)]
        XCTAssertEqual(names(items, .init(selection: .needsAttention, now: now)), ["": ["due-request", "request"]])
        XCTAssertEqual(names(items, .init(selection: .due, now: now)), ["": ["due", "due-request"]])
        XCTAssertEqual(names(items, .init(selection: .inProgress, now: now)), ["": ["request"]])
        XCTAssertEqual(names(items, .init(selection: .archived, now: now)), ["": ["archived"]])
    }

    func testInProgressNeedsActiveStatusAndNoConfiguredCadence() {
        XCTAssertTrue(item("a").isInProgress)
        XCTAssertFalse(item("a", .coach, overdue: true).isInProgress)
        XCTAssertFalse(item("a", .coach, configured: true, issue: "Check cadence").isInProgress)
        for status in ["ready", "paused", "blocked", "completed", "abandoned", "Unavailable"] {
            XCTAssertFalse(item("a", status: status).isInProgress, status)
        }
    }

    func testIssuesAreNotAttentionAndNeverFinished() {
        var stale = item("stale", status: "completed")
        stale.stale = true
        let items = [item("invalid", status: "completed", issue: "Omit next_action"), stale,
                     item("unreadable", nil, status: "Unavailable", issue: "Missing STATE.md"), item("done", status: "completed")]
        XCTAssertTrue(names(items, .init(selection: .needsAttention, now: now)).isEmpty)
        let sections = DashboardQuery(now: now).sections(of: items)
        XCTAssertEqual(sections.map(\.kind), [.other, .finished])
        XCTAssertEqual(Set(sections[0].items.map(\.name)), ["invalid", "stale", "unreadable"])
        XCTAssertEqual(sections[0].issueCount, 3)
        XCTAssertEqual(sections[1].items.map(\.name), ["done"])
        XCTAssertEqual(items[2].cardLine, "Missing STATE.md")
        XCTAssertEqual(items[2].metadataLine(now: now), "Issue · Unable to read")
        XCTAssertEqual(items[0].metadataLine(now: now), "Workflow · Completed · Has issues")
        XCTAssertEqual(stale.metadataLine(now: now), "Workflow · Stale")
    }

    func testProfileComposesWithSelectionSearchAndSource() {
        let items = [item("sre", .coach, overdue: true), item("sql", .coach, overdue: true), item("sre-audit", .task, overdue: true),
                     item("sre-flow", .workflow)]
        XCTAssertEqual(names(items, .init(selection: .due, profile: .coach, search: "SRE", now: now)), ["": ["sre"]])
        XCTAssertEqual(names(items, .init(profile: .workflow, now: now)), ["Other Work": ["sre-flow"]])
        XCTAssertTrue(names(items, .init(selection: .due, profile: .opportunity, now: now)).isEmpty)
        let source = DashboardSelection.source(UUID())
        XCTAssertEqual(names(items, .init(selection: source, sourcePath: "/work/sre", now: now)), ["Due": ["sre"]])
        XCTAssertEqual(names(items, .init(selection: source, sourcePath: "/work", profile: .task, now: now)), ["Due": ["sre-audit"]])
        XCTAssertTrue(names(items, .init(selection: source, now: now)).isEmpty)
    }

    func testOrderingAppliesWithinSections() {
        var recent = item("recent", status: "ready"), old = item("old")
        recent.lastEvent = now
        old.lastEvent = now.addingTimeInterval(-100)
        XCTAssertEqual(names([old, recent], .init(ordering: .recent, now: now)), ["Other Work": ["recent", "old"]])
        XCTAssertEqual(names([recent, old], .init(ordering: .status, now: now)), ["Other Work": ["old", "recent"]])
        var due = item("due", .coach, overdue: true)
        due.cadence = WorkCadence(period: .weekOfYear, zone: .gmt, start: now.addingTimeInterval(-60), resumed: nil, event: nil)
        due.lastEvent = now
        XCTAssertEqual(names([due, item("overdue", .coach, overdue: true)], .init(ordering: .due, now: now)), ["Due": ["overdue", "due"]])
    }

    func testCardText() {
        var work = item("a", attention: "Approve\nthe plan")
        work.summary = "Write the plan"
        XCTAssertEqual(work.cardLine, "Approve the plan")
        XCTAssertEqual(work.nextAction, "Write the plan")
        work.attentionReason = nil
        XCTAssertEqual(work.cardLine, "Write the plan")
        work.status = "completed"
        work.summary = "\n- **Delivered** the `report`.\n- Archived notes."
        XCTAssertEqual(work.cardLine, "Delivered the report.")
        XCTAssertNil(work.nextAction)
        XCTAssertEqual(work.prompts.map(\.title), ["Copy Status Prompt"])
        XCTAssertEqual(item("b", .coach, overdue: true).prompts.map(\.title), ["Copy Coaching Prompt", "Copy Status Prompt"])
        XCTAssertTrue(item("c", issue: "Broken").prompts.isEmpty)
        XCTAssertEqual(item("b", .coach, overdue: true).metadataLine(now: now), "Coach · Overdue")
        XCTAssertEqual(item("b", .task, status: "blocked", overdue: true).metadataLine(now: now), "Task · Blocked · Overdue")
    }

    func testGridNavigationCrossesSections() {
        let grid = GridNavigation(sections: [["a", "b", "c", "d"], ["e", "f"]], columns: 3)
        XCTAssertEqual(grid.target(from: "a", .right), "b")
        XCTAssertEqual(grid.target(from: "d", .right), "e")
        XCTAssertEqual(grid.target(from: "c", .down), "d")
        XCTAssertEqual(grid.target(from: "d", .down), "e")
        XCTAssertEqual(grid.target(from: "f", .up), "d")
        XCTAssertNil(grid.target(from: "a", .up))
        XCTAssertNil(grid.target(from: "f", .down))
        XCTAssertNil(grid.target(from: "gone", .left))
    }
}

extension WorkReaderTests {
    func testDescriptionIntroAndSupportingFiles() throws {
        let folder = try item()
        try put(folder, "STATE.md", "---\nstatus: completed\n---\n# State\n\nShipped.\n\n## Evidence\nReport")
        try put(folder.appendingPathComponent("artifacts/reports"), "one.md", "1")
        try put(folder.appendingPathComponent("references"), "two.md", "2")
        try put(folder.appendingPathComponent("references"), ".hidden", "x")
        try put(root, "outside.md", "x")
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("references/link.md"),
                                                   withDestinationURL: root.appendingPathComponent("outside.md"))
        let record = try XCTUnwrap(PackageReader.read(folder))
        XCTAssertTrue(record.diagnostics.isEmpty, "\(record.diagnostics)")
        XCTAssertEqual(record.purpose, "Review: examples")
        XCTAssertEqual(record.stateIntro, "Shipped.")
        XCTAssertEqual(record.supportingFiles.map(\.path), ["artifacts/reports/one.md", "references/two.md"])
        XCTAssertTrue(record.supportingFiles.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
        let limited = PackageReader.supportingFiles(in: folder, limit: 1)
        XCTAssertEqual(limited.files.count, 1)
        XCTAssertTrue(limited.more)
    }

    func testFailedCadenceIsStillConfigured() throws {
        let broken = try item("broken", kind: "coach", metadata: "  cadence_frequency: weekly", state: "status: active\nnext_action: Practice")
        let record = try XCTUnwrap(PackageReader.read(broken))
        XCTAssertNil(record.cadence)
        XCTAssertTrue(record.cadenceConfigured)
        XCTAssertFalse(record.isInProgress)
        let plain = try XCTUnwrap(PackageReader.read(try item("plain", state: "status: active\nnext_action: Go")))
        XCTAssertFalse(plain.cadenceConfigured)
        XCTAssertTrue(plain.isInProgress)
    }
}

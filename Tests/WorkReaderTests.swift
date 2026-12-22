import Foundation
import XCTest
@testable import Dashi

final class WorkReaderTests: XCTestCase {
    var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func put(_ folder: URL, _ name: String, _ content: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try content.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    private let weekly = """
      cadence_frequency: weekly
      cadence_basis: completion
      cadence_timezone: America/New_York
    """

    func item(_ name: String = "sample", kind: String = "workflow", metadata: String = "",
                      state: String = "status: ready\nnext_action: Review the draft.") throws -> URL {
        let folder = root.appendingPathComponent(name)
        try put(folder, "SKILL.md", """
        ---
        name: \(folder.lastPathComponent)
        description: "Review: examples"
        metadata:
          format: work/v1
          kind: \(kind)
        \(metadata)
        ---
        Read STATE.md and MEMORY.md.
        """)
        try put(folder, "STATE.md", "---\n\(state)\n---\n# State\n\n## Evidence\nDraft ready.")
        try put(folder, "MEMORY.md", "# Memory")
        return folder
    }

    func testAllProfilesAndIndependentPrompts() throws {
        for kind in PackageKind.allCases {
            let key = kind.rawValue.lowercased()
            let folder = try item(key, kind: key)
            let record = try XCTUnwrap(PackageReader.read(folder))
            XCTAssertEqual(record.kind, kind)
            XCTAssertEqual(record.name, key)
            XCTAssertEqual(record.summary, "Review the draft.")
            XCTAssertEqual(record.sections.first?.body, "Draft ready.")
            XCTAssertTrue(record.diagnostics.isEmpty, "\(record.diagnostics)")
            XCTAssertTrue(try XCTUnwrap(record.runPrompt).contains("SKILL.md"))
            XCTAssertFalse(try XCTUnwrap(record.runPrompt).contains("runner.md"))
            XCTAssertTrue(try XCTUnwrap(record.statusPrompt).contains("read-only"))
        }
        XCTAssertEqual(Discovery.scan([root, root]).count, PackageKind.allCases.count)
    }

    func testProjectPromptsAndFocus() throws {
        let folder = try item("cookbook", kind: "project")
        for status in ["ready", "active", "paused", "blocked"] {
            let blockers = status == "blocked" ? "\nblockers: [No kitchen]" : ""
            try put(folder, "STATE.md", "---\nstatus: \(status)\nnext_action: Compare structures.\(blockers)\n---\n# State\n\n## Current focus\nFind a structure.\n\n## Milestones\n- Open: one tested chapter")
            let record = try XCTUnwrap(PackageReader.read(folder))
            XCTAssertTrue(record.diagnostics.isEmpty, "\(record.diagnostics)")
            XCTAssertEqual(record.kind?.pluralName, "Projects")
            XCTAssertEqual(record.nextAction, "Compare structures.")
            XCTAssertEqual(record.sections.map(\.title), ["Current focus", "Milestones"])
            XCTAssertEqual(record.runPromptTitle, status == "ready" ? "Copy Start Prompt" : "Copy Resume Prompt")
            let prompt = try XCTUnwrap(record.runPrompt)
            XCTAssertEqual(prompt.contains("Start the project."), status == "ready")
            XCTAssertEqual(prompt.contains("Treat proposals as undecided"), status != "ready")
        }
        try put(folder, "STATE.md", "---\nstatus: completed\n---\n# State\n\nPublished.")
        let closed = try XCTUnwrap(PackageReader.read(folder))
        XCTAssertTrue(closed.isFinished)
        XCTAssertNil(closed.runPrompt)
    }

    func testUnversionedWorkflowsAreIssuesOnly() throws {
        for (index, lower) in [true, false].enumerated() {
            let folder = root.appendingPathComponent("workflows/one-\(index)")
            try put(folder, "SKILL.md", "---\nname: one-\(index)\ndescription: Demo\n---\nResume.")
            try put(folder, lower ? "state.md" : "STATE.md", "# State\n- Status: Ready")
            try put(folder, lower ? "memory.md" : "MEMORY.md", "# Memory")
            if lower { try put(folder, "workflow.md", "Procedure") }
            let record = try XCTUnwrap(PackageReader.read(folder))
            XCTAssertTrue(record.diagnostics.contains { $0.contains("metadata.format") })
            XCTAssertNil(record.kind)
            XCTAssertEqual(record.status, "Unavailable")
            XCTAssertNil(record.runPrompt)
            XCTAssertNil(record.statusPrompt)
        }
        XCTAssertEqual(Discovery.scan([root]).count, 2)
    }

    func testReadOnlyAndNestedFixtures() throws {
        let folder = try item()
        _ = try item("sample/assets/example")
        let files = ["SKILL.md", "STATE.md", "MEMORY.md"].map { folder.appendingPathComponent($0) }
        let before = try files.map { try Data(contentsOf: $0) }
        XCTAssertEqual(Discovery.scan([root, folder]).count, 1)
        XCTAssertEqual(before, try files.map { try Data(contentsOf: $0) })
    }

    func testMalformedAndConflictingCandidatesRemainVisible() throws {
        let conflict = try item("conflict")
        try put(conflict, "manifest.json", "{}")
        let broken = try item("bad-skill")
        try put(broken, "SKILL.md", "---\nmetadata:\n  format: work/v1\n  kind: [\n---\nBody")
        _ = try item("duplicate", state: "status: active\nstatus: completed")
        _ = try item("invalid", kind: "automation")
        _ = try item("closed", state: "status: completed\nnext_action: Resume")
        _ = try item("unavailable", state: "status: blocked\nnext_action: Wait")
        let missing = try item("missing")
        try FileManager.default.removeItem(at: missing.appendingPathComponent("MEMORY.md"))
        let found = Discovery.scan([root])
        XCTAssertEqual(found.count, 7)
        for entry in found {
            XCTAssertFalse(entry.diagnostics.isEmpty, entry.name)
            XCTAssertNil(entry.runPrompt, entry.name)
        }
    }

    func testFilenameCaseAndEscape() throws {
        let folder = try item()
        let memory = folder.appendingPathComponent("MEMORY.md")
        try FileManager.default.removeItem(at: memory)
        try put(folder, "memory.md", "# Memory")
        XCTAssertTrue(try XCTUnwrap(PackageReader.read(folder)).hasIssues)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("memory.md"))
        try put(root, "external.md", "Private")
        try FileManager.default.createSymbolicLink(at: memory, withDestinationURL: root.appendingPathComponent("external.md"))
        XCTAssertTrue(try XCTUnwrap(PackageReader.read(folder)).hasIssues)
    }

    func testAttentionBlockersAndArchive() throws {
        let folder = try item(metadata: "  title: 'Review: status #1'", state: """
        status: active
        next_action: >-
          Review the
          second draft.
        attention: "Approve: version #2"
        blockers:
          - Awaiting access
        archived_at: "2026-12-01T12:00:00Z"
        """)
        let record = try XCTUnwrap(PackageReader.read(folder))
        XCTAssertTrue(record.diagnostics.isEmpty, "\(record.diagnostics)")
        XCTAssertEqual(record.name, "Review: status #1")
        XCTAssertEqual(record.summary, "Review the second draft.")
        XCTAssertEqual(record.attentionReason, "Approve: version #2")
        XCTAssertEqual(record.blockers, ["Awaiting access"])
        XCTAssertTrue(record.isArchived)
        let blocked = try item("blocked", state: "status: blocked\nnext_action: Retry\nblockers: [Service unavailable]")
        XCTAssertFalse(try XCTUnwrap(PackageReader.read(blocked)).needsAttention)
    }

    func testCalendarWeekActivationAndResume() throws {
        let folder = try item(kind: "coach", metadata: weekly, state: """
        status: active
        next_action: Practice
        cadence_started_at: "2026-12-11T15:00:00-05:00"
        """)
        let record = try XCTUnwrap(PackageReader.read(folder))
        XCTAssertTrue(record.diagnostics.isEmpty, "\(record.diagnostics)")
        XCTAssertEqual(record.dueState(now: date("2026-12-14T05:00:00Z")), .due)
        XCTAssertEqual(record.dueState(now: date("2026-12-21T04:59:59Z")), .due)
        XCTAssertEqual(record.dueState(now: date("2026-12-21T05:00:00Z")), .overdue)
        var resumed = try XCTUnwrap(record.cadence)
        resumed = WorkCadence(period: resumed.period, zone: resumed.zone, start: resumed.start,
                              resumed: date("2026-12-23T11:00:00Z"), event: date("2026-12-21T05:00:00Z"))
        XCTAssertEqual(resumed.state(at: date("2026-12-24T12:00:00Z")), .met)
        XCTAssertEqual(resumed.state(at: date("2026-12-28T05:00:00Z")), .due)
        XCTAssertEqual(resumed.state(at: date("2027-01-04T05:00:00Z")), .overdue)
    }

    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

    func testDailyDSTAndMonthlyBoundaries() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let day = WorkCadence(period: .day, zone: zone, start: date("2026-03-08T05:00:00Z"), resumed: nil, event: nil)
        XCTAssertEqual(day.state(at: date("2026-03-09T03:59:59Z")), .due)
        XCTAssertEqual(day.state(at: date("2026-03-09T04:00:00Z")), .overdue)
        let month = WorkCadence(period: .month, zone: zone, start: date("2026-01-31T12:00:00Z"), resumed: nil, event: nil)
        XCTAssertEqual(month.state(at: date("2026-02-28T23:00:00Z")), .due)
        XCTAssertEqual(month.state(at: date("2026-03-01T05:00:00Z")), .overdue)
    }

    func testAttemptDoesNotEraseSuccessOrImplyCompletion() throws {
        let state = """
        status: active
        next_action: Try again
        cadence_started_at: "2026-11-01T11:00:00Z"
        last_run: {at: "2026-12-16T16:00:00Z", outcome: partial}
        last_success_at: "2026-12-02T08:00:00Z"
        last_completed_at: "2026-12-15T11:00:00Z"
        """
        let now = date("2026-12-17T12:00:00Z")
        let bySuccess = weekly.replacingOccurrences(of: "completion", with: "success")
        let task = try XCTUnwrap(PackageReader.read(try item(kind: "task", metadata: bySuccess, state: state)))
        XCTAssertEqual(task.outcome, "partial")
        XCTAssertEqual(task.dueState(now: now), .overdue)
        XCTAssertEqual(task.status, "active")
        let byCompletion = try item("coach", kind: "coach", metadata: weekly, state: state)
        XCTAssertEqual(PackageReader.read(byCompletion)?.dueState(now: now), .met)
    }

    func testSuspendedClosedAndInvalidCadence() throws {
        let now = date("2026-12-17T12:00:00Z")
        for status in ["ready", "active", "paused", "blocked", "completed", "abandoned"] {
            let closed = ["completed", "abandoned"].contains(status)
            var state = "status: \(status)\ncadence_started_at: 2026-11-01T11:00:00Z"
            if !closed { state += "\nnext_action: Check status" }
            if status == "blocked" { state += "\nblockers: [Awaiting data]" }
            let read = try XCTUnwrap(PackageReader.read(try item(status, metadata: weekly, state: state)))
            XCTAssertTrue(read.diagnostics.isEmpty)
            XCTAssertEqual(read.dueState(now: now), (closed || status == "paused") ? nil : .overdue)
            XCTAssertEqual(read.runPrompt == nil, closed)
        }
        let missing = try XCTUnwrap(PackageReader.read(try item(metadata: weekly)))
        XCTAssertEqual(missing.status, "ready")
        XCTAssertFalse(missing.diagnostics.isEmpty)
        XCTAssertNil(missing.dueState(now: now))
    }
}

extension WorkReaderTests {
    func testUnsupportedItemsDoNotHideValidWorkOrLaunchPrompts() throws {
        let current = try item()
        let older = root.appendingPathComponent("older/sample")
        try put(older, "manifest.json", #"{"runner_file":"runner.md","state_file":"state.md","task_file":"task.md"}"#)
        let future = try item("future")
        try put(future, "SKILL.md", "---\nmetadata:\n  format: work/v2\n  kind: task\n---\nRun.")
        try put(root.appendingPathComponent("workflows/tool"), "SKILL.md",
                "---\nname: tool\ndescription: Ordinary skill\n---\nHello")
        try put(root.appendingPathComponent("website"), "manifest.json", #"{"name":"unrelated"}"#)
        let records = Discovery.scan([root, current, older])
        XCTAssertEqual(records.count, 3)
        XCTAssertEqual(records.filter { $0.runPrompt != nil }.map(\.id), [current.path])
        for record in records where record.id != current.path {
            XCTAssertTrue(record.diagnostics.contains { $0.contains("work/v1") })
            XCTAssertNil(record.statusPrompt)
            XCTAssertNil(record.runPromptTitle)
            XCTAssertNil(record.dueState())
            XCTAssertNil(record.kind)
        }
    }

    func testFreshStateAfterAtomicReplacementAndRecovery() throws {
        let folder = try item()
        let before = Discovery.scan([root])
        try put(folder, "STATE.md", "---\nstatus: [\n---\n# State")
        let failure = try XCTUnwrap(PackageReader.read(folder))
        let stale = SnapshotMerge.merge(previous: before, fresh: [failure], affected: [failure.id])
        XCTAssertEqual(stale.first?.stale, true)
        XCTAssertNil(stale.first?.runPrompt)
        try put(folder, "STATE.md", "---\r\nstatus: completed\r\n---\r\n# State\r\nDone")
        let recovered = SnapshotMerge.merge(previous: stale, fresh: Discovery.scan([root]))
        XCTAssertEqual(recovered.first?.status, "completed")
        XCTAssertEqual(recovered.first?.stale, false)
        XCTAssertEqual(recovered.first?.summary, "Done")
        try FileManager.default.removeItem(at: folder)
        XCTAssertTrue(Discovery.scan([root]).isEmpty)
    }

    func testBadTimestampCannotProduceOverdue() throws {
        let folder = try item(metadata: weekly, state: """
        status: active
        next_action: Continue
        cadence_started_at: "2026-01-01T00:00:00Z"
        last_completed_at: "2026-12-16T09:00:00+01:99"
        """)
        let record = try XCTUnwrap(PackageReader.read(folder))
        XCTAssertEqual(record.status, "active")
        XCTAssertTrue(record.diagnostics.contains { $0.contains("last_completed_at") })
        XCTAssertNil(record.dueState(now: date("2026-12-16T16:00:00Z")))
    }

    func testMissingDefinitionAndConflictingCase() throws {
        let folder = try item()
        try FileManager.default.removeItem(at: folder.appendingPathComponent("SKILL.md"))
        XCTAssertFalse(try XCTUnwrap(Discovery.scan([root]).first).diagnostics.isEmpty)
        _ = try item()
        // Simulate a case-sensitive checkout even when the test disk folds case.
        let names: Set<String> = ["SKILL.md", "state.md", "STATE.md", "MEMORY.md"]
        XCTAssertTrue(try XCTUnwrap(PackageReader.read(folder, names: names)).diagnostics.contains { $0.contains("case") })
    }
}

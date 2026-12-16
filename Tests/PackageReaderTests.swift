import Foundation
import XCTest
@testable import Dashi

extension WorkReaderTests {
    func testStatusRankAndWorkflowPrompts() throws {
        let statuses = ["blocked", "active", "paused", "ready", "completed", "abandoned"]
        for (index, status) in statuses.enumerated() {
            let closed = ["completed", "abandoned"].contains(status)
            var state = "status: \(status)"
            if !closed { state += "\nnext_action: Review" }
            if status == "blocked" { state += "\nblockers: [Access]" }
            let record = try XCTUnwrap(PackageReader.read(try item(status, state: state)))
            XCTAssertEqual(record.statusRank, index + 1)
            XCTAssertNotNil(record.statusPrompt)
            XCTAssertEqual(record.runPrompt == nil, closed)
            if !closed {
                XCTAssertEqual(record.runPromptTitle, status == "ready" ? "Copy Start Prompt" : "Copy Resume Prompt")
            }
        }
    }

    func testInvalidStateDoesNotFallBackToMarkdown() throws {
        let folder = try item()
        for state in ["Status: active", "---\nstatus: draft\nnext_action: Start\n---\n# State",
                      "---\nstatus: active\nstatus: completed\n---\n# State"] {
            try put(folder, "STATE.md", state + "\n## Next action\nRun")
            let record = try XCTUnwrap(PackageReader.read(folder))
            XCTAssertTrue(record.hasIssues)
            XCTAssertEqual(record.statusRank, 0)
            XCTAssertNil(record.runPrompt)
        }
    }

    func testClosedSummarySkipsCommentsFencesAndDuplicateSections() throws {
        let doc = StateDocument("# State\n<!--\n## False\n-->\n## Verified progress\n```swift\n## Not a section\n```\nActual text\n## Other\nOne\n## Other\nTwo")
        XCTAssertEqual(doc.sections.count, 3)
        XCTAssertTrue(try XCTUnwrap(doc.section("Verified progress")).contains("Not a section"))
        XCTAssertNil(doc.section("Other"))
    }

    func testNestedDiscoveryOverlapAndDuplicateIDs() throws {
        let first = try item("one/sample")
        let second = try item("two/sample")
        for excluded in [".hidden", "archive", "archives", "build", "node_modules", "DerivedData"] {
            _ = try item("\(excluded)/sample")
        }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("alias"),
                                                   withDestinationURL: first.deletingLastPathComponent())
        let items = Discovery.scan([root, first])
        XCTAssertTrue(items.allSatisfy { $0.diagnostics.isEmpty })
        XCTAssertEqual(Set(items.map(\.id)), Set([first.path, second.path]))
    }

    func testPartialRefreshKeepsOtherItems() throws {
        let first = try item("first")
        _ = try item("second")
        let previous = Discovery.scan([root])
        try put(first, "STATE.md", "---\nstatus: completed\n---\nDone")
        let updated = try XCTUnwrap(PackageReader.read(first))
        let merged = SnapshotMerge.merge(previous: previous, fresh: [updated], affected: [first.path])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged.first { $0.id == first.path }?.status, "completed")
        XCTAssertEqual(merged.first { $0.packageID == "second" }?.status, "ready")
    }

    func testMissingStatePreservesStaleSnapshotUntilRecovery() throws {
        let folder = try item()
        let previous = Discovery.scan([root])
        try FileManager.default.removeItem(at: folder.appendingPathComponent("STATE.md"))
        let stale = SnapshotMerge.merge(previous: previous, fresh: Discovery.scan([root]))
        XCTAssertEqual(stale.first?.summary, "Review the draft.")
        XCTAssertEqual(stale.first?.stale, true)
        XCTAssertNil(stale.first?.runPrompt)
        try put(folder, "STATE.md", "---\nstatus: completed\n---\nDone")
        let recovered = SnapshotMerge.merge(previous: stale, fresh: Discovery.scan([root]))
        XCTAssertEqual(recovered.first?.status, "completed")
        XCTAssertEqual(recovered.first?.stale, false)
    }

    func testAllManifestProfilesAreIssuesWithoutReadingBindings() throws {
        for key in ["workflow_file", "prompt_file", "task_file", "conversation_file", "opportunity_file"] {
            let folder = root.appendingPathComponent(key)
            try put(folder, "manifest.json", "{\"\(key)\":\"../private.md\"}")
            let record = try XCTUnwrap(PackageReader.read(folder))
            XCTAssertTrue(record.diagnostics.contains { $0.contains("Unsupported manifest") })
            XCTAssertNil(record.definitionURL)
            XCTAssertNil(record.stateURL)
            XCTAssertNil(record.runPrompt)
        }
    }

    func testManifestAndUnversionedItemsCannotResumeAfterRefresh() throws {
        let folder = try item("workflows/review")
        let before = Discovery.scan([root])
        XCTAssertNotNil(before.first?.runPrompt)
        try put(folder, "SKILL.md", "---\nname: review\ndescription: Older workflow\n---\nResume.")
        let after = SnapshotMerge.merge(previous: before, fresh: Discovery.scan([root]))
        let stale = try XCTUnwrap(after.first)
        XCTAssertTrue(stale.stale)
        XCTAssertNil(stale.runPrompt)
        XCTAssertNil(stale.statusPrompt)
        try put(folder, "manifest.json", #"{"workflow_file":"workflow.md"}"#)
        let unsupported = try XCTUnwrap(PackageReader.read(folder))
        XCTAssertNil(unsupported.runPrompt)
        XCTAssertNil(unsupported.statusPrompt)
        XCTAssertTrue(unsupported.diagnostics.contains { $0.contains("work/v1") })
    }

    func testMalformedManifestAndUnsafeDefinitionAreVisible() throws {
        let folder = root.appendingPathComponent("old")
        try put(folder, "manifest.json", "{")
        let broken = try XCTUnwrap(PackageReader.read(folder))
        XCTAssertTrue(broken.hasIssues)
        XCTAssertNil(broken.runPrompt)
        let unsafe = try item()
        let definition = unsafe.appendingPathComponent("SKILL.md")
        try FileManager.default.moveItem(at: definition, to: root.appendingPathComponent("outside.md"))
        try FileManager.default.createSymbolicLink(at: definition, withDestinationURL: root.appendingPathComponent("outside.md"))
        let record = try XCTUnwrap(PackageReader.read(unsafe))
        XCTAssertTrue(record.hasIssues)
        XCTAssertNil(record.runPrompt)
        XCTAssertNil(record.statusPrompt)
    }

    func testTimestampOffsetsAndFractionalSeconds() {
        XCTAssertEqual(StateDocument.explicitDate("2026-09-01T10:00:00-04:00"), StateDocument.explicitDate("2026-09-01T14:00:00Z"))
        XCTAssertNotNil(StateDocument.explicitDate("2026-09-01T10:00:00.123Z"))
        XCTAssertNil(StateDocument.explicitDate("September 1, 2026"))
    }

    @MainActor
    func testFileWatcherReceivesAtomicReplacement() async throws {
        let folder = try item()
        let event = expectation(description: "State change delivered")
        event.assertForOverFulfill = false
        let watcher = FolderWatcher()
        watcher.changed = { paths, _ in
            if paths.contains(where: { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path.hasPrefix(folder.resolvingSymlinksInPath().path) }) { event.fulfill() }
        }
        watcher.start([root.path])
        defer { watcher.stop() }
        try put(folder, "STATE.md", "---\nstatus: completed\n---\nDone")
        await fulfillment(of: [event], timeout: 2)
    }
}

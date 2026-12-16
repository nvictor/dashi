import Foundation
import Yams

/// Calendar periods use the time zone declared by the work item.
struct WorkCadence: Sendable {
    let period: Calendar.Component
    let zone: TimeZone
    let start: Date
    let resumed: Date?
    let event: Date?
    var basis = "completion"

    var frequencyLabel: String {
        switch period { case .day: "Daily"; case .month: "Monthly"; default: "Weekly" }
    }

    func state(at now: Date) -> DueState? {
        let anchor = resumed ?? start
        guard now >= anchor else { return nil }
        let calendar = calendar
        guard let current = calendar.dateInterval(of: period, for: now),
              let initial = calendar.dateInterval(of: period, for: anchor) else { return nil }
        // A completion before a same-period pause still counts.
        if let event, event >= start, event >= current.start, event <= now { return .met }
        let firstFullStart = anchor == initial.start ? anchor : initial.end
        guard firstFullStart < current.start,
              let prior = calendar.date(byAdding: period, value: -1, to: current.start) else { return .due }
        if let event, event >= prior, event < current.start { return .due }
        return .overdue
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.firstWeekday = 2
        return calendar
    }

    func currentPeriod(at now: Date) -> DateInterval? { calendar.dateInterval(of: period, for: now) }

    /// End of the first full period that passed without a completion.
    func overdueSince(now: Date) -> Date? {
        guard state(at: now) == .overdue else { return nil }
        let calendar = calendar, anchor = resumed ?? start
        guard let initial = calendar.dateInterval(of: period, for: anchor) else { return nil }
        var missed = anchor == initial.start ? anchor : initial.end
        if let event, event >= start, let last = calendar.dateInterval(of: period, for: event) { missed = max(missed, last.end) }
        return calendar.dateInterval(of: period, for: missed)?.end
    }

    /// Deadlines read in the item's own time zone, like the due state itself.
    func deadlineLabel(at now: Date, short: Bool = false) -> String? {
        var style = Date.FormatStyle.dateTime
        style.timeZone = zone
        func day(_ date: Date) -> String {
            date.formatted(abs(date.timeIntervalSince(now)) < 7 * 86_400 ? style.weekday(short ? .abbreviated : .wide) : style.month(.abbreviated).day())
        }
        switch state(at: now) {
        case .overdue: return overdueSince(now: now).map { (short ? "Late since " : "Overdue since ") + day($0) }
        case .due:
            guard let end = currentPeriod(at: now)?.end else { return nil }
            let last = end.addingTimeInterval(-1)
            return calendar.isDate(last, inSameDayAs: now) ? "Due today" : "Due " + day(last)
        default: return nil
        }
    }
}

private extension Node {
    var field: String? {
        guard tag.rawValue == Tag.Name.str.rawValue, let value = scalar?.string,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }
}

private struct MarkdownFile {
    let fields: Node
    let body: String

    init(_ content: String, name: String) throws {
        let lines = content.trimmingPrefix("\u{FEFF}").replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        // An indented --- may be a line in a YAML block scalar.
        func delimiter(_ line: String) -> Bool { line.hasPrefix("---") && line.dropFirst(3).allSatisfy(\.isWhitespace) }
        guard let first = lines.first, delimiter(first),
              let end = lines.indices.dropFirst().first(where: { delimiter(lines[$0]) }) else {
            throw PackageReader.ReadError("\(name) needs YAML frontmatter between --- lines.")
        }
        let header = lines[1..<end].joined(separator: "\n")
        guard let root = try? Yams.compose(yaml: header), root.mapping != nil else {
            throw PackageReader.ReadError("Check YAML syntax and duplicate fields in \(name).")
        }
        fields = root
        body = lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum PackageReader {
    struct ReadError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    private static func workFile(_ name: String, in folder: URL) throws -> URL {
        let file = folder.appendingPathComponent(name).resolvingSymlinksInPath()
        guard file.path.hasPrefix(folder.resolvingSymlinksInPath().path + "/"),
              try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ReadError("Missing or unsafe \(name).")
        }
        return file
    }

    // Identify retired packages for diagnostics only. Never follow a manifest's paths.
    private static func checkManifest(in folder: URL) throws {
        let data = try Data(contentsOf: workFile("manifest.json", in: folder))
        guard let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ReadError("Cannot read manifest.json. Dashi requires work/v1.")
        }
        let markers = ["workflow_file", "prompt_file", "task_file", "conversation_file", "opportunity_file", "runner_file"]
        if markers.contains(where: { fields[$0] != nil }) {
            throw ReadError("Unsupported manifest package. Convert this folder to work/v1.")
        }
    }

    private static let supportingDirectories = ["artifacts", "references", "assets", "scripts", "deployments"]

    /// Lists file names only. Never opens the files or follows symbolic links.
    static func supportingFiles(in folder: URL, limit: Int = 200) -> (files: [SupportingFile], more: Bool) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        var files: [SupportingFile] = []
        var more = false
        for directory in supportingDirectories {
            let root = folder.appendingPathComponent(directory)
            guard let values = try? root.resourceValues(forKeys: keys), values.isDirectory == true, values.isSymbolicLink != true,
                  let found = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                                                             options: [.skipsHiddenFiles, .skipsPackageDescendants, .producesRelativePathURLs]) else { continue }
            for case let url as URL in found {
                guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true, values.isSymbolicLink != true else { continue }
                guard files.count < limit else { more = true; break }
                files.append(.init(url: url.absoluteURL, path: directory + "/" + url.relativePath))
            }
        }
        return (files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }, more)
    }

    /// Full discovery and individual refreshes use the same work/v1 checks.
    static func read(_ folder: URL, names supplied: Set<String>? = nil) -> DashboardItem? {
        let id = folder.lastPathComponent
        var item = DashboardItem(folder: folder, packageID: id, name: id)
        do {
            let names = try supplied ?? Set(FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix(".") })
            let lower = Set(names.map { $0.lowercased() })
            let workflowRoot = folder.deletingLastPathComponent().lastPathComponent.lowercased() == "workflows"
            let workflowFiles = workflowRoot && !lower.isDisjoint(with: ["state.md", "memory.md", "workflow.md"])
            let continuity = lower.isSuperset(of: ["state.md", "memory.md"])
            let manifest = names.contains("manifest.json")
            if manifest { try checkManifest(in: folder) }
            guard lower.contains("skill.md") else {
                guard workflowFiles || continuity else { return nil }
                throw ReadError("Missing SKILL.md. Dashi requires work/v1.")
            }

            func core(_ name: String) throws -> URL {
                let matches = names.filter { $0.lowercased() == name.lowercased() }
                guard matches.count == 1, matches.first == name else {
                    throw ReadError("Expected one \(name). Check filename case and duplicates.")
                }
                return try workFile(name, in: folder)
            }

            let definition = try core("SKILL.md")
            let skill = try String(contentsOf: definition, encoding: .utf8)
            let header = try? MarkdownFile(skill, name: "SKILL.md")
            let metadata = header?.fields["metadata"]
            let version = metadata?["format"]?.field
            let marked = version?.hasPrefix("work/") == true || (header == nil && skill.contains("work/v"))
            // Ordinary agent skills can share a search root with work items.
            guard marked || workflowFiles || (continuity && metadata?["kind"] != nil) else { return nil }
            guard !manifest else { throw ReadError("Conflicting manifest.json and SKILL.md work item.") }
            guard let header else { throw ReadError("Check SKILL.md frontmatter and duplicate keys.") }
            guard let version else { throw ReadError("Missing metadata.format in SKILL.md. Convert this item to work/v1.") }
            guard version == "work/v1", let metadata else { throw ReadError("Unsupported metadata.format in SKILL.md. Dashi requires work/v1.") }
            item.definitionURL = definition
            item.kind = PackageKind.allCases.first { $0.rawValue.lowercased() == metadata["kind"]?.field }
            guard item.kind != nil else { throw ReadError("Missing or invalid metadata.kind in SKILL.md.") }
            item.name = metadata["title"]?.field ?? id
            if header.fields["name"]?.field != id { item.diagnostics.append("SKILL.md name must match \(id).") }
            item.purpose = header.fields["description"]?.field
            if item.purpose == nil || header.body.isEmpty {
                item.diagnostics.append("SKILL.md needs a description and Markdown instructions.")
            }
            if metadata.mapping?.contains(where: { $0.value.tag.rawValue != Tag.Name.str.rawValue }) == true {
                item.diagnostics.append("SKILL.md metadata values must be strings.")
            }
            let allowed = Set(supportingDirectories)
            let extras = names.subtracting(["SKILL.md", "STATE.md", "MEMORY.md"]).filter { name in
                guard allowed.contains(name) else { return true }
                let url = folder.appendingPathComponent(name)
                return (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true
            }
            if !extras.isEmpty { item.diagnostics.append("Unexpected root entries: " + extras.sorted().joined(separator: ", ")) }
            (item.supportingFiles, item.hasMoreSupportingFiles) = supportingFiles(in: folder)

            let state = try core("STATE.md")
            item.stateURL = state
            _ = try core("MEMORY.md")
            item.modified = try state.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let content = try String(contentsOf: state, encoding: .utf8)
            item.readState(try MarkdownFile(content, name: "STATE.md"), metadata: metadata)
        } catch {
            item.diagnostics.append(error.localizedDescription)
        }
        return item
    }
}

private extension DashboardItem {
    mutating func readState(_ doc: MarkdownFile, metadata: Node) {
        let fields = doc.fields
        let markdown = StateDocument(doc.body)
        sections = markdown.sections
        stateIntro = markdown.preamble.components(separatedBy: .newlines).filter { !$0.hasPrefix("# ") }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if doc.body.isEmpty { diagnostics.append("STATE.md needs a Markdown body.") }
        if let value = fields["status"]?.field,
           ["ready", "active", "paused", "blocked", "completed", "abandoned"].contains(value) {
            status = value
        } else {
            diagnostics.append("Missing or invalid STATE.md status.")
        }
        if isClosed {
            if fields["next_action"] != nil || fields["blockers"] != nil {
                diagnostics.append("Omit next_action and blockers for closed work.")
            }
            summary = markdown.section("Verified progress") ?? stateIntro
        } else if let next = fields["next_action"]?.field {
            summary = next
        } else {
            diagnostics.append("Supply a nonempty next_action.")
        }
        if let list = fields["blockers"]?.sequence, !list.isEmpty, list.allSatisfy({ $0.field != nil }) {
            blockers = list.compactMap(\.field)
        } else if fields["blockers"] != nil || status == "blocked" {
            diagnostics.append("Supply a nonempty list of blockers.")
        }
        attentionReason = fields["attention"]?.field
        if fields["attention"] != nil && attentionReason == nil {
            diagnostics.append("Supply a current attention request or omit it.")
        }
        archivedAt = timestamp(fields["archived_at"], "archived_at")
        lastCompleted = timestamp(fields["last_completed_at"], "last_completed_at")
        lastSuccess = timestamp(fields["last_success_at"], "last_success_at")
        if let run = fields["last_run"] {
            lastRun = timestamp(run["at"], "last_run.at", required: true)
            if let result = run["outcome"]?.field, ["success", "no-op", "partial", "blocked", "failed"].contains(result) {
                outcome = result
                if ["success", "no-op"].contains(result), lastRun != lastSuccess {
                    diagnostics.append("last_success_at must match the successful last_run.at.")
                }
            } else { diagnostics.append("Missing or invalid last_run.outcome.") }
            if let lastRun, let lastSuccess, lastSuccess > lastRun {
                diagnostics.append("last_success_at cannot follow last_run.at.")
            }
        } else if lastSuccess != nil {
            diagnostics.append("Missing last_run for recorded success.")
        }
        lastEvent = [lastCompleted, lastRun].compactMap { $0 }.max()
        readCadence(metadata, fields)
    }

    mutating func timestamp(_ node: Node?, _ label: String, required: Bool = false) -> Date? {
        guard let node else {
            if required { diagnostics.append("Missing \(label).") }
            return nil
        }
        if let value = node.scalar?.string,
           value.range(of: #"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$"#,
                       options: .regularExpression) != nil, let date = StateDocument.explicitDate(value) {
            return date
        }
        diagnostics.append("Check \(label). Use an ISO 8601 timestamp with an offset.")
        return nil
    }

    mutating func readCadence(_ metadata: Node, _ fields: Node) {
        cadenceConfigured = ["cadence_frequency", "cadence_basis", "cadence_timezone"].contains { metadata[$0] != nil }
            || ["cadence_started_at", "cadence_resumed_at"].contains { fields[$0] != nil }
        guard ["cadence_frequency", "cadence_basis", "cadence_timezone"].contains(where: { metadata[$0] != nil }) else {
            if fields["cadence_started_at"] != nil || fields["cadence_resumed_at"] != nil {
                diagnostics.append("Cadence timestamps require a cadence definition.")
            }
            return
        }
        let periods: [String: Calendar.Component] = ["daily": .day, "weekly": .weekOfYear, "monthly": .month]
        guard let frequency = metadata["cadence_frequency"]?.field, let period = periods[frequency],
              let basis = metadata["cadence_basis"]?.field, ["completion", "success"].contains(basis),
              let name = metadata["cadence_timezone"]?.field, let zone = TimeZone(identifier: name) else {
            diagnostics.append("Check cadence_frequency, cadence_basis and cadence_timezone in SKILL.md.")
            return
        }
        guard let start = timestamp(fields["cadence_started_at"], "cadence_started_at", required: true) else { return }
        let resumed = timestamp(fields["cadence_resumed_at"], "cadence_resumed_at")
        if let resumed, resumed < start {
            diagnostics.append("cadence_resumed_at precedes activation.")
            return
        }
        cadence = WorkCadence(period: period, zone: zone, start: start, resumed: resumed,
                              event: basis == "success" ? lastSuccess : lastCompleted, basis: basis)
    }
}

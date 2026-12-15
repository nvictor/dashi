import Foundation

enum PackageKind: String, CaseIterable, Codable, Sendable {
    case workflow = "Workflow", coach = "Coach", task = "Task", conversation = "Conversation", opportunity = "Opportunity"
    var pluralName: String { switch self { case .coach: "Coaches"; case .opportunity: "Opportunities"; default: rawValue + "s" } }
}

enum DueState: Int, Sendable {
    case overdue, due, met

    var label: String {
        switch self {
        case .overdue: "Overdue"
        case .due: "Due"
        case .met: "Met"
        }
    }
}

struct StateSection: Identifiable, Sendable {
    var id: Int
    var title: String
    var body: String
}
struct DashboardItem: Identifiable, Sendable {
    var id: String { folder.path }
    var folder: URL
    var packageID: String
    var name: String
    var kind: PackageKind?
    var status = "Unavailable"
    var summary = "Unavailable"
    var sections: [StateSection] = []
    var diagnostics: [String] = []
    var attentionReason: String?
    var modified: Date?
    var stateURL: URL?
    var definitionURL: URL?
    var blockers: [String] = []
    var archivedAt: Date?
    var lastRun: Date?
    var outcome: String?
    var lastSuccess: Date?
    var lastCompleted: Date?
    var cadence: WorkCadence?
    var lastEvent: Date?
    var stale = false
    var typeName: String { kind?.rawValue ?? "Issue" }
    var modifiedSort: Date { modified ?? .distantPast }
    var isArchived: Bool { archivedAt != nil }
    func dueRank(now: Date) -> Int {
        dueState(now: now)?.rawValue ?? 3
    }
    var attention: Bool { attentionReason != nil || !diagnostics.isEmpty }
    func dueState(now: Date = .now) -> DueState? {
        guard !stale, diagnostics.isEmpty, ["ready", "active", "blocked"].contains(status) else { return nil }
        return cadence?.state(at: now)
    }

    private var workFiles: String {
        "Read SKILL.md, STATE.md and MEMORY.md in \"\(folder.path)\"."
    }

    var runPromptTitle: String? {
        guard !stale, diagnostics.isEmpty, ["ready", "active", "paused", "blocked"].contains(status) else { return nil }
        return switch kind {
        case .coach: "Copy Coaching Prompt"
        case .task: "Copy Run Prompt"
        case .workflow: status == "ready" ? "Copy Start Prompt" : "Copy Resume Prompt"
        case .conversation: "Copy Resume Prompt"
        case .opportunity: "Copy Evaluation Prompt"
        case nil: nil
        }
    }
    var runPrompt: String? {
        guard runPromptTitle != nil, let kind else { return nil }
        let action = switch kind {
        case .workflow: status == "ready" ? "Start the workflow." : "Resume the workflow at its next action."
        case .coach: "Resume the coaching session, preserving unfinished practice."
        case .conversation: "Resume the conversation for one turn."
        case .opportunity: "Evaluate the opportunity. Do not start implementation."
        case .task: "Perform one bounded task run. Leave scheduling unchanged."
        }
        return "\(workFiles) Follow SKILL.md and respect its review gates. \(action)"
    }

    var statusPrompt: String? {
        guard !stale, diagnostics.isEmpty, kind != nil else { return nil }
        return "This is read-only: do not run or resume anything and do not modify any file. \(workFiles) Report current status, next action, blockers and any missing information."
    }

    /// Sort order for the "Status" card ordering: most urgent first, terminal and unknown last.
    var statusRank: Int {
        if !diagnostics.isEmpty { return 0 }
        switch status {
        case "blocked": return 1
        case "active": return 2
        case "paused": return 3
        case "ready": return 4
        case "completed": return 5
        case "abandoned": return 6
        default: return 7
        }
    }
}
struct StateDocument {
    var preamble: String
    var sections: [StateSection]
    init(_ text: String) {
        let clean = text.replacingOccurrences(of: "(?s)<!--.*?-->", with: "", options: .regularExpression)
        var title: String?; var lines: [String] = []; var result: [StateSection] = []; var intro = ""
        var fence: Character?; var fenceCount = 0
        for line in clean.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let first = trimmed.first
            let count = trimmed.prefix { $0 == first }.count
            if let marker = fence {
                lines.append(line)
                if first == marker && count >= fenceCount && trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty { fence = nil }
                continue
            }
            if (first == "`" || first == "~") && count >= 3 { fence = first; fenceCount = count; lines.append(line); continue }
            if trimmed.hasPrefix("## ") {
                let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if let title { result.append(.init(id: result.count, title: title, body: body)) } else { intro = body }
                title = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces); lines = []
            } else { lines.append(line) }
        }
        let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if let title { result.append(.init(id: result.count, title: title, body: body)) } else { intro = body }
        preamble = intro; sections = result
    }
    func section(_ title: String) -> String? {
        let matches = sections.filter { $0.title.lowercased() == title.lowercased() }
        return matches.count == 1 ? matches.first?.body : nil
    }
    static func explicitDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: value)
    }
}

struct Discovery {
    static func scan(_ roots: [URL]) -> [DashboardItem] {
        var items: [String: DashboardItem] = [:]
        var visited: Set<String> = []
        let fm = FileManager.default
        func visit(_ folder: URL) {
            let root = folder.standardizedFileURL.resolvingSymlinksInPath()
            guard visited.insert(root.path).inserted else { return }
            do {
                let children = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey], options: [.skipsHiddenFiles])
                if let item = PackageReader.read(root, names: Set(children.map(\.lastPathComponent))) {
                    items[item.id] = item
                    // Supporting data may include templates or copied packages.
                    return
                }
                for child in children {
                    let values = try child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
                    if values.isDirectory == true && values.isSymbolicLink != true && values.isPackage != true && !["node_modules", "build", "DerivedData", "archive", "archives"].contains(child.lastPathComponent) { visit(child) }
                }
            } catch {
                var issue = DashboardItem(folder: root, packageID: root.lastPathComponent, name: root.lastPathComponent)
                issue.diagnostics = ["Cannot read folder: \(error.localizedDescription)"]
                items[issue.id] = issue
            }
        }
        for root in roots { visit(root) }
        return Array(items.values)
    }
}

/// Keeps readable state visible when a later read fails, without hiding the failure.
struct SnapshotMerge {
    static func merge(previous: [DashboardItem], fresh: [DashboardItem], affected: [String]? = nil) -> [DashboardItem] {
        var result = fresh
        if let affected { result += previous.filter { !affected.contains($0.id) } }
        for index in result.indices where !result[index].diagnostics.isEmpty {
            let failure = result[index]
            if failure.status == "Unavailable",
               var old = previous.first(where: { $0.id == failure.id && $0.status != "Unavailable" && ($0.diagnostics.isEmpty || $0.stale) }) {
                old.diagnostics = failure.diagnostics; old.stale = true; result[index] = old
            }
            for var old in previous where old.id.hasPrefix(failure.id + "/") && !result.contains(where: { $0.id == old.id }) {
                old.diagnostics = failure.diagnostics; old.stale = true; result.append(old)
            }
        }
        return result
    }
}

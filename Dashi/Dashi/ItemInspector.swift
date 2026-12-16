import SwiftUI

struct ItemInspector: View {
    let item: DashboardItem
    let now: Date
    let close: () -> Void
    @State private var copies = 0
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        ItemBadge(item: item, now: now, size: 34)
                        Text(item.name).appFont(.title3, weight: .semibold).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button("Close Details", systemImage: "xmark", action: close)
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).help("Close details")
                    }
                    Text(item.metadataLine(now: now)).foregroundStyle(.secondary).padding(.top, 2)
                }
                if item.hasIssues {
                    field("Issues") {
                        if item.stale { Text("Showing the last readable state.") }
                        ForEach(item.diagnostics, id: \.self) { Text($0) }
                    }
                }
                action
                if let purpose = item.purpose { Text(purpose) }
                if !item.blockers.isEmpty {
                    field("Blockers") { ForEach(item.blockers, id: \.self) { Text($0) } }
                }
                details
                stateSections
                files
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .accessibilityLabel("Details for \(item.name)")
        .onExitCommand(perform: close)
    }

    @ViewBuilder private var action: some View {
        if let lead = item.attentionReason ?? item.nextAction {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.needsAttention ? "Needs attention" : "Next action").appFont(.caption1, weight: .semibold)
                        .foregroundStyle(item.tint(now: now) ?? .secondary).accessibilityAddTraits(.isHeader)
                    Text(lead).appFont(.headline)
                    if item.needsAttention, let next = item.nextAction { Text("Then: " + next).appFont(.callout).foregroundStyle(.secondary) }
                }
                if let prompt = item.prompts.first {
                    Button {
                        prompt.copy()
                        copies += 1
                    } label: {
                        Label(copied ? "Copied" : prompt.title, systemImage: copied ? "checkmark" : "doc.on.doc")
                            .appFont(.body).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                        .task(id: copies) {
                            guard copies > 0 else { return }
                            copied = true
                            try? await Task.sleep(for: .seconds(1.5))
                            if !Task.isCancelled { copied = false }
                        }
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background((item.tint(now: now) ?? .secondary).opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func field(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).appFont(.caption1, weight: .semibold).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private var cadenceText: String? {
        guard let cadence = item.cadence else { return item.cadenceConfigured ? "Unavailable, see issues" : nil }
        let state: String? = if let due = item.dueState(now: now) { due.label }
            else if item.status == "paused" { "Suspended" }
            else if item.isClosed { "Stopped" } else { nil }
        return ["\(cadence.frequencyLabel) \(cadence.basis)", state].compactMap { $0 }.joined(separator: " · ")
    }

    private var rows: [(label: String, value: String)] {
        func date(_ value: Date?) -> String? { value?.formatted(date: .abbreviated, time: .shortened) }
        let run = date(item.lastRun)
        let all: [(String, String?)] = [
            ("Status", item.status == "Unavailable" ? nil : item.status.capitalized),
            ("Cadence", cadenceText),
            ("Time zone", item.cadence?.zone.identifier),
            ("Last run", run),
            ("Outcome", item.outcome?.capitalized),
            ("Last success", item.lastSuccess == item.lastRun ? nil : date(item.lastSuccess)),
            ("Last completed", date(item.lastCompleted)),
            ("Archived", date(item.archivedAt)),
            ("State updated", date(item.modified)),
        ]
        return all.compactMap { label, value in value.map { (label, $0) } }
    }

    private var details: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 5) {
            ForEach(rows, id: \.label) { row in
                GridRow {
                    Text(row.label).foregroundStyle(.secondary)
                    Text(row.value)
                }.accessibilityElement(children: .combine)
            }
        }.appFont(.callout)
    }

    private static let openSections = ["current checkpoint", "verified progress"]
    @ViewBuilder private var stateSections: some View {
        let sections = item.sections.filter { !$0.body.isEmpty }
        let primary = Self.openSections.flatMap { title in sections.filter { $0.title.lowercased() == title } }
        let rest = sections.filter { !Self.openSections.contains($0.title.lowercased()) }
        if !item.stateIntro.isEmpty { field("State") { MarkdownLines(text: item.stateIntro) } }
        ForEach(primary) { section in field(section.title) { MarkdownLines(text: section.body) } }
        if !rest.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rest) { section in Disclosure(title: section.title) { MarkdownLines(text: section.body) } }
            }
        }
    }

    @ViewBuilder private var files: some View {
        if !item.supportingFiles.isEmpty {
            let groups = Dictionary(grouping: item.supportingFiles, by: \.directory).sorted { $0.key < $1.key }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(groups, id: \.key) { directory, files in
                    Disclosure(title: "\(directory.capitalized) (\(files.count))") {
                        ForEach(files) { file in
                            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                                Text(file.path.dropFirst(directory.count + 1)).lineLimit(1).truncationMode(.middle)
                            }
                            .buttonStyle(.link).help("Reveal \(file.path) in Finder")
                        }
                    }
                }
                if item.hasMoreSupportingFiles {
                    Text("More files are in the folder.").appFont(.caption1).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct Disclosure<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @State private var expanded = false
    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 4) { content }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
        } label: {
            Text(title).appFont(.callout, weight: .medium).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .onTapGesture { expanded.toggle() }
        }
    }
}

/// Light rendering for state notes: inline styles, headings and list bullets.
private struct MarkdownLines: View {
    let text: String
    private var rendered: AttributedString {
        var result = AttributedString()
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let heading = trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression)
            var source = heading.map { String(trimmed[$0.upperBound...]) } ?? line
            if let bullet = source.range(of: #"^\s*[-*+]\s+"#, options: .regularExpression) {
                source.replaceSubrange(bullet, with: String(repeating: " ", count: source.prefix { $0 == " " }.count) + "• ")
            }
            var styled = (try? AttributedString(markdown: source, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(source)
            if heading != nil { styled.inlinePresentationIntent = .stronglyEmphasized }
            result += AttributedString(index == 0 ? "" : "\n") + styled
        }
        return result
    }
    var body: some View { Text(rendered).appFont(.callout) }
}

import SwiftUI
import Combine
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var store: DashboardStore
    @State private var filter: String? = "all"
    @State private var search = ""
    @State private var ordering = CardOrder.recent
    @State private var now = Date.now

    private enum CardOrder: String, CaseIterable {
        case recent = "Most recent", status = "Status", due = "Due"
    }
    private var visible: [DashboardItem] {
        store.items.filter { item in
            guard item.isArchived == (filter == "archived") else { return false }
            let matches: Bool
            if let kind = PackageKind.allCases.first(where: { $0.rawValue == filter }) { matches = item.kind == kind }
            else if let source = store.sources.first(where: { $0.id.uuidString == filter }) { matches = item.id == source.path || item.id.hasPrefix(source.path + "/") }
            else { matches = true }
            return matches && (search.isEmpty || "\(item.name) \(item.packageID)".localizedCaseInsensitiveContains(search))
        }.sorted { lhs, rhs in
            if ordering == .due {
                let left = lhs.dueRank(now: now), right = rhs.dueRank(now: now)
                if left != right { return left < right }
            }
            if ordering == .status {
                if lhs.statusRank != rhs.statusRank { return lhs.statusRank < rhs.statusRank }
                if lhs.attention != rhs.attention { return lhs.attention }
            }
            let left = lhs.lastEvent ?? lhs.modifiedSort
            let right = rhs.lastEvent ?? rhs.modifiedSort
            if left != right { return left > right }
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }
    }
    private func badgeCount(for kind: PackageKind) -> Int {
        let items = store.items.filter { $0.kind == kind && !$0.isArchived }
        guard kind == .coach else { return items.count }
        let overdue = items.filter { $0.dueState(now: now) == .overdue }.count
        return overdue > 0 ? overdue : items.count
    }
    var body: some View {
        NavigationSplitView {
            List(selection: $filter) {
                Label("Overview", systemImage: "square.grid.2x2").tag("all")
                if filter == "archived" || store.items.contains(where: { $0.isArchived }) {
                    Label("Archived", systemImage: "archivebox").tag("archived")
                }
                Section("Types") {
                    ForEach(PackageKind.allCases, id: \.self) { kind in
                        Label(kind.pluralName, systemImage: kind.symbol)
                            .badge(badgeCount(for: kind))
                            .tag(kind.rawValue)
                    }
                }
                Section("Sources") {
                    ForEach(store.sources) { source in
                        Label(URL(fileURLWithPath: source.path).lastPathComponent, systemImage: source.problem == nil ? "folder" : "folder.badge.questionmark")
                            .help(source.path).tag(source.id.uuidString)
                            .contextMenu {
                                Button("Reconnect…") { store.chooseFolder(replacing: source.id) }
                                Button("Remove Source", role: .destructive) { store.remove(source.id) }
                            }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 200)
        } detail: {
            Group {
                if store.sources.isEmpty {
                    ContentUnavailableView {
                        Label("Your personal dashboard", systemImage: "rectangle.3.group")
                    } description: { Text("Drop folders here to see where everything stands.") }
                    actions: { Button("Add Folder…") { store.chooseFolder() } }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            HStack(alignment: .firstTextBaseline) {
                                Spacer()
                                Picker("Sort", selection: $ordering) {
                                    ForEach(CardOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }.pickerStyle(.segmented).fixedSize().labelsHidden().accessibilityLabel("Sort cards")
                            }
                            if visible.isEmpty {
                                ContentUnavailableView("No items found", systemImage: "doc.text.magnifyingglass", description: Text("Try another folder or change your filters."))
                                    .frame(maxWidth: .infinity, minHeight: 250)
                            } else {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 440), spacing: 16)], alignment: .leading, spacing: 16) {
                                    ForEach(visible) { item in StatusCard(item: item, now: now) }
                                }
                            }
                        }.padding(28)
                    }
                    .background(Color(nsColor: .underPageBackgroundColor))
                }
            }
            .navigationTitle("Dashi")
            .searchable(text: $search, prompt: "Find an item")
            .toolbar {
                ToolbarItem { if store.scanning { ProgressView().controlSize(.small) } }
                ToolbarItem { Button("Refresh", systemImage: "arrow.clockwise") { store.refresh() }.keyboardShortcut("r").help("Refresh") }
                ToolbarItem { Button("Add Folder", systemImage: "folder.badge.plus") { store.chooseFolder() }.help("Add source folder") }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in store.add(urls); return !urls.isEmpty }
        .onChange(of: filter) { _, new in if new == PackageKind.coach.rawValue { ordering = .due } }
        .frame(minWidth: 780, minHeight: 520)
        .alert("Dashi", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            now = .now
            store.refresh()
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .onChange(of: store.scanning) { _, scanning in if !scanning { now = .now } }
    }
}

private extension PackageKind {
    var symbol: String {
        switch self { case .workflow: "point.3.connected.trianglepath.dotted"; case .coach: "figure.mind.and.body"; case .task: "checkmark.circle"; case .conversation: "bubble.left.and.bubble.right"; case .opportunity: "lightbulb" }
    }
}

struct StatusCard: View {
    let item: DashboardItem
    let now: Date
    @State private var showIssue = false
    private var statusColor: Color {
        if item.stale || !item.diagnostics.isEmpty { return .orange }
        switch item.status {
        case "blocked": return .orange
        case "completed": return .green
        case "active": return .teal
        default: return .secondary
        }
    }
    private var statusLabel: String {
        if item.stale { return "Stale" }
        if !item.diagnostics.isEmpty && item.status == "Unavailable" { return "Unable to read" }
        return item.status.capitalized
    }
    private var dateLabel: String {
        if item.lastEvent == nil { return "State updated" }
        if item.lastEvent == item.lastRun, let outcome = item.outcome { return "Last run · \(outcome)" }
        return "Last completion"
    }
    private func dueChip(_ due: DueState) -> some View {
        let color: Color = switch due {
        case .overdue: .orange
        case .due: .yellow
        case .met: .green
        }
        return Text(due.label)
            .font(.caption.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .foregroundStyle(color)
            .background(color.opacity(0.12), in: Capsule())
            .help("Calendar target in " + (item.cadence?.zone.identifier ?? ""))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(item.typeName, systemImage: item.kind?.symbol ?? "exclamationmark.circle")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                if !item.diagnostics.isEmpty {
                    Button("Show issues", systemImage: "exclamationmark.triangle.fill") { showIssue = true }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.orange)
                        .help(item.diagnostics.joined(separator: "\n"))
                }
                Menu {
                    if let title = item.runPromptTitle, let prompt = item.runPrompt {
                        Button(title) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(prompt, forType: .string)
                        }
                    }
                    if let prompt = item.statusPrompt {
                        Button("Copy Status Prompt") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(prompt, forType: .string)
                        }
                    }
                    Divider()
                    Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.folder]) }
                    if !item.diagnostics.isEmpty { Button("Show Read Errors…") { showIssue = true } }
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Actions for \(item.name)")
            }
            Text(item.name).font(.headline).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
                .help("\(item.name)\n\(item.folder.path)")
            HStack(spacing: 8) {
                Text(statusLabel).font(.caption.weight(.semibold))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .foregroundStyle(statusColor)
                    .background(statusColor.opacity(0.10), in: Capsule())
                if let detail = item.attentionReason {
                    Label(detail, systemImage: "exclamationmark.circle.fill")
                        .font(.caption).foregroundStyle(.orange).lineLimit(1)
                        .accessibilityLabel("Needs attention: \(detail)").help(detail)
                }
                if let due = item.dueState(now: now) { dueChip(due) }
            }
            if item.summary != "Unavailable" && !item.summary.isEmpty {
                Text(item.summary).font(.callout).lineLimit(3).help(item.summary)
            }
            if !item.blockers.isEmpty {
                Label(item.blockers.joined(separator: " · "), systemImage: "pause.circle")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .help(item.blockers.joined(separator: "\n"))
            }
            Divider()
            HStack {
                Text(dateLabel).foregroundStyle(.secondary)
                Spacer()
                if let date = item.lastEvent ?? item.modified {
                    Text(date, format: .dateTime.month(.abbreviated).day().year())
                        .help("\(dateLabel): \(date.formatted())")
                } else { Text("Not recorded").foregroundStyle(.secondary) }
            }.font(.caption)
            if let outcome = item.outcome, let run = item.lastRun {
                if run != item.lastEvent {
                    Text("Last run: \(outcome) · \(run.formatted())").font(.caption).foregroundStyle(.secondary)
                } else if let completed = item.lastCompleted, completed != run {
                    Text("Last completion: \(completed.formatted())").font(.caption).foregroundStyle(.secondary)
                }
                if let success = item.lastSuccess, success != run {
                    Text("Last success: \(success.formatted())").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.06)) }
        .accessibilityElement(children: .contain)
        .popover(isPresented: $showIssue) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Work item issues").font(.headline)
                if item.stale { Text("Showing the last readable status.") }
                ForEach(item.diagnostics, id: \.self) { Text($0) }
            }.padding().frame(width: 320).textSelection(.enabled)
        }
    }
}
struct SourceSettings: View {
    @EnvironmentObject var store: DashboardStore
    var body: some View {
        VStack(alignment: .leading) {
            Text("Source folders").font(.headline)
            List(store.sources) { source in
                VStack(alignment: .leading) {
                    Text(source.path).textSelection(.enabled)
                    if let problem = source.problem { Text(problem).foregroundStyle(.orange) }
                    HStack { Button("Reconnect…") { store.chooseFolder(replacing: source.id) }; Button("Remove") { store.remove(source.id) } }
                }
            }
            Button("Add Folder…") { store.chooseFolder() }
            Text("Removing a source only removes it from Dashi. Its files remain unchanged.").font(.caption).foregroundStyle(.secondary)
        }.padding().frame(width: 560, height: 340)
    }
}

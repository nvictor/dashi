import Foundation

enum DashboardSelection: Hashable, Sendable {
    case overview, needsAttention, due, inProgress, archived
    case source(UUID)
}

enum CardOrder: String, CaseIterable, Sendable {
    case recent = "Most Recent", status = "Status", due = "Due"
}

struct DashboardSection: Identifiable, Sendable {
    enum Kind: String, Sendable {
        case needsAttention = "Needs Attention", due = "Due", other = "Other Work", finished = "Finished"
        /// The single untitled section of a view that is already one state.
        case results = ""
    }
    var id: Kind { kind }
    let kind: Kind
    let items: [DashboardItem]
    var issueCount: Int { items.filter(\.hasIssues).count }
}

/// Decides which items are shown, in which section and in what order.
struct DashboardQuery {
    var selection = DashboardSelection.overview
    /// Folder of the selected source. Only used with `.source`.
    var sourcePath: String?
    var profile: PackageKind?
    var search = ""
    var ordering = CardOrder.recent
    var now = Date.now

    func sections(of items: [DashboardItem]) -> [DashboardSection] {
        let visible = items.filter(includes).sorted(by: precedes)
        let groups: [(DashboardSection.Kind, [DashboardItem])]
        switch selection {
        case .overview, .source:
            let grouped = Dictionary(grouping: visible, by: section)
            groups = [.needsAttention, .due, .other, .finished].map { ($0, grouped[$0] ?? []) }
        default:
            groups = [(.results, visible)]
        }
        return groups.filter { !$0.1.isEmpty }.map { DashboardSection(kind: $0.0, items: $0.1) }
    }

    func includes(_ item: DashboardItem) -> Bool {
        guard item.isArchived == (selection == .archived) else { return false }
        if let profile, item.kind != profile { return false }
        guard search.isEmpty || "\(item.name) \(item.packageID)".localizedCaseInsensitiveContains(search) else { return false }
        switch selection {
        case .overview, .archived: return true
        case .needsAttention: return item.needsAttention
        case .due: return item.isDue(now: now)
        case .inProgress: return item.isInProgress
        case .source:
            guard let sourcePath else { return false }
            return item.id == sourcePath || item.id.hasPrefix(sourcePath + "/")
        }
    }

    /// First match wins, so grouped views show each item once.
    private func section(for item: DashboardItem) -> DashboardSection.Kind {
        if item.needsAttention { return .needsAttention }
        if item.isDue(now: now) { return .due }
        return item.isFinished ? .finished : .other
    }

    private func precedes(_ lhs: DashboardItem, _ rhs: DashboardItem) -> Bool {
        if ordering == .due {
            let left = lhs.dueRank(now: now), right = rhs.dueRank(now: now)
            if left != right { return left < right }
        }
        if ordering == .status {
            if lhs.statusRank != rhs.statusRank { return lhs.statusRank < rhs.statusRank }
            if lhs.needsAttention != rhs.needsAttention { return lhs.needsAttention }
        }
        let left = lhs.lastEvent ?? lhs.modifiedSort
        let right = rhs.lastEvent ?? rhs.modifiedSort
        if left != right { return left > right }
        let comparison = lhs.name.localizedStandardCompare(rhs.name)
        return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
    }
}

/// Arrow key movement across sections that share one column count.
struct GridNavigation {
    enum Direction { case up, down, left, right }
    var sections: [[String]]
    var columns: Int

    func target(from id: String, _ direction: Direction) -> String? {
        let all = sections.flatMap { $0 }
        guard let index = all.firstIndex(of: id),
              let section = sections.firstIndex(where: { $0.contains(id) }),
              let row = sections[section].firstIndex(of: id) else { return nil }
        let items = sections[section], width = max(columns, 1), column = row % width
        switch direction {
        case .left: return index > 0 ? all[index - 1] : nil
        case .right: return index + 1 < all.count ? all[index + 1] : nil
        case .up:
            if row >= width { return items[row - width] }
            guard let above = sections[..<section].last(where: { !$0.isEmpty }) else { return nil }
            let lastRow = (above.count - 1) / width * width
            return above[min(lastRow + column, above.count - 1)]
        case .down:
            if row / width < (items.count - 1) / width { return items[min(row + width, items.count - 1)] }
            guard let below = sections[(section + 1)...].first(where: { !$0.isEmpty }) else { return nil }
            return below[min(column, below.count - 1)]
        }
    }
}

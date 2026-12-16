import SwiftUI

extension PackageKind {
    var symbol: String {
        switch self {
        case .workflow: "point.topleft.down.to.point.bottomright.curvepath"
        case .coach: "graduationcap"
        case .task: "checklist"
        case .conversation: "bubble.left.and.bubble.right"
        case .opportunity: "lightbulb"
        }
    }
}

extension DashboardItem {
    var lastActivity: Date? { lastEvent ?? modified }
    func tint(now: Date) -> Color? {
        if hasIssues || needsAttention { return .orange }
        switch dueState(now: now) {
        case .overdue: return .red
        case .due: return .accentColor
        default: return nil
        }
    }
    /// State in words, with the deadline when there is one.
    func urgency(now: Date) -> String {
        if !hasIssues, needsAttention { return "Needs attention" }
        guard let due = dueState(now: now) else { return stateLabel(now: now) }
        let label = cadence?.deadlineLabel(at: now) ?? (due == .met ? "Done for now" : due.label)
        return status == "blocked" ? "Blocked · " + label : label
    }
}

extension CopyPrompt {
    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        AccessibilityNotification.Announcement("Prompt copied").post()
    }
}

/// Profile symbol. Recurring work adds a ring showing how much of the period has passed.
struct ItemBadge: View {
    let item: DashboardItem
    let now: Date
    var size: CGFloat = 30
    private var elapsed: Double? {
        guard let due = item.dueState(now: now), let period = item.cadence?.currentPeriod(at: now) else { return nil }
        return due == .due ? now.timeIntervalSince(period.start) / period.duration : 1
    }
    var body: some View {
        let tint = item.tint(now: now)
        ZStack {
            Circle().fill((tint ?? .secondary).opacity(0.14))
            if let elapsed {
                Circle().inset(by: 1).stroke(.quaternary, lineWidth: 2)
                Circle().inset(by: 1).trim(from: 0, to: elapsed)
                    .stroke(tint ?? .secondary, style: .init(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            Image(systemName: item.kind?.symbol ?? "questionmark").font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(tint ?? .secondary)
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

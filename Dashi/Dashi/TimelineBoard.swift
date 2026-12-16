import SwiftUI

/// Maps dates onto the visible days.
struct TimelineScale {
    static let past = 7, future = 7
    let now: Date
    let width: CGFloat
    private var calendar: Calendar { .current }
    var start: Date { calendar.date(byAdding: .day, value: -Self.past, to: calendar.startOfDay(for: now)) ?? now }
    var days: [Date] { (0..<(Self.past + Self.future)).compactMap { calendar.date(byAdding: .day, value: $0, to: start) } }
    var end: Date { calendar.date(byAdding: .day, value: Self.past + Self.future, to: start) ?? now }
    func x(_ date: Date) -> CGFloat {
        let fraction = date.timeIntervalSince(start) / end.timeIntervalSince(start)
        return min(max(fraction, 0), 1) * width
    }
}

struct TimelineHeader: View {
    let now: Date
    let labelWidth: CGFloat
    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: labelWidth)
            GeometryReader { proxy in
                let scale = TimelineScale(now: now, width: proxy.size.width)
                let step = proxy.size.width / CGFloat(scale.days.count)
                ForEach(scale.days, id: \.self) { day in
                    let today = Calendar.current.isDate(day, inSameDayAs: now)
                    VStack(spacing: 1) {
                        Text(day, format: .dateTime.weekday(step < 44 ? .narrow : .abbreviated)).font(.caption2).foregroundStyle(.secondary)
                        Text(day, format: .dateTime.day()).font(.callout.weight(today ? .semibold : .regular))
                            .foregroundStyle(today ? Color.white : .primary)
                            .frame(width: 22, height: 22)
                            .background { if today { Circle().fill(Color.accentColor) } }
                    }
                    .frame(width: step).offset(x: scale.x(day))
                }
            }
        }
        .frame(height: 38).accessibilityHidden(true)
    }
}

/// Day columns and the current time, drawn once behind every row.
struct TimelineGrid: View {
    let now: Date
    let labelWidth: CGFloat
    var body: some View {
        Canvas { context, size in
            let scale = TimelineScale(now: now, width: size.width - labelWidth)
            for day in scale.days {
                let x = labelWidth + scale.x(day), width = scale.width / CGFloat(scale.days.count)
                if Calendar.current.isDateInWeekend(day) {
                    context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(.primary.opacity(0.025)))
                }
                context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.primary.opacity(0.07)))
            }
            context.fill(Path(CGRect(x: labelWidth + scale.x(now) - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.accentColor))
        }.accessibilityHidden(true)
    }
}

struct TimelineRow: View {
    let item: DashboardItem
    let now: Date
    let labelWidth: CGFloat
    let selected: Bool
    let focused: Bool
    let open: () -> Void
    @Environment(\.controlActiveState) private var activeState
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                ItemBadge(item: item, now: now, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).fontWeight(.medium)
                    Text(item.cardLine ?? item.typeName).font(.subheadline).foregroundStyle(.secondary)
                }.lineLimit(1)
            }
            .padding(.leading, 10).padding(.trailing, 12)
            .frame(width: labelWidth, alignment: .leading)
            GeometryReader { proxy in bar(TimelineScale(now: now, width: proxy.size.width)) }
        }
        .frame(height: 46)
        .background(selected ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(Color.primary.opacity(hovering ? 0.05 : 0)), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            if focused, activeState == .key { RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3) }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .onHover { hovering = $0 }
        .help([item.name, item.cardLine].compactMap { $0 }.joined(separator: "\n"))
        .contextMenu {
            ForEach(item.prompts) { prompt in
                Button(prompt.title) { prompt.copy() }
            }
            if !item.prompts.isEmpty { Divider() }
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.folder]) }
            if item.hasIssues { Button("Show Issues", action: open) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.name, item.urgency(now: now), item.cardLine].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Shows details")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, open)
    }

    @ViewBuilder private func bar(_ scale: TimelineScale) -> some View {
        let tint = item.tint(now: now) ?? Color.secondary
        let here = scale.x(now)
        let activity = min(item.lastActivity ?? now, now)
        let last = scale.x(activity)
        let due = item.dueState(now: now) == .due ? item.cadence?.currentPeriod(at: now)?.end : nil
        let end = due.map(scale.x) ?? here
        let late = item.cadence?.overdueSince(now: now).map(scale.x)
        let labelX = end - here > 72 ? here + 11 : end + 9
        let short = item.needsAttention ? "Attention" : item.stateLabel(now: now)
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(LinearGradient(colors: [tint.opacity(0.12), tint.opacity(0.5)], startPoint: .leading, endPoint: .trailing))
                .frame(width: max(here - last, 0), height: 18).offset(x: last)
            if let late {
                RoundedRectangle(cornerRadius: 5).fill(tint.gradient).frame(width: max(here - late, 6), height: 18).offset(x: late)
            }
            if due != nil {
                RoundedRectangle(cornerRadius: 5).fill(tint.opacity(0.1))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(tint.opacity(0.65), style: .init(lineWidth: 1, dash: [3, 2.5])) }
                    .overlay(alignment: .trailing) {
                        // The deadline is past the last visible day.
                        if let due, due > scale.end { Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(tint).padding(.trailing, 5) }
                    }
                    .frame(width: max(end - here - 4, 6), height: 18).offset(x: here + 3)
            }
            if activity < scale.start {
                Image(systemName: "chevron.left").font(.caption2.bold()).foregroundStyle(late == nil ? tint : .white).offset(x: 5)
            } else if item.lastActivity != nil {
                Circle().fill(tint).stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2).frame(width: 12, height: 12).offset(x: last - 6)
            }
            ViewThatFits(in: .horizontal) {
                Text(item.urgency(now: now)).fixedSize()
                Text(short)
            }
            .font(.caption.weight(.medium)).lineLimit(1).foregroundStyle(item.tint(now: now) ?? .secondary)
            .frame(width: max(scale.width - labelX, 0), alignment: .leading).offset(x: labelX)
        }.frame(maxHeight: .infinity)
    }
}

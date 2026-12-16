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
    @Environment(\.appFont) private var appFont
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
                        Text(day, format: .dateTime.weekday(step < 44 * appFont.layoutScale ? .narrow : .abbreviated)).appFont(.caption2).foregroundStyle(.secondary)
                        Text(day, format: .dateTime.day()).appFont(.callout, weight: today ? .semibold : .regular)
                            .foregroundStyle(today ? Color.white : .primary)
                            .frame(width: 22 * appFont.layoutScale, height: 22 * appFont.layoutScale)
                            .background { if today { Circle().fill(Color.accentColor) } }
                    }
                    .frame(width: step).offset(x: scale.x(day))
                }
            }
        }
        .frame(height: 38 * appFont.layoutScale).accessibilityHidden(true)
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
            context.fill(Path(CGRect(x: labelWidth + scale.x(now) - 0.5, y: 0, width: 1, height: size.height)), with: .color(.accentColor))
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
    @Environment(\.appFont) private var appFont
    @State private var hovering = false
    private static let barHeight: CGFloat = 8

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                ItemBadge(item: item, now: now, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).appFont(.body, weight: .medium)
                    Text(item.cardLine ?? item.typeName).appFont(.subheadline).foregroundStyle(.secondary)
                }.lineLimit(1)
            }
            .padding(.leading, 10).padding(.trailing, 12)
            .frame(width: labelWidth, alignment: .leading)
            GeometryReader { proxy in bar(TimelineScale(now: now, width: proxy.size.width)) }
        }
        .frame(height: 46 * appFont.layoutScale)
        .background(selected ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(Color.primary.opacity(hovering ? 0.05 : 0)), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            if focused, activeState == .key { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 1.5) }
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
        let beyond = due.map { $0 > scale.end } ?? false
        let runway = due == nil ? nil : end - here
        let full = item.urgency(now: now), short = item.urgency(now: now, short: true)
        ZStack(alignment: .leading) {
            Capsule()
                .fill(LinearGradient(colors: [tint.opacity(0.15), tint.opacity(0.55)], startPoint: .leading, endPoint: .trailing))
                .frame(width: max(here - last, 0), height: Self.barHeight).offset(x: last)
            if let late {
                Capsule().fill(tint).frame(width: max(here - late, 4), height: Self.barHeight).offset(x: late)
            }
            if activity < scale.start {
                Image(systemName: "chevron.left").appFont(.caption2, weight: .bold).foregroundStyle(late == nil ? tint : .white).offset(x: 5)
            } else if item.lastActivity != nil {
                Circle().fill(tint).stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5).frame(width: 10, height: 10).offset(x: last - 5)
            }
            ViewThatFits(in: .horizontal) {
                ahead(full, runway: runway, open: beyond, tint: tint).fixedSize()
                // Past the last visible day the length is not a date, so it can give way to the label.
                if !beyond { ahead(short, runway: runway, open: beyond, tint: tint).fixedSize() }
                ahead(beyond ? full : short, runway: runway, open: beyond, tint: tint)
            }
            .frame(width: max(scale.width - here - 3, 0), alignment: .leading).offset(x: here + 3)
        }.frame(maxHeight: .infinity)
    }

    /// The time left before a deadline, then the state in words.
    private func ahead(_ label: String, runway: CGFloat?, open: Bool, tint: Color) -> some View {
        HStack(spacing: 6) {
            if let runway {
                Capsule().fill(tint.opacity(0.1))
                    .overlay { Capsule().strokeBorder(tint.opacity(0.65), style: .init(lineWidth: 1, dash: [3, 2.5])) }
                    .frame(minWidth: 6, idealWidth: max(runway - 4, 6), maxWidth: max(runway - 4, 6))
                    .frame(height: Self.barHeight)
                // The deadline is past the last visible day.
                if open { Image(systemName: "chevron.right").appFont(.caption2, weight: .bold).foregroundStyle(tint) }
            }
            Text(label).appFont(.caption1, weight: .medium).foregroundStyle(item.tint(now: now) ?? .secondary)
                .lineLimit(1).layoutPriority(1)
        }.padding(.leading, runway == nil ? 6 : 0)
    }
}

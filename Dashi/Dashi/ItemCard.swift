import SwiftUI

struct ItemCard: View {
    let item: DashboardItem
    let now: Date
    let selected: Bool
    let focused: Bool
    let open: () -> Void
    @Environment(\.controlActiveState) private var activeState
    @State private var hovering = false
    @State private var copies = 0
    @State private var copied = false

    private var accessibilityText: String {
        [item.name, item.attentionReason == nil ? nil : "Needs attention", item.cardLine, item.metadataLine(now: now)]
            .compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.name).font(.headline).lineLimit(1)
            // Keeps cards the same height when an item has nothing to show here.
            Text(item.cardLine ?? " ").font(.callout).lineLimit(1)
            Text(item.metadataLine(now: now)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                .padding(.trailing, 24).padding(.top, 4)
        }
        .truncationMode(.tail)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .overlay {
            // The system focus ring keeps its old width when the inspector reflows the grid.
            if focused, activeState == .key {
                RoundedRectangle(cornerRadius: 12).stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3).padding(-2)
            }
        }
        .onTapGesture(perform: open)
        .help([item.name, item.cardLine].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Shows details")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, open)
        .overlay(alignment: .bottomTrailing) { copyButton }
        .onHover { hovering = $0 }
        .contextMenu {
            ForEach(item.prompts) { prompt in Button(prompt.title) { copy(prompt) } }
            if !item.prompts.isEmpty { Divider() }
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.folder]) }
            if item.hasIssues { Button("Show Issues", action: open) }
        }
    }

    private var background: AnyShapeStyle {
        if selected { return AnyShapeStyle(Color.accentColor.opacity(0.16)) }
        return AnyShapeStyle(Color.primary.opacity(hovering ? 0.08 : 0.045))
    }

    @ViewBuilder private var copyButton: some View {
        if let prompt = item.prompts.first {
            Button { copy(prompt) } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.caption).foregroundStyle(.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(6)
            .help(copied ? "Copied" : prompt.title)
            .accessibilityLabel("\(prompt.title) for \(item.name)")
            .task(id: copies) {
                guard copies > 0 else { return }
                copied = true
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { copied = false }
            }
        }
    }

    private func copy(_ prompt: CopyPrompt) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt.text, forType: .string)
        copies += 1
        AccessibilityNotification.Announcement("Prompt copied").post()
    }
}

import SwiftUI

/// Body text weight. Headings and labels shift by the same number of steps.
enum TextWeight: String, CaseIterable {
    case thin = "Thin", light = "Light", regular = "Regular", medium = "Medium", semibold = "Semibold"

    static let ladder: [NSFont.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
    private var offset: Int { switch self { case .thin: -2; case .light: -1; case .regular: 0; case .medium: 1; case .semibold: 2 } }
    func applied(to base: NSFont.Weight) -> NSFont.Weight {
        let index = (Self.ladder.firstIndex(of: base) ?? 3) + offset
        return Self.ladder[min(max(index, 0), Self.ladder.count - 1)]
    }
}

/// The typeface, weight and body size chosen in Settings. Other text styles scale with the body size.
struct AppFont: Equatable {
    static let defaultSize = 13.0, sizes = 11.0...18.0
    static let familyKey = "fontFamily", sizeKey = "fontSize", weightKey = "fontWeight"
    /// Empty means the system font.
    var family = ""
    var size = defaultSize
    var weight = TextWeight.regular

    var scale: CGFloat { min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound) / Self.defaultSize }
    /// Rows and cards grow with large text but never shrink below their normal size.
    var layoutScale: CGFloat { max(scale, 1) }

    func pointSize(_ style: NSFont.TextStyle) -> CGFloat { NSFont.preferredFont(forTextStyle: style).pointSize * scale }

    /// Nil when the family is the system font or is no longer installed.
    func customFont(_ style: NSFont.TextStyle, weight: NSFont.Weight) -> NSFont? {
        guard !family.isEmpty else { return nil }
        let descriptor = NSFontDescriptor(fontAttributes: [.family: family, .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue]])
        guard let font = NSFont(descriptor: descriptor, size: pointSize(style)), font.familyName == family else { return nil }
        return font
    }

    func font(_ style: NSFont.TextStyle, weight: NSFont.Weight? = nil) -> Font {
        let weight = self.weight.applied(to: weight ?? (style == .headline ? .bold : .regular))
        if let custom = customFont(style, weight: weight) { return Font(custom as CTFont) }
        return Font(NSFont.systemFont(ofSize: pointSize(style), weight: weight) as CTFont)
    }
}

extension EnvironmentValues {
    @Entry var appFont = AppFont()
}

private struct AppFontModifier: ViewModifier {
    @Environment(\.appFont) private var appFont
    let style: NSFont.TextStyle
    let weight: NSFont.Weight?
    func body(content: Content) -> some View { content.font(appFont.font(style, weight: weight)) }
}

extension View {
    func appFont(_ style: NSFont.TextStyle, weight: NSFont.Weight? = nil) -> some View {
        modifier(AppFontModifier(style: style, weight: weight))
    }
}

struct AppearanceSettings: View {
    @AppStorage(AppFont.familyKey) private var family = ""
    @AppStorage(AppFont.sizeKey) private var size = AppFont.defaultSize
    @AppStorage(AppFont.weightKey) private var weight = TextWeight.regular
    private let families = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }

    var body: some View {
        Form {
            Section {
                Picker("Font", selection: $family) {
                    Text("System").tag("")
                    Divider()
                    if !family.isEmpty, !families.contains(family) { Text("\(family) (not installed)").tag(family) }
                    ForEach(families, id: \.self) { Text($0).tag($0) }
                }
                Picker("Weight", selection: $weight) {
                    ForEach(TextWeight.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                LabeledContent("Text size") {
                    HStack {
                        Slider(value: $size, in: AppFont.sizes, step: 1).labelsHidden().accessibilityLabel("Text size")
                        Text("\(Int(size)) pt").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
            Section("Preview") {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Docs Site Migration").appFont(.headline)
                    Text("Review the redirect list.").appFont(.callout).foregroundStyle(.secondary)
                    Text("Due Sunday").appFont(.caption1, weight: .medium).foregroundStyle(Color.accentColor)
                }
                .environment(\.appFont, AppFont(family: family, size: size, weight: weight))
                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            }
            Button("Use Defaults") { family = ""; size = AppFont.defaultSize; weight = .regular }
                .disabled(family.isEmpty && size == AppFont.defaultSize && weight == .regular)
        }.formStyle(.grouped)
    }
}

/// Standard text size shortcuts in the View menu.
struct TextSizeCommands: Commands {
    @AppStorage(AppFont.sizeKey) private var size = AppFont.defaultSize
    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button("Make Text Bigger") { size = min(size + 1, AppFont.sizes.upperBound) }
                .keyboardShortcut("+").disabled(size >= AppFont.sizes.upperBound)
            Button("Make Text Smaller") { size = max(size - 1, AppFont.sizes.lowerBound) }
                .keyboardShortcut("-").disabled(size <= AppFont.sizes.lowerBound)
            Button("Actual Size") { size = AppFont.defaultSize }
                .keyboardShortcut("0").disabled(size == AppFont.defaultSize)
            Divider()
        }
    }
}

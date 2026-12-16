import SwiftUI
import Combine
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var store: DashboardStore
    @State private var selection = DashboardSelection.overview
    @State private var profile: PackageKind?
    @State private var search = ""
    @AppStorage("view") private var mode = ViewMode.timeline
    private enum ViewMode: String { case cards, timeline }
    @State private var ordering = CardOrder.recent
    @State private var finishedExpanded = false
    @State private var selectedID: String?
    @State private var gridWidth: CGFloat = 0
    @State private var now = Date.now
    @FocusState private var focusedID: String?

    @AppStorage(AppFont.familyKey) private var fontFamily = ""
    @AppStorage(AppFont.sizeKey) private var fontSize = AppFont.defaultSize
    @AppStorage(AppFont.weightKey) private var fontWeight = TextWeight.regular
    private var appFont: AppFont { AppFont(family: fontFamily, size: fontSize, weight: fontWeight) }
    private var cardWidth: CGFloat { 250 * appFont.layoutScale }
    private static let spacing: CGFloat = 12

    private var query: DashboardQuery {
        var path: String?
        if case .source(let id) = selection { path = store.sources.first { $0.id == id }?.path }
        return DashboardQuery(selection: selection, sourcePath: path, profile: profile, search: search, ordering: ordering, now: now)
    }
    private func count(_ selection: DashboardSelection, sourcePath: String? = nil) -> Int {
        let query = DashboardQuery(selection: selection, sourcePath: sourcePath, now: now)
        return store.items.count(where: query.includes)
    }
    private var title: String {
        switch selection {
        case .overview: "Overview"
        case .needsAttention: "Needs Attention"
        case .due: "Due"
        case .inProgress: "In Progress"
        case .archived: "Archived"
        case .source(let id): store.sources.first { $0.id == id }.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? "Source"
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 170, ideal: 200 * appFont.layoutScale)
        } detail: {
            detail.appFont(.body)
                // One full card stays visible beside the inspector.
                .frame(minWidth: cardWidth + 48)
                .navigationTitle(title)
                .searchable(text: $search, prompt: "Find an item")
                .toolbar(removing: .title)
                .toolbar { toolbar }
                .inspector(isPresented: inspectorPresented) {
                    if let item = selectedItem {
                        ItemInspector(item: item, now: now) { selectedID = nil }
                            .id(item.id)
                            .appFont(.body)
                            .inspectorColumnWidth(min: 260, ideal: 300, max: 480)
                    }
                }
        }
        .environment(\.appFont, appFont)
        .dropDestination(for: URL.self) { urls, _ in store.add(urls); return !urls.isEmpty }
        .onChange(of: selection) { selectedID = nil }
        .onChange(of: store.sources.map(\.id)) { _, ids in
            if case .source(let id) = selection, !ids.contains(id) { selection = .overview }
        }
        .frame(minWidth: 820, minHeight: 520)
        .alert("Dashi", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            now = .now
            store.refresh()
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .onChange(of: store.scanning) { _, scanning in if !scanning { now = .now } }
    }

    private var sidebar: some View {
        List(selection: Binding(get: { selection }, set: { if let value = $0 { selection = value } })) {
            SidebarRow(title: "Overview", symbol: "square.grid.2x2", count: count(.overview)).tag(DashboardSelection.overview)
            SidebarRow(title: "Needs Attention", symbol: "exclamationmark.circle", count: count(.needsAttention)).listItemTint(.orange).tag(DashboardSelection.needsAttention)
            SidebarRow(title: "Due", symbol: "calendar", count: count(.due)).tag(DashboardSelection.due)
            SidebarRow(title: "In Progress", symbol: "circle.lefthalf.filled", count: count(.inProgress)).tag(DashboardSelection.inProgress)
            SidebarRow(title: "Archived", symbol: "archivebox", count: count(.archived)).tag(DashboardSelection.archived)
            Section {
                ForEach(store.sources) { source in
                    SidebarRow(title: URL(fileURLWithPath: source.path).lastPathComponent,
                               symbol: source.problem == nil ? "folder" : "folder.badge.questionmark",
                               count: count(.source(source.id), sourcePath: source.path))
                        .help(source.problem.map { "\(source.path)\n\($0)" } ?? source.path)
                        .tag(DashboardSelection.source(source.id))
                        .contextMenu {
                            Button("Reconnect…") { store.chooseFolder(replacing: source.id) }
                            Button("Remove Source", role: .destructive) { store.remove(source.id) }
                        }
                }
            } header: { Text("Sources").appFont(.label).fontWeight(nil) }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // The system title is always bold.
        ToolbarItem(placement: .navigation) { Text(title).font(.system(size: 16)).fixedSize().padding(.leading, 12).padding(.trailing, 4) }
            .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .principal) {
            Picker("View", selection: $mode) {
                Label("Cards", systemImage: "square.grid.2x2").tag(ViewMode.cards)
                Label("Timeline", systemImage: "chart.bar.xaxis").tag(ViewMode.timeline)
            }.pickerStyle(.segmented).labelStyle(.titleAndIcon).help("Show work as cards or on a timeline")
        }
        ToolbarItem { if store.scanning { ProgressView().controlSize(.small) } }
        ToolbarItem {
            Picker("Profile", selection: $profile) {
                Text("All Profiles").tag(PackageKind?.none)
                Divider()
                ForEach(PackageKind.allCases, id: \.self) { Text($0.pluralName).tag(Optional($0)) }
            }.pickerStyle(.menu).help("Filter by profile").accessibilityLabel("Profile")
                // The pop-up button otherwise sits against the edges of the toolbar capsule.
                .padding(.horizontal, 5)
        }
        ToolbarItem {
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                Picker("Sort By", selection: $ordering) {
                    ForEach(CardOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.inline)
            }.help("Sort by \(ordering.rawValue)")
        }
        ToolbarItem { Button("Refresh", systemImage: "arrow.clockwise") { store.refresh() }.keyboardShortcut("r").help("Refresh") }
        ToolbarItem { Button("Add Folder", systemImage: "folder.badge.plus") { store.chooseFolder() }.help("Add source folder") }
    }

    @ViewBuilder private var detail: some View {
        if store.sources.isEmpty {
            ContentUnavailableView {
                Label { Text("Your personal dashboard").font(appFont.font(.title)).fontWeight(fontWeight.fontWeight) } icon: { Image(systemName: "rectangle.3.group") }
            } description: { Text("Drop folders here to see where everything stands.") }
            actions: { Button("Add Folder…") { store.chooseFolder() } }
        } else {
            let sections = query.sections(of: store.items)
            if sections.isEmpty { emptyState } else if mode == .timeline { timeline(sections) } else { grid(sections) }
        }
    }

    private func isExpanded(_ section: DashboardSection) -> Bool {
        // A search match must not hide behind the collapsed section.
        section.kind != .finished || finishedExpanded || !search.isEmpty
    }

    private var columns: Int { max(1, Int((gridWidth + Self.spacing) / (cardWidth + Self.spacing))) }

    private func grid(_ sections: [DashboardSection]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            header(section)
                            if isExpanded(section) {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: cardWidth, maximum: 440 * appFont.layoutScale), spacing: Self.spacing)], alignment: .leading, spacing: Self.spacing) {
                                    ForEach(section.items) { item in card(item, in: sections, proxy: proxy) }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
                .padding(24)
            }
            // The inspector narrows the grid, which can push the selected card out of view.
            .onChange(of: columns) { if let selectedID { proxy.scrollTo(selectedID) } }
        }
    }

    private var labelWidth: CGFloat { min(250 * appFont.layoutScale, max(170, gridWidth * 0.34)) }

    private func timeline(_ sections: [DashboardSection]) -> some View {
        VStack(spacing: 0) {
            TimelineHeader(now: now, labelWidth: labelWidth).padding(.horizontal, 16).padding(.vertical, 6)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(sections) { section in
                            header(section).padding(.leading, 10).padding(.top, 16).padding(.bottom, 4)
                            if isExpanded(section) {
                                ForEach(section.items) { item in
                                    navigable(item, in: sections, columns: 1, proxy: proxy) {
                                        TimelineRow(item: item, now: now, labelWidth: labelWidth, selected: item.id == selectedID, focused: item.id == focusedID) {
                                            focusedID = item.id
                                            selectedID = item.id
                                        }
                                    }.id(item.id)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { TimelineGrid(now: now, labelWidth: labelWidth) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    @ViewBuilder private func header(_ section: DashboardSection) -> some View {
        switch section.kind {
        case .results: EmptyView()
        case .finished:
            Button { if search.isEmpty { withAnimation { finishedExpanded.toggle() } } } label: {
                HStack(spacing: 6) {
                    Text(section.kind.rawValue).appFont(.section)
                    Text(section.items.count, format: .number).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").appFont(.label).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded(section) ? 90 : 0))
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Finished, \(section.items.count) items")
            .accessibilityValue(isExpanded(section) ? "Expanded" : "Collapsed")
            .accessibilityAddTraits(.isHeader)
        default:
            HStack(spacing: 6) {
                Text(section.kind.rawValue).appFont(.section).accessibilityAddTraits(.isHeader)
                if section.issueCount > 0 {
                    Text("\(section.issueCount) with issues").appFont(.detail).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func card(_ item: DashboardItem, in sections: [DashboardSection], proxy: ScrollViewProxy) -> some View {
        navigable(item, in: sections, columns: columns, proxy: proxy) {
            ItemCard(item: item, now: now, selected: item.id == selectedID, focused: item.id == focusedID) {
                focusedID = item.id
                selectedID = item.id
            }
        }
    }

    private func navigable(_ item: DashboardItem, in sections: [DashboardSection], columns: Int, proxy: ScrollViewProxy, @ViewBuilder content: () -> some View) -> some View {
        content()
        .focusable()
        .focusEffectDisabled()
        .focused($focusedID, equals: item.id)
        .onKeyPress(keys: [.return, .space]) { _ in selectedID = item.id; return .handled }
        .onKeyPress(.escape) {
            guard selectedID != nil else { return .ignored }
            selectedID = nil
            return .handled
        }
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
            let grid = GridNavigation(sections: sections.filter(isExpanded).map { $0.items.map(\.id) }, columns: columns)
            let step: GridNavigation.Direction = switch press.key { case .upArrow: .up; case .downArrow: .down; case .leftArrow: .left; default: .right }
            guard let target = grid.target(from: item.id, step) else { return .ignored }
            // The grid is lazy, so a card outside the viewport must exist before it can take focus.
            proxy.scrollTo(target)
            Task { focusedID = target }
            if selectedID != nil { selectedID = target }
            return .handled
        }
    }

    private var emptyState: some View {
        let (title, symbol): (String, String) = switch selection {
        case .needsAttention: ("Nothing needs attention", "checkmark.circle")
        case .due: ("Nothing is due", "calendar")
        case .inProgress: ("Nothing in progress", "circle.lefthalf.filled")
        case .archived: ("No archived work", "archivebox")
        default: ("No items found", "doc.text.magnifyingglass")
        }
        let filtered = profile != nil || !search.isEmpty
        return ContentUnavailableView {
            Label {
                Text(filtered ? "No matching items" : title).font(appFont.font(.title)).fontWeight(fontWeight.fontWeight)
            } icon: { Image(systemName: filtered ? "magnifyingglass" : symbol) }
        } description: {
            if filtered { Text("Nothing in \(self.title) matches your search and profile filter.") }
        } actions: {
            if filtered { Button("Clear Filters") { profile = nil; search = "" } }
        }
    }

    private var selectedItem: DashboardItem? { store.items.first { $0.id == selectedID } }
    private var inspectorPresented: Binding<Bool> {
        Binding(get: { selectedItem != nil }, set: { if !$0 { selectedID = nil } })
    }
}

struct SourceSettings: View {
    @EnvironmentObject var store: DashboardStore
    var body: some View {
        VStack(alignment: .leading) {
            Text("Source folders").font(.title3)
            List(store.sources) { source in
                VStack(alignment: .leading) {
                    Text(source.path).textSelection(.enabled)
                    if let problem = source.problem { Text(problem).foregroundStyle(.orange) }
                    HStack { Button("Reconnect…") { store.chooseFolder(replacing: source.id) }; Button("Remove") { store.remove(source.id) } }
                }
            }
            Button("Add Folder…") { store.chooseFolder() }
            Text("Removing a source only removes it from Dashi. Its files remain unchanged.").font(.caption).foregroundStyle(.secondary)
        }.padding()
    }
}

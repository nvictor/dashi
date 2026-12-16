import SwiftUI

@main
struct DashiApp: App {
    @StateObject private var store = DashboardStore()
    @StateObject private var updater = AppUpdater()
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(store) }
            .defaultSize(width: 1240, height: 800)
            .commands { CheckForUpdatesCommands(updater: updater); TextSizeCommands() }
        Settings {
            TabView {
                Tab("Appearance", systemImage: "textformat.size") { AppearanceSettings() }
                Tab("Sources", systemImage: "folder") { SourceSettings().environmentObject(store) }
            }.frame(width: 560, height: 400)
        }
    }
}

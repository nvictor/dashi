import SwiftUI

@main
struct DashiApp: App {
    @StateObject private var store = DashboardStore()
    @StateObject private var updater = AppUpdater()
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(store) }
            .defaultSize(width: 1240, height: 800)
            .commands { CheckForUpdatesCommands(updater: updater) }
        Settings { SourceSettings().environmentObject(store) }
    }
}

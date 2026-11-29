import SwiftUI

@main
struct ComicConverterApp: App {
    var body: some Scene {
        WindowGroup(AppInfo.name) {
            ContentView()
        }
        .defaultSize(width: 680, height: 640)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(AppInfo.name)") { AboutPanel.show() }
            }
            CommandGroup(replacing: .help) {
                Button("\(AppInfo.name) on GitHub") {
                    NSWorkspace.shared.open(AppInfo.repoURL)
                }
            }
        }
    }
}

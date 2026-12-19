import SwiftUI

@main
struct LeftoverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = LeftoverModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandMenu("Leftover") {
                Button("Activate or Deactivate") { model.toggle() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                Divider()
                Button("Reset Permissions") { model.resetPermissions() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Blocks Quit, and logout/shutdown requests that go through apps, while armed.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        ArmFlag.active ? .terminateCancel : .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

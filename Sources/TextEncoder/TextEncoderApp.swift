import AppKit
import SwiftUI
import TextEncoderCore

@main
struct TextEncoderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(AppState.shared)
                .frame(minWidth: 880, minHeight: 560)
        }
        .commands {
            AboutCommands()

            CommandGroup(replacing: .newItem) {
                Button("Open Files…") {
                    AppState.shared.openPanel()
                }
                .keyboardShortcut("o")

                Button("Clear List") {
                    AppState.shared.clear()
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(AppState.shared.entries.isEmpty)
            }
        }

        Window("About TextEncoder", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}

/// Replaces the standard About panel with the custom one, so the source link can be clickable.
struct AboutCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About TextEncoder") {
                openWindow(id: "about")
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }
}

/// Receives files and folders dropped on the Dock icon or opened with the app.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            AppState.shared.add(urls: urls)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

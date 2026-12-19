import AppKit
import RetroglowKit
import RetroglowUI
import SwiftUI

@main
struct RetroglowApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Retroglow", id: "main") {
            ContentView(model: delegate.model)
                .onChange(of: delegate.model.shouldClose) {
                    // Another Retroglow window is opening, and this one makes way.
                    NSApplication.shared.terminate(nil)
                }
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = WindowModel(engine: Engine(program: Engine.bundled), loginItem: SystemLoginItem())

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }

    /// The app is its window: closing it quits, and the color stays on the mouse.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }
}

import SwiftUI
import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
    }
}

@main
struct MyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self)
    private var appDelegate

    @StateObject private var store = ClipboardStore()

    var body: some Scene {
        MenuBarExtra("ClipDesk", systemImage: "list.clipboard") {
            ContentView(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

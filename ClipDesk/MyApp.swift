import SwiftUI

@main
struct MyApp: App {
    @StateObject private var store = ClipboardStore()

    var body: some Scene {
        MenuBarExtra("ClipDesk", systemImage: "clipboard") {
            ContentView(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

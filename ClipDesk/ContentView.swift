import SwiftUI
import AppKit
import Combine

// Clipboard engine
@MainActor
final class ClipboardStore: ObservableObject {
    @Published var history: [String] = []
    @Published var isPaused = false

    private var lastChangeCount = NSPasteboard.general.changeCount
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(
            withTimeInterval: 0.5,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                self?.checkClipboard()
            }
        }
    }

    func checkClipboard() {
        let clipboard = NSPasteboard.general

        guard clipboard.changeCount != lastChangeCount else {
            return
        }

        lastChangeCount = clipboard.changeCount

        guard !isPaused else { return }

        let excludedTypes = [
            "org.nspasteboard.ConcealedType",
            "org.nspasteboard.TransientType"
        ]

        if clipboard.types?.contains(where: {
            excludedTypes.contains($0.rawValue)
        }) == true {
            return
        }

        if let text = clipboard.string(forType: .string),
           !text.isEmpty {

            history.removeAll { $0 == text }
            history.insert(text, at: 0)

            if history.count > 100 {
                history.removeLast()
            }
        }
    }

    func copyItem(_ text: String) {
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        clipboard.setString(text, forType: .string)
        lastChangeCount = clipboard.changeCount
    }
}

// User interface
struct ContentView: View {
    @ObservedObject var store: ClipboardStore
    @State private var search = ""

    var filteredHistory: [String] {
        if search.isEmpty {
            return store.history
        }

        return store.history.filter {
            $0.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ClipDesk")
                .font(.title2)
                .bold()

            TextField("Search clipboard...", text: $search)

            if filteredHistory.isEmpty {
                Text("No clipboard items")
                    .foregroundStyle(.secondary)

                Spacer()
            } else {
                List(filteredHistory, id: \.self) { item in
                    Button {
                        store.copyItem(item)
                    } label: {
                        Text(item)
                            .lineLimit(2)
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Toggle("Pause tracking", isOn: $store.isPaused)

            HStack {
                Button("Clear History") {
                    store.history.removeAll()
                }

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .padding()
        .frame(width: 320, height: 400)
    }
}

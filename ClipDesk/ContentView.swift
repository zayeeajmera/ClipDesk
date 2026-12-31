import SwiftUI
import AppKit

struct ContentView: View {

    @ObservedObject var store: ClipboardStore
    @State private var search = ""
    @State private var selectedCategory = "All"

    private var categories: [String] {
        ["All", "Text", "Link", "Code", "Image"]
    }

    var filteredHistory: [ClipboardItem] {
        store.history
            .filter { item in
                selectedCategory == "All" ||
                item.kind.rawValue == selectedCategory
            }
            .filter { item in
                search.isEmpty ||
                (item.text ?? "")
                    .localizedCaseInsensitiveContains(search)
            }
            .sorted {
                if $0.isPinned != $1.isPinned {
                    return $0.isPinned
                }

                return $0.timestamp > $1.timestamp
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {

            HStack {
                Image(systemName: "clipboard")
                Text("ClipDesk")
                    .font(.title2)
                    .bold()

                Spacer()

                Text("\(store.history.count) items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            TextField("Search clipboard...", text: $search)

            Picker("Category", selection: $selectedCategory) {
                ForEach(categories, id: \.self) {
                    Text($0).tag($0)
                }
            }
            .pickerStyle(.segmented)

            if filteredHistory.isEmpty {
                Spacer()

                HStack {
                    Spacer()
                    Text("No clipboard items")
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredHistory) { item in
                            clipboardRow(item)
                        }
                    }
                }
            }

            Divider()

            Toggle("Pause tracking", isOn: $store.isPaused)

            Toggle(
                "Save history on this Mac",
                isOn: Binding(
                    get: { store.persistHistory },
                    set: { store.setPersistence($0) }
                )
            )

            Picker(
                "History limit",
                selection: Binding(
                    get: { store.historyLimit },
                    set: { store.setHistoryLimit($0) }
                )
            ) {
                Text("25 items").tag(25)
                Text("50 items").tag(50)
                Text("100 items").tag(100)
            }

            if !store.statusMessage.isEmpty {
                Text(store.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Clear Unpinned") {
                    store.clearHistory()
                }

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .padding()
        .frame(width: 420, height: 550)
    }

    private func clipboardRow(
        _ item: ClipboardItem
    ) -> some View {

        HStack(alignment: .top, spacing: 10) {

            Button {
                store.copyItem(item)
            } label: {
                HStack(alignment: .top, spacing: 10) {

                    Image(systemName: item.kind.icon)
                        .foregroundStyle(.secondary)
                        .frame(width: 20)

                    VStack(alignment: .leading, spacing: 5) {

                        if let data = item.imageData,
                           let image = NSImage(data: data) {

                            Image(nsImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 90)

                        } else {
                            Text(item.text ?? "")
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                        }

                        HStack {
                            Text(item.kind.rawValue)
                            Text(item.timestamp, style: .relative)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)

            Button {
                store.togglePin(item)
            } label: {
                Image(
                    systemName: item.isPinned
                        ? "pin.fill" : "pin"
                )
            }
            .buttonStyle(.borderless)
            .help("Pin or unpin")

            Button {
                store.deleteItem(item)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Delete item")
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.05))
        )
    }
}

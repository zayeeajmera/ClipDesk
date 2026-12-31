import SwiftUI
import AppKit

struct ContentView: View {

    @ObservedObject var store: ClipboardStore
    @State private var search = ""
    @State private var selectedCategory = "All"
    @State private var showSettings = false

    private let categories = [
        "All", "Text", "Link", "Code", "Image"
    ]

    private var filteredHistory: [ClipboardItem] {
        store.history.filter { item in

            (selectedCategory == "All" ||
             item.kind.rawValue == selectedCategory)

            && (search.isEmpty ||
                (item.text ?? "")
                    .localizedCaseInsensitiveContains(search))

        }.sorted {
            if $0.isPinned != $1.isPinned {
                return $0.isPinned
            }

            return $0.timestamp > $1.timestamp
        }
    }

    var body: some View {
        Group {
            if showSettings {
                settingsPage
            } else {
                historyPage
            }
        }
        .padding(14)
        .frame(width: 400, height: 520)
    }

    // MARK: - Main interface

    private var historyPage: some View {
        VStack(alignment: .leading, spacing: 12) {

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField("Search clipboard", text: $search)
                    .textFieldStyle(.plain)

                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17))
                }
                .buttonStyle(.borderless)
                .help("Settings")
            }
            .padding(10)
            .background(
                Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 9)
            )

            Picker("Category", selection: $selectedCategory) {
                ForEach(categories, id: \.self) {
                    Text($0).tag($0)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if filteredHistory.isEmpty {

                Spacer()

                VStack(spacing: 8) {
                    Image(systemName: "clipboard")
                        .font(.system(size: 30))
                        .foregroundStyle(.tertiary)

                    Text(
                        search.isEmpty
                            ? "No clipboard items"
                            : "No matching items"
                    )
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)

                Spacer()

            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredHistory) {
                            clipboardRow($0)
                        }
                    }
                }
            }

            if store.isPaused {
                Label("Tracking paused", systemImage: "pause.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Settings

    private var settingsPage: some View {
        VStack(alignment: .leading, spacing: 16) {

            HStack {
                Button {
                    showSettings = false
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.borderless)

                Text("Settings")
                    .font(.title2.bold())

                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {

                    settingsGroup("General") {

                        Toggle(
                            "Pause tracking",
                            isOn: $store.isPaused
                        )

                        Toggle(
                            "Paste on selection",
                            isOn: $store.autoPasteEnabled
                        )

                        if store.autoPasteEnabled {
                            Button("Manage paste permissions") {
                                store.requestAccessibility()
                            }
                        }
                    }

                    settingsGroup("History & Privacy") {

                        Toggle(
                            "Save history on this Mac",
                            isOn: Binding(
                                get: { store.persistHistory },
                                set: { store.setPersistence($0) }
                            )
                        )

                        Text("History limit")
                            .font(.subheadline)

                        Picker(
                            "History limit",
                            selection: Binding(
                                get: { store.historyLimit },
                                set: { store.setHistoryLimit($0) }
                            )
                        ) {
                            Text("25").tag(25)
                            Text("50").tag(50)
                            Text("100").tag(100)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        Text("Expire history")
                            .font(.subheadline)

                        Picker(
                            "Expire history",
                            selection: Binding(
                                get: { store.expirationDays },
                                set: { store.setExpirationDays($0) }
                            )
                        ) {
                            Text("Never").tag(0)
                            Text("24h").tag(1)
                            Text("7d").tag(7)
                            Text("30d").tag(30)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        Text("Pinned items are exempt.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button("Clear Unpinned History") {
                            store.clearHistory()
                        }
                    }

                    settingsGroup("Diagnostics") {

                        Text("Last paste attempt")
                            .font(.subheadline.bold())

                        Text(store.pasteStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)

                        if !store.statusMessage.isEmpty {
                            Text(store.statusMessage)
                                .font(.caption)
                        }
                    }

                    Button("Quit ClipDesk") {
                        NSApplication.shared.terminate(nil)
                    }
                }
            }
        }
    }

    private func settingsGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 10)
        )
    }

    // MARK: - Clipboard row

    private func clipboardRow(
        _ item: ClipboardItem
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {

            Button {
                store.copyItem(item)
            } label: {
                HStack(alignment: .top, spacing: 9) {

                    Image(systemName: item.kind.icon)
                        .foregroundStyle(.secondary)
                        .frame(width: 20)

                    VStack(alignment: .leading, spacing: 6) {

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

                        HStack(spacing: 6) {
                            Text(item.kind.rawValue)
                            Text("·")
                            Text(item.timestamp, style: .relative)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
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
            .foregroundStyle(
                item.isPinned ? Color.accentColor : Color.secondary
            )
            .help(item.isPinned ? "Unpin" : "Pin")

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
            Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 8)
        )
    }
}

import AppKit
import Combine
import Foundation

enum ClipKind: String, Codable {
    case text = "Text"
    case link = "Link"
    case code = "Code"
    case image = "Image"

    var icon: String {
        switch self {
        case .text: return "doc.text"
        case .link: return "link"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .image: return "photo"
        }
    }
}

struct ClipboardItem: Identifiable, Codable {
    var id = UUID()
    var text: String? = nil
    var imageData: Data? = nil
    var timestamp = Date()
    var isPinned = false
    var kind: ClipKind
}

@MainActor
final class ClipboardStore: ObservableObject {

    @Published private(set) var history: [ClipboardItem] = []
    @Published private(set) var persistHistory = false
    @Published private(set) var historyLimit = 50
    @Published var statusMessage = ""

    @Published var isPaused = false {
        didSet {
            lastChangeCount = NSPasteboard.general.changeCount
        }
    }

    private var lastChangeCount = NSPasteboard.general.changeCount
    private var timer: Timer?

    private var storageURL: URL {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        .appendingPathComponent("ClipDesk")
        .appendingPathComponent("history.json")
    }

    init() {
        persistHistory = UserDefaults.standard.bool(
            forKey: "persistHistory"
        )

        let savedLimit = UserDefaults.standard.integer(
            forKey: "historyLimit"
        )

        if [25, 50, 100].contains(savedLimit) {
            historyLimit = savedLimit
        }

        if persistHistory {
            loadHistory()
        }

        timer = Timer.scheduledTimer(
            withTimeInterval: 0.5,
            repeats: true
        ) { [weak self] _ in
            guard let self else { return }

            Task { @MainActor in
                self.checkClipboard()
            }
        }
    }

    // MARK: - Clipboard monitoring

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

        if let data = clipboard.data(forType: .png)
            ?? clipboard.data(forType: .tiff) {

            guard data.count <= 8_000_000 else {
                statusMessage = "Image exceeds 8 MB limit."
                return
            }

            addItem(
                ClipboardItem(imageData: data, kind: .image)
            )

        } else if let text = clipboard.string(forType: .string),
                  !text.isEmpty {

            guard text.utf8.count <= 1_000_000 else {
                statusMessage = "Text exceeds storage limit."
                return
            }

            addItem(
                ClipboardItem(
                    text: text,
                    kind: classify(text)
                )
            )
        }
    }

    // MARK: - Classification

    func classify(_ text: String) -> ClipKind {
        let clean = text.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        if let url = URL(string: clean),
           let scheme = url.scheme,
           ["http", "https"].contains(scheme),
           url.host != nil {
            return .link
        }

        let codeMarkers = [
            "func ", "import ", "def ",
            "class ", "public static",
            "#include", "const ", "return ",
            "struct ", "var ", "let ",
            "@State", "@Published", "@main",
            "VStack {", "HStack {", "ZStack {",
            "print(", "if (", "for (",
            "async ", "guard ", "enum ",
            "protocol ", "extension "
        ]

        if codeMarkers.contains(where: { clean.contains($0) }) {
            return .code
        }

        return .text
    }

    // MARK: - History management

    func addItem(_ item: ClipboardItem) {
        var newItem = item

        if let index = history.firstIndex(where: {
            $0.kind == item.kind &&
            $0.text == item.text &&
            $0.imageData == item.imageData
        }) {
            newItem = history.remove(at: index)
            newItem.timestamp = Date()
        }

        history.insert(newItem, at: 0)

        trimHistory()
        statusMessage = ""
        saveHistory()
    }

    func copyItem(_ item: ClipboardItem) {
        let clipboard = NSPasteboard.general
        clipboard.clearContents()

        if let text = item.text {
            clipboard.setString(text, forType: .string)
        } else if let data = item.imageData,
                  let image = NSImage(data: data) {
            clipboard.writeObjects([image])
        }

        lastChangeCount = clipboard.changeCount
    }

    func togglePin(_ item: ClipboardItem) {
        guard let index = history.firstIndex(where: {
            $0.id == item.id
        }) else { return }

        history[index].isPinned.toggle()
        trimHistory()
        saveHistory()
    }

    func deleteItem(_ item: ClipboardItem) {
        history.removeAll { $0.id == item.id }
        saveHistory()
    }

    func clearHistory() {
        history.removeAll { !$0.isPinned }
        saveHistory()
    }

    func setHistoryLimit(_ limit: Int) {
        historyLimit = limit
        UserDefaults.standard.set(limit, forKey: "historyLimit")

        trimHistory()
        saveHistory()
    }

    private func trimHistory() {
        var count = 0

        history = history.filter { item in
            if item.isPinned {
                return true
            }

            count += 1
            return count <= historyLimit
        }
    }

    // MARK: - Persistent storage

    func setPersistence(_ enabled: Bool) {
        persistHistory = enabled

        UserDefaults.standard.set(
            enabled, forKey: "persistHistory"
        )

        if enabled {
            saveHistory()
        } else {
            do {
                if FileManager.default.fileExists(
                    atPath: storageURL.path
                ) {
                    try FileManager.default.removeItem(
                        at: storageURL
                    )
                }
            } catch {
                statusMessage = "Unable to delete saved history."
            }
        }
    }

    private func saveHistory() {
        guard persistHistory else { return }

        do {
            try FileManager.default.createDirectory(
                at: storageURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let data = try JSONEncoder().encode(history)
            try data.write(to: storageURL, options: .atomic)

        } catch {
            statusMessage = "Unable to save history."
        }
    }

    private func loadHistory() {
        guard FileManager.default.fileExists(
            atPath: storageURL.path
        ) else { return }

        do {
            let data = try Data(contentsOf: storageURL)

            history = try JSONDecoder().decode(
                [ClipboardItem].self,
                from: data
            )

            trimHistory()
        } catch {
            statusMessage = "Unable to load saved history."
        }
    }
}

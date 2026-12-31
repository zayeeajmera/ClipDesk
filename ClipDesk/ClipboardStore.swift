import AppKit
import Combine
import Foundation
import ApplicationServices
import CoreGraphics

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
    @Published private(set) var expirationDays = 0
    @Published private(set) var pasteStatus = "No paste attempt yet"
    @Published var statusMessage = ""

    @Published var autoPasteEnabled = true {
        didSet {
            UserDefaults.standard.set(
                autoPasteEnabled, forKey: "autoPasteEnabled"
            )
        }
    }

    @Published var isPaused = false {
        didSet {
            lastChangeCount = NSPasteboard.general.changeCount
        }
    }

    private var lastChangeCount = NSPasteboard.general.changeCount
    private var timer: Timer?
    private var nextExpirationCheck = Date.distantPast
    private var lastExternalPID: Int32?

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

        expirationDays = UserDefaults.standard.integer(
            forKey: "expirationDays"
        )

        autoPasteEnabled = UserDefaults.standard.object(
            forKey: "autoPasteEnabled"
        ) as? Bool ?? true

        let savedLimit = UserDefaults.standard.integer(
            forKey: "historyLimit"
        )

        if [25, 50, 100].contains(savedLimit) {
            historyLimit = savedLimit
        }

        if persistHistory {
            loadHistory()
        }

        removeExpiredItems()
        trackActiveApplication()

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

    // MARK: - Application tracking

    private func trackActiveApplication() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier !=
                ProcessInfo.processInfo.processIdentifier
        else { return }

        lastExternalPID = app.processIdentifier
    }

    // MARK: - Clipboard monitoring

    func checkClipboard() {
        trackActiveApplication()

        if Date() >= nextExpirationCheck {
            removeExpiredItems()
            nextExpirationCheck = Date().addingTimeInterval(60)
        }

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

            guard data.count <= 8_000_000 else { return }

            addItem(
                ClipboardItem(imageData: data, kind: .image)
            )

        } else if let text = clipboard.string(forType: .string),
                  !text.isEmpty {

            guard text.utf8.count <= 1_000_000 else { return }

            addItem(
                ClipboardItem(text: text, kind: classify(text))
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
            "func ", "import ", "def ", "class ",
            "public static", "#include", "const ",
            "return ", "struct ", "var ", "let ",
            "@State", "@Published", "@main",
            "VStack {", "HStack {", "ZStack {",
            "print(", "if (", "for (", "async ",
            "guard ", "enum ", "protocol ", "extension "
        ]

        return codeMarkers.contains(where: {
            clean.contains($0)
        }) ? .code : .text
    }

    // MARK: - History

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
        saveHistory()
    }

    func copyItem(_ item: ClipboardItem) {
        let clipboard = NSPasteboard.general
        clipboard.clearContents()

        var copied = false

        if let text = item.text {
            copied = clipboard.setString(text, forType: .string)
        } else if let data = item.imageData,
                  let image = NSImage(data: data) {
            copied = clipboard.writeObjects([image])
        }

        lastChangeCount = clipboard.changeCount

        guard copied else {
            pasteStatus = "Unable to copy item."
            return
        }

        pasteStatus = "Item copied."

        if autoPasteEnabled {
            attemptAutoPaste()
        } else {
            pasteStatus = "Copied. Automatic paste disabled."
        }
    }

    func togglePin(_ item: ClipboardItem) {
        guard let index = history.firstIndex(where: {
            $0.id == item.id
        }) else { return }

        history[index].isPinned.toggle()
        removeExpiredItems()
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
            if item.isPinned { return true }

            count += 1
            return count <= historyLimit
        }
    }

    // MARK: - Expiration

    func setExpirationDays(_ days: Int) {
        expirationDays = days

        UserDefaults.standard.set(
            days, forKey: "expirationDays"
        )

        removeExpiredItems()
    }

    private func removeExpiredItems() {
        guard expirationDays > 0 else { return }

        let cutoff = Date().addingTimeInterval(
            -Double(expirationDays) * 86400
        )

        let previousCount = history.count

        history.removeAll {
            !$0.isPinned && $0.timestamp < cutoff
        }

        if history.count != previousCount {
            saveHistory()
        }
    }

    // MARK: - Permissions

    func requestAccessibility() {
        if let url = URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) {
            NSWorkspace.shared.open(url)
        }
    }

    private func hasAccess(
        to app: NSRunningApplication
    ) -> Bool {

        if #available(macOS 27.3, *),
           let identifier = app.bundleIdentifier {

            let options = [
                kAXTrustedCheckOptionTargetBundleIdentifier
                    as String: identifier
            ] as CFDictionary

            return AXIsProcessTrustedWithOptions(options)
        }

        return AXIsProcessTrusted()
    }

    // MARK: - Automatic paste

    private func attemptAutoPaste() {

        guard let pid = lastExternalPID,
              let app = NSRunningApplication(
                processIdentifier: pid
              )
        else {
            pasteStatus = "Failed: No previous application found."
            return
        }

        let appName = app.localizedName ?? "Unknown app"

        pasteStatus = "Target: \(appName)"

        guard hasAccess(to: app) else {
            pasteStatus = "Failed: Permission denied for \(appName)."
            return
        }

        let expectedChangeCount =
            NSPasteboard.general.changeCount

        app.activate(options: [])

        Task { @MainActor [weak self] in

            try? await Task.sleep(for: .milliseconds(500))

            guard let self else { return }

            guard self.autoPasteEnabled,
                  NSPasteboard.general.changeCount ==
                    expectedChangeCount
            else {
                self.pasteStatus = "Cancelled: Clipboard or settings changed."
                return
            }

            guard NSWorkspace.shared.frontmostApplication?
                .processIdentifier == pid
            else {
                self.pasteStatus = "Failed: Could not activate \(appName)."
                return
            }

            let application = AXUIElementCreateApplication(pid)
            var focusedValue: CFTypeRef?

            let result = AXUIElementCopyAttributeValue(
                application,
                kAXFocusedUIElementAttribute as CFString,
                &focusedValue
            )

            guard result == .success,
                  let value = focusedValue,
                  CFGetTypeID(value) == AXUIElementGetTypeID()
            else {
                self.pasteStatus =
                    "Failed: Focus unavailable. AX error \(result.rawValue)."
                return
            }

            let field = value as! AXUIElement

            var roleValue: CFTypeRef?

            AXUIElementCopyAttributeValue(
                field,
                kAXRoleAttribute as CFString,
                &roleValue
            )

            let role = roleValue as? String ?? "Unknown"

            guard ["AXTextField", "AXTextArea"].contains(role) else {
                self.pasteStatus =
                    "Copied only: Focused element is \(role)."
                return
            }

            var subroleValue: CFTypeRef?

            AXUIElementCopyAttributeValue(
                field,
                kAXSubroleAttribute as CFString,
                &subroleValue
            )

            guard subroleValue as? String != "AXSecureTextField"
            else {
                self.pasteStatus = "Skipped: Secure text field."
                return
            }

            var canEdit = false

            for attribute in [
                kAXValueAttribute,
                kAXSelectedTextAttribute
            ] {
                var editable = DarwinBoolean(false)

                if AXUIElementIsAttributeSettable(
                    field, attribute as CFString, &editable
                ) == .success && editable.boolValue {
                    canEdit = true
                }
            }

            guard canEdit else {
                self.pasteStatus = "Copied only: Field isn't editable."
                return
            }

            let source = CGEventSource(
                stateID: .combinedSessionState
            )

            guard let down = CGEvent(
                keyboardEventSource: source,
                virtualKey: 9,
                keyDown: true
            ),
            let up = CGEvent(
                keyboardEventSource: source,
                virtualKey: 9,
                keyDown: false
            ) else {
                self.pasteStatus = "Failed: Cannot create paste event."
                return
            }

            down.flags = .maskCommand
            up.flags = .maskCommand

            guard NSWorkspace.shared.frontmostApplication?
                .processIdentifier == pid,
                NSPasteboard.general.changeCount ==
                    expectedChangeCount
            else {
                self.pasteStatus = "Cancelled: Paste target changed."
                return
            }

            down.postToPid(pid)
            up.postToPid(pid)

            self.pasteStatus = "Paste event sent to \(appName)."
        }
    }

    // MARK: - Storage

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
                    try FileManager.default.removeItem(at: storageURL)
                }
            } catch {
                persistHistory = true
                UserDefaults.standard.set(
                    true, forKey: "persistHistory"
                )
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
                [ClipboardItem].self, from: data
            )

            trimHistory()

        } catch {
            statusMessage = "Unable to load saved history."
        }
    }
}

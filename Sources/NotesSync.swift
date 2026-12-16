import AppKit

/// Saves the quick note into Apple Notes, automatically (a few seconds after
/// you stop typing) or on demand. The same Notes note is updated each time,
/// until you start a new note.
final class NotesSync: ObservableObject {
    @Published var status = ""
    @Published var working = false

    private let d = UserDefaults.standard
    private var work: DispatchWorkItem?
    private let queue = DispatchQueue(label: "notchall.notes")

    var autoSave: Bool {
        get { d.bool(forKey: "notesAutoSave") }
        set {
            d.set(newValue, forKey: "notesAutoSave")
            objectWillChange.send()
            if newValue { saveNow(d.string(forKey: "quickNote") ?? "") }
        }
    }

    /// Id of the Notes note we keep updating.
    private var noteID: String {
        get { d.string(forKey: "notesNoteID") ?? "" }
        set { d.set(newValue, forKey: "notesNoteID") }
    }

    func textChanged(_ text: String) {
        guard autoSave else { return }
        work?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow(text) }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
    }

    /// Next save goes into a brand-new note; the old one stays in Notes.
    func startNewNote() {
        work?.cancel()
        noteID = ""
        status = ""
    }

    func saveNow(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        working = true
        status = "Saving to Notes…"
        let html = Self.html(text)
        let id = noteID
        queue.async { [weak self] in
            let src = """
            tell application id "com.apple.Notes"
                try
                    set n to note id "\(Self.esc(id))"
                    set body of n to "\(Self.esc(html))"
                on error
                    set n to make new note with properties {body:"\(Self.esc(html))"}
                end try
                return id of n
            end tell
            """
            var err: NSDictionary?
            let result = NSAppleScript(source: src)?.executeAndReturnError(&err)
            DispatchQueue.main.async {
                guard let self else { return }
                self.working = false
                if let newID = result?.stringValue, err == nil {
                    self.noteID = newID
                    self.status = "Saved to Notes ✓"
                } else {
                    self.status = "Couldn't save. Allow NotchAll to control Notes in System Settings › Privacy & Security › Automation."
                }
            }
        }
    }

    func openInNotes() {
        let id = noteID
        queue.async {
            let src = id.isEmpty
                ? "tell application id \"com.apple.Notes\" to activate"
                : """
                  tell application id "com.apple.Notes"
                      try
                          show note id "\(Self.esc(id))"
                      end try
                      activate
                  end tell
                  """
            var err: NSDictionary?
            NSAppleScript(source: src)?.executeAndReturnError(&err)
        }
    }

    // MARK: helpers

    /// Plain text -> the simple HTML Notes uses. The first line becomes the title.
    private static func html(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line -> String in
            let safe = line
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            return safe.isEmpty ? "<div><br></div>" : "<div>\(safe)</div>"
        }.joined()
    }

    /// Escape for an AppleScript string literal.
    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}

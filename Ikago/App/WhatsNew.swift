import Foundation
import Observation

/// What the update just installed brought: kept when the person chooses to install (`UpdatePrompt.install`), so the
/// relaunched Ikago can say it was updated (the sidebar's footer card) and show the notes (`WhatsNewSheet`, and
/// Ikago ▸ What's New in Ikago). The notes are the public release notes, so plain preferences hold them.
@MainActor @Observable
final class WhatsNew {
    static let shared = WhatsNew()

    struct Notes: Codable, Equatable {
        let version: String
        let security: Bool
        let chromium: String?
        let notes: [String]

        var summary: UpdateSummary { UpdateSummary(version: version, security: security, chromium: chromium, notes: notes) }
    }

    private static let notesKey = "IkagoUpdateNotes"
    private static let seenKey = "IkagoUpdateNotesSeen"
    private let defaults: UserDefaults
    private let running: String

    /// The notes of the version running now, if an update brought it.
    private(set) var notes: Notes?
    /// The footer card saying Ikago was updated, until the person opens the notes or closes the card.
    private(set) var announces = false

    init(defaults: UserDefaults = .standard,
         running: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") {
        self.defaults = defaults
        self.running = running
        let saved = defaults.data(forKey: Self.notesKey).flatMap { try? JSONDecoder().decode(Notes.self, from: $0) }
        notes = saved?.version == running ? saved : nil
        announces = notes != nil && defaults.string(forKey: Self.seenKey) != running
    }

    /// The update about to install: remembered for the relaunch.
    func remember(_ summary: UpdateSummary) {
        let notes = Notes(version: summary.version, security: summary.security, chromium: summary.chromium, notes: summary.notes)
        if let data = try? JSONEncoder().encode(notes) { defaults.set(data, forKey: Self.notesKey) }
    }

    /// The card is done with: closed, or the notes were opened.
    func dismiss() {
        announces = false
        defaults.set(running, forKey: Self.seenKey)
    }

    #if DEBUG
    /// The driver's `whatsnew` step: sample notes for the running version, announced.
    func showSample(_ notes: Notes?) {
        self.notes = notes
        announces = notes != nil
    }
    #endif
}

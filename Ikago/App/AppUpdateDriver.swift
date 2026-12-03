import AppKit
import Sparkle

/// What an update brings, read from the signed feed: the version, whether it is a security update (Sparkle's critical
/// update, which every Chromium release is), the Chromium it carries, and its changes as Markdown from BUILDS.md.
struct UpdateSummary: Equatable {
    let version: String
    let security: Bool
    let chromium: String?
    let notes: [String]
    /// An update this copy can't install by itself (`<sparkle:informationalUpdate>`): the card offers the download page.
    var downloadPage: URL? = nil

    init(_ item: SUAppcastItem) {
        version = item.displayVersionString
        security = item.isCriticalUpdate
        downloadPage = item.isInformationOnlyUpdate ? item.infoURL : nil
        let text = item.itemDescription ?? ""
        // One bullet per "- " line; an indented line continues the bullet above it.
        var bullets: [String] = []
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if line.first?.isWhitespace == true, !trimmed.hasPrefix("- "), let last = bullets.popLast() {
                bullets.append(last + " " + trimmed)
            } else {
                bullets.append(trimmed.hasPrefix("- ") ? String(trimmed.dropFirst(2)) : trimmed)
            }
        }
        notes = bullets
        let fromFeed = item.propertiesDictionary["ikago:chromium"] as? String
        chromium = fromFeed ?? text.firstMatch(of: /Chromium (\d+(?:\.\d+){1,3})/).map { String($0.1) }
    }

    init(version: String, security: Bool, chromium: String?, notes: [String], downloadPage: URL? = nil) {
        (self.version, self.security, self.chromium, self.notes) = (version, security, chromium, notes)
        self.downloadPage = downloadPage
    }

    /// What kind of update it is, for the card's label.
    var kind: String {
        switch (security, hasFeatures) {
        case (true, true): "Security update & new features"
        case (true, false): "Security update"
        default: "New in Ikago"
        }
    }

    /// The same, short enough for the sidebar's card.
    var shortKind: String {
        switch (security, hasFeatures) {
        case (true, true): "Security & features"
        case (true, false): "Security update"
        default: "New features"
        }
    }

    private var hasFeatures: Bool { notes.contains { !$0.contains("Chromium") } }
}

/// The update card's state (`UpdateCard`), shown in the frontmost window. Each phase keeps the reply Sparkle waits for.
@MainActor @Observable
final class UpdatePrompt {
    enum Phase {
        case checking
        case found(UpdateSummary, downloaded: Bool)
        case downloading(UpdateSummary?, fraction: Double?)
        case installing(UpdateSummary?)
        case upToDate
        case failed(String)
    }

    var phase: Phase?
    #if DEBUG
    /// The driver's `updatecard` step sets it: its screenshots are taken with the window behind others.
    static var presentsInBackground = false
    #endif

    /// The window that was frontmost last (its `ChromeModel`).
    @ObservationIgnored var host: ObjectIdentifier?

    /// The update shows in one window: the frontmost, or while Ikago is in the background, the one that was frontmost
    /// last, so the card stays where it was when the person switches to another app and back.
    func presents(in chrome: ChromeModel, appearsActive: Bool) -> Bool {
        let hasPhase = phase != nil  // read first, so a view that calls this always follows the phase
        #if DEBUG
        if Self.presentsInBackground { return hasPhase }
        #endif
        return hasPhase && (appearsActive || (!NSApp.isActive && host == ObjectIdentifier(chrome)))
    }
    /// An update that was found and not installed (Later on the card): Settings ▸ About keeps offering it.
    var available: UpdateSummary?
    @ObservationIgnored fileprivate var choose: ((SPUUserUpdateChoice) -> Void)?
    @ObservationIgnored fileprivate var cancel: (() -> Void)?
    @ObservationIgnored fileprivate var acknowledge: (() -> Void)?
    @ObservationIgnored fileprivate var relaunch: ((SPUUserUpdateChoice) -> Void)?
    /// Restart was chosen on an update already downloaded: it installs as soon as it is unpacked.
    @ObservationIgnored fileprivate var restartChosen = false
    @ObservationIgnored fileprivate var summary: UpdateSummary?

    /// Update downloads the update in the background and waits, so nothing open is lost: Restart installs it, and so
    /// does quitting Ikago. Restart on an update already downloaded installs and relaunches straight away.
    func install() {
        if let summary = summary ?? available { WhatsNew.shared.remember(summary) }
        if let relaunch { self.relaunch = nil; return relaunch(.install) }
        if case .found(_, downloaded: true) = phase { restartChosen = true }
        choose?(.install)
        choose = nil
    }

    /// The update is downloaded and waits for Restart, or for Ikago to quit.
    var isReady: Bool { if case .found(_, downloaded: true) = phase { true } else { false } }

    /// Later: Sparkle reminds again at a later check. An update already unpacked still installs when Ikago quits.
    func later() {
        choose?(.dismiss)
        relaunch?(.dismiss)
        cancel?()
        acknowledge?()
        clear()
    }

    /// Opens the release page for an update this copy can't install, and dismisses the card.
    func download(_ page: URL) {
        NSWorkspace.shared.open(page)
        later()
    }

    func skip() {
        choose?(.skip)
        available = nil
        clear()
    }

    fileprivate func clear() {
        (choose, cancel, acknowledge, relaunch) = (nil, nil, nil, nil)
        phase = nil
    }
}

/// Ikago's own update interface for Sparkle: the card in the window instead of Sparkle's standard windows. Sparkle still
/// does every check, download, signature verification and install; this only shows them and passes on the answers.
@MainActor
final class AppUpdateDriver: NSObject, SPUUserDriver {
    let prompt = UpdatePrompt()
    private var expected: UInt64 = 0
    private var received: UInt64 = 0

    func present(_ phase: UpdatePrompt.Phase) {
        prompt.phase = phase
        NSApp.requestUserAttention(.informationalRequest)
    }

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        // Release builds turn checks twice a day on in Info.plist; system profiling stays off.
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        prompt.cancel = cancellation
        prompt.phase = .checking
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        AppUpdates.prepareSparkleFolder()
        let summary = UpdateSummary(appcastItem)
        prompt.summary = summary
        prompt.cancel = nil
        prompt.choose = reply
        prompt.restartChosen = false
        prompt.available = summary
        present(.found(summary, downloaded: state.stage != .notDownloaded))
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        prompt.cancel = nil
        prompt.acknowledge = acknowledgement
        prompt.available = nil
        prompt.phase = .upToDate
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        prompt.cancel = nil
        prompt.acknowledge = acknowledgement
        prompt.phase = .failed(error.localizedDescription)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        AppUpdates.prepareSparkleFolder()
        prompt.cancel = cancellation
        (expected, received) = (0, 0)
        prompt.phase = .downloading(prompt.summary, fraction: nil)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) { expected = expectedContentLength }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        guard expected > 0 else { return }
        prompt.phase = .downloading(prompt.summary, fraction: min(1, Double(received) / Double(expected)))
    }

    func showDownloadDidStartExtractingUpdate() { prompt.phase = .installing(prompt.summary) }
    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        AppUpdates.prepareSparkleFolder()  // the installer is about to create its folder there
        prompt.cancel = nil
        if prompt.restartChosen { return reply(.install) }  // the person already chose Restart
        // Waits for Restart. Unanswered, Sparkle installs it when Ikago quits.
        prompt.relaunch = reply
        if let summary = prompt.summary { present(.found(summary, downloaded: true)) }
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        prompt.phase = .installing(prompt.summary)
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
        prompt.available = nil
        prompt.clear()
    }

    func showUpdateInFocus() { NSApp.activate() }

    func dismissUpdateInstallation() { prompt.clear() }
}

import AppKit
import Observation

/// Which Live Folder sheet is open: `folderID` is the live folder whose source is edited, nil for a new one.
struct LiveFolderSheetRequest: Identifiable, Equatable {
    let id = UUID()
    var folderID: String?
}

/// Transient window-chrome state the SwiftUI shell animates: overlays, sidebar peek,
/// and an in-progress tab drag. Not persisted.
@MainActor
@Observable
final class ChromeModel {
    var textPrompt: IntegratedTextPrompt?
    var editFolderID: String?
    /// The Live Folder sheet (`LiveFolderSheet`): a new folder, or Edit Source of one.
    var liveFolderSheet: LiveFolderSheetRequest?
    var liveFolderSubmitRequest = 0
    var showNewSpace = false
    /// The Space whose sheet (`SpaceSheet`, Edit Space) is open.
    var editSpaceID: UUID?
    var spaceSubmitRequest = 0
    /// Manage Spaces (`ManageSpacesCard`). It steps aside while a Space's own sheet is open over it, and comes back after.
    var showManageSpaces = false
    /// The Space just switched to, over the page for a moment (`SpaceCapsuleView`).
    let spaceCapsule = SpaceCapsule()
    /// The quick note over the page (`QuickNoteCard`), and the sticky note that should take the keyboard next.
    var quickNote: QuickNoteSession?
    /// Where the quick note was dragged to, from its place centred under the bars; it opens there again.
    var quickNoteOffset = CGSize.zero
    var focusStickyID: String?
    /// Clear Browsing Data (`ClearDataSheet`), over the window.
    var showClearData = false
    /// Save Page's choices (`SavePageSheet`).
    var showSavePage = false
    /// The Print card (`PrintPageSheet`).
    var showPrintPage = false
    /// The site card (`SiteInfoOverlay`) and where its button was clicked, in the shell's coordinates.
    var showSiteInfo = false
    /// The permission prompt over the page (`PermissionPrompt`); one at a time, queued by the window.
    var permissionPrompt: PermissionPromptItem?
    var siteInfoAnchor = CGPoint(x: 300, y: 40)
    /// Tabs picked together with Shift- or ⌘-click (`TabClick`); empty when one tab is simply open.
    var selectedTabIDs: Set<String> = []
    /// Where the next Shift-click range starts: the tab last clicked.
    @ObservationIgnored var selectionAnchor: String?
    var bookmarkToEdit: Bookmark?
    var hoverCandidateID: String?
    var hoverImage: NSImage?
    var hoverTabID: String?
    var hoverTabAnchor = CGRect.zero
    var previewTabID: String?
    /// Peek growing into its tab: the card moves to `peekTarget` (the page's place, shell coordinates) before the
    /// same live page becomes the tab.
    var peekExpanding = false
    var peekTarget = CGRect.zero
    var showPageAssistant = false
    /// The panel's width, set by dragging its edge (`AssistantPanel`).
    var assistantWidth = AssistantPanel.defaultWidth
    /// What the panel and the Assistant tab talk about: one conversation per window, in memory only.
    let assistant = AssistantChat()
    /// The sidebar's agent card opened in place: the agents and their tabs.
    var showsAgentList = false
    /// The notes of the update on offer (`UpdateNotesSheet`), over the window.
    var showsUpdateNotes = false
    /// The agent card was closed with these agents and approvals: it stays away until something new comes.
    var dismissedAgents: Set<String>?
    /// What's New in Ikago (`WhatsNewSheet`), over the window.
    var showWhatsNew = false
    /// ⌘ is held: tabs show the number ⌘1–⌘9 chooses them by (`TabNumbers`).
    var showsTabNumbers = false
    /// Saved logins under the focused sign-in field (`PasswordSuggestionsPresenter`).
    var passwordSuggestions: PasswordSuggestions?
    /// Saved addresses or cards under a form field (`AutofillSuggestionsView`), and the offer to save one.
    var autofillSuggestions: AutofillSuggestions?
    var autofillSave: AutofillSaveOffer?
    /// "Save password?" after a sign-in (`PasswordSavePresenter`).
    var passwordSave: PasswordSaveOffer?
    /// The page translation in progress or just done (`TranslationCard`, run by `TranslationHost`).
    var translationJob: TranslationJob?
    /// Extensions asking to read the page's website, on the first visit (`ExtensionAccessCard`).
    var extensionAccessOffer: ExtensionAccessOffer?
    var showPalette = false
    /// The command bar is Ikago Home's search field (`HomePage`), not floating over the window.
    var paletteInHome = false
    var showFind = false
    var showDownloads = false
    /// Tabs from the person's other devices (`DevicesDropdown`).
    var showDevices = false
    /// Native popovers (an extension's popup) open over this window; counted by `BrowserWindowController`.
    var nativePopovers = 0

    /// Something floats over the sidebar and the tab row: tabs underneath draw no hover and show no card. The command bar
    /// does, except as Ikago Home's own search field, which covers nothing: the Home tab can still be closed from its ×.
    var coversTabs: Bool {
        showSiteInfo || showDevices || showDownloads || showClearData || showSavePage || showPrintPage || showWhatsNew || showsUpdateNotes || showNewSpace || editSpaceID != nil || showManageSpaces || (showPalette && !paletteInHome)
            || textPrompt != nil || editFolderID != nil || liveFolderSheet != nil || passwordSuggestions != nil || autofillSuggestions != nil || previewTabID != nil || nativePopovers > 0
    }
    /// The two-finger swipe between Spaces: the gesture starts over the sidebar (`SidebarSpaceSwipe`), the Space's list moves.
    let spaceSwipe = SpaceSwipe()

    /// The sidebar's address field is being edited in place (Integrated style).
    var inlineAddress = false
    /// The tab whose address is being edited; switching to another tab ends editing.
    var editingTabID: String?
    /// Collapsed sidebar slid in from the left edge. Gone, nothing is hovered any more: the sidebar's hover never reports
    /// leaving a view that was removed.
    var peeking = false {
        didSet { if !peeking { peekHovered = false } }
    }
    /// The icon sidebar's hover effects (`RailHover`).
    let rail = RailHoverModel()
    /// A sidebar tab is being dragged (drag-to-split targets appear only then).
    var draggingTabID: String?
    /// The Downloads button's frame in the shell's coordinates when it sits in a separately hosted part of the window
    /// (the sidebar, `IsolatedHost`), where the shell can't read its anchor.
    var downloadsButtonFrame: CGRect?
    /// Top Tabs: the address field's frame in the shell's coordinates, for the suggestions under it.
    var addressFieldFrame: CGRect?
    @ObservationIgnored private var peekHide: Task<Void, Never>?
    /// Watches the pointer while a tab's hover card is up (`BrowserWindowController.showTabHover`).
    @ObservationIgnored var hoverWatch: Task<Void, Never>?
    @ObservationIgnored private var dragWatch: Task<Void, Never>?
    /// A tab drag ended with no drop in this window: the tab and where the pointer let go, on screen. The window tears
    /// the tab off into a new window when that is outside every Ikago window (`BrowserWindows.tearOff`).
    @ObservationIgnored var onTabDragEnded: ((String, NSPoint) -> Void)?

    /// Whether `tabID`'s address is being edited in place. Checked per tab, so a tab switched
    /// to mid-edit never shows the field (with the old tab's text) for even a frame.
    func isEditingAddress(of tabID: String?) -> Bool { inlineAddress && editingTabID == tabID }

    /// The pointer is over the revealed sidebar.
    @ObservationIgnored var peekHovered = false
    /// Something in the revealed chrome is in use (typing an address, the downloads list, a tab drag, the icon
    /// sidebar's effects): it stays.
    var holdsPeek: Bool { holdsChrome || rail.holdsSidebar }

    /// The window's own controls are in use (typing an address, the downloads list, a tab drag). Apart from the rail's
    /// effects, which wait for these too: counting themselves, the wider rail would never go back.
    var holdsChrome: Bool {
        inlineAddress || showDownloads || draggingTabID != nil || draggingFolderID != nil
    }

    init() {
        // The icon sidebar's effects reach past a rail that slid in from the edge (a group's island, the wider rail, the
        // grown icons and the name beside them): it stays while they are in use, and slides away once they let go and the
        // pointer is elsewhere.
        rail.holdsChrome = { [weak self] in self?.holdsChrome ?? false }
        rail.isDragging = { [weak self] in self?.draggingTabID != nil || self?.draggingFolderID != nil }
        rail.onRelease = { [weak self] in
            guard let self, self.peeking, !self.peekHovered else { return }
            self.endPeek()
        }
    }

    func peek() {
        peekHide?.cancel()
        peeking = true
    }

    /// Hide the peeked sidebar shortly after the pointer leaves it, unless it is in use.
    func endPeek(after delay: Duration = .milliseconds(350)) {
        peekHide?.cancel()
        peekHide = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, !self.peekHovered, !self.holdsPeek else { return }
            self.peeking = false
        }
    }

    /// Starts a tab drag. SwiftUI reports no drag end, so watch the mouse button instead.
    func beginTabDrag(_ id: String) {
        draggingTabID = id
        // Dragging one selected tab carries the others.
        TabDrag.companions = selectedTabIDs.count > 1 && selectedTabIDs.contains(id) ? Array(selectedTabIDs.subtracting([id])) : []
        dragWatch?.cancel()
        dragWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(60))
                if NSEvent.pressedMouseButtons & 1 == 0 {
                    let released = NSEvent.mouseLocation
                    // Keep drop targets alive until AppKit has delivered the mouse-up drop (a drop here cancels this).
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled, let self else { return }
                    self.draggingTabID = nil
                    self.onTabDragEnded?(id, released)
                    return
                }
            }
        }
    }

    func endTabDrag() {
        dragWatch?.cancel()
        draggingTabID = nil
    }

    /// A group being dragged by its header (`GroupDrag`): its header dims and drop targets for groups show.
    var draggingFolderID: String?

    /// Starts a group drag; like tab drags, the mouse button tells when it ended without a drop.
    func beginFolderDrag(_ id: String) {
        draggingFolderID = id
        dragWatch?.cancel()
        dragWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(60))
                if NSEvent.pressedMouseButtons & 1 == 0 {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    self?.draggingFolderID = nil
                    return
                }
            }
        }
    }

    func endFolderDrag() {
        dragWatch?.cancel()
        draggingFolderID = nil
    }
}

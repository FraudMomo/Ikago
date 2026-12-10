import AppKit
import SwiftUI

/// The whole window below the titlebar: the sidebar, the web content card, and the
/// floating layer (peeked sidebar, command bar, find bar, split targets). One SwiftUI tree,
/// so Liquid Glass samples the page behind it and everything animates together.
struct BrowserRootView: View {
    let state: BrowserState
    let chrome: ChromeModel
    let palette: CommandPaletteModel
    let find: FindBarModel
    let content: NSView
    weak var commands: BrowserCommands?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        let colors = state.palette
        ZStack(alignment: .topLeading) {
            if state.webApp != nil { webAppLayout } else { sidebarLayout }
            if !docksSidebar && state.webApp == nil {
                SidebarPeek(state: state, chrome: chrome, palette: palette, commands: commands)
            }
            RailWideLayers(state: state, chrome: chrome, palette: palette, commands: commands)
            overlays
            IntegratedEditors(state: state, chrome: chrome, commands: commands)
            if chrome.showSiteInfo { SiteInfoOverlay(state: state, chrome: chrome, commands: commands) }
            if chrome.showSavePage || chrome.showPrintPage {
                let mode = Binding<PrintPageSheet.Mode>(
                    get: { chrome.showSavePage ? .save : .print },
                    set: { next in
                        chrome.showSavePage = next == .save
                        chrome.showPrintPage = next == .print
                    }
                )
                ModalBackdrop(isDark: state.isDark).onTapGesture {
                    chrome.showSavePage = false
                    chrome.showPrintPage = false
                }
                PrintPageSheet(state: state, commands: commands, mode: mode) {
                    chrome.showSavePage = false
                    chrome.showPrintPage = false
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
            // An import is about to ask macOS for access: say so first, in the frontmost window.
            if let kind = ImportAccessPrompt.shared.kind {
                ModalBackdrop(isDark: state.isDark)
                ImportAccessSheet(prompt: .shared, kind: kind, colors: state.palette.card)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
            // The card's update, or (from Settings, after Later put the card away) the update still on offer.
            if chrome.showsUpdateNotes, let summary = AppUpdates.shared.prompt.phase.flatMap(UpdatePrompt.summary(of:)) ?? AppUpdates.shared.prompt.available {
                ModalBackdrop(isDark: state.isDark).onTapGesture { chrome.showsUpdateNotes = false }
                UpdateNotesSheet(prompt: AppUpdates.shared.prompt, summary: summary, palette: state.palette) {
                    withAnimation(.ikago) { chrome.showsUpdateNotes = false }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
            if chrome.showWhatsNew, let notes = WhatsNew.shared.notes {
                ModalBackdrop(isDark: state.isDark).onTapGesture { chrome.showWhatsNew = false }
                WhatsNewSheet(notes: notes, palette: state.palette) { chrome.showWhatsNew = false }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
            if chrome.showClearData {
                ModalBackdrop(isDark: state.isDark).onTapGesture { chrome.showClearData = false }
                ClearDataSheet(state: state) { chrome.showClearData = false }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
            if let id = chrome.hoverTabID, let tab = state.tab(id) {
                GeometryReader { geometry in
                    let anchor = chrome.hoverTabAnchor
                    let width = TabPeek.width
                    // Beside the tab (rows in the sidebar), or under it (the Top Tabs row).
                    let below = state.showsSidebarTopTabs && geometry.size.height - anchor.maxY < SidebarTopTabs.height(state)
                    let x = below ? min(max(8, anchor.minX), geometry.size.width - width - 8)
                        : anchor.maxX + width + 12 < geometry.size.width ? anchor.maxX + 8 : max(8, anchor.minX - width - 8)
                    let y = below ? geometry.size.height - anchor.minY + 6
                        : max(8, min(geometry.size.height - TabPeek.maxHeight, geometry.size.height - anchor.maxY))
                    TabPeek(tab: tab, commands: commands, image: chrome.hoverImage)
                        .modalSurface(state.palette, radius: Radius.card)
                        .offset(x: x, y: y)
                        .id(id).transition(.opacity.combined(with: .scale(scale: 0.98)))
                }.allowsHitTesting(false)
            }
            if chrome.previewTabID != nil, let page = commands?.peekContent {
                Color.black.opacity(chrome.peekExpanding ? 0 : state.isDark ? 0.35 : 0.22)
                    .contentShape(Rectangle())
                    .onTapGesture { commands?.closePeek() }
                    .transition(.opacity)
                GeometryReader { geometry in
                    let rect = chrome.peekExpanding ? LivePeekPanel.frame(around: chrome.peekTarget)
                        : LivePeekPanel.frame(in: geometry.size)
                    LivePeekPanel(page: page, tab: commands?.peekTab, commands: commands, colors: state.palette,
                                  expanding: chrome.peekExpanding, finalPageSize: chrome.peekTarget.size)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92)).combined(with: .offset(y: 16)))
            }
            TranslationHost(chrome: chrome)
            // Cards that come and go at the top right, stacked: an update, save password, translation, extension access.
            VStack(alignment: .trailing, spacing: 10) {
                // Agents at work in this window's tabs: the sidebar's footer card shows them when it can.
                if !state.showsSidebarFooter, !chrome.peeking, AgentPill.isShown(state: state, chrome: chrome) {
                    AgentPill(state: state, chrome: chrome, colors: state.palette, floating: true)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                // A page on Chromium has media it can't play: the sidebar's footer card shows it when it can.
                if !state.showsSidebarFooter, !chrome.peeking, let suggestion = state.engineSuggestion {
                    EngineSuggestionCard(state: state, suggestion: suggestion, colors: state.palette.card, commands: commands, floating: true)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                // The update card shows in one window (`UpdatePrompt.presents`); an update on offer is the sidebar's footer
                // card instead, when the sidebar has one.
                if AppUpdates.shared.prompt.presents(in: chrome, appearsActive: appearsActive), let phase = AppUpdates.shared.prompt.phase,
                   !(state.showsSidebarFooter && phase.livesInFooter) {
                    UpdateCard(prompt: AppUpdates.shared.prompt, phase: phase, palette: state.palette)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                // After Ikago quit unexpectedly: report it?
                if CrashReports.shared.asking {
                    CrashReportCard(reports: .shared, colors: state.palette.card)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if appearsActive, PasswordExportReminder.shared.showing, AppUpdates.shared.prompt.phase == nil {
                    PasswordExportReminderCard(reminder: .shared, state: state, commands: commands)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if let offer = chrome.passwordSave {
                    PasswordSaveCard(offer: offer, colors: state.palette.card).id(offer.id)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if let offer = chrome.autofillSave {
                    AutofillSaveCard(offer: offer, colors: state.palette.card).id(offer.id)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if let job = chrome.translationJob {
                    TranslationCard(job: job, colors: state.palette.card,
                                    remember: { (commands as? BrowserWindowController)?.rememberTranslationTarget($0) },
                                    showOriginal: { (commands as? BrowserWindowController)?.showOriginal() },
                                    close: { (commands as? BrowserWindowController)?.closeTranslation() })
                        .id(job.id)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if let offer = chrome.extensionAccessOffer {
                    ExtensionAccessCard(offer: offer, colors: state.palette.card,
                                        reload: { (commands as? BrowserWindowController)?.reloadForExtensionAccess(offer) },
                                        close: { ExtensionAccessPresenter.shared.notNow(offer, in: chrome) })
                        .padding(.top, offer.paneInset.top).padding(.trailing, offer.paneInset.trailing)
                        .id(offer.id)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            // Top Tabs: under the tab row and the address bar, not over the address bar's controls.
            .padding(.top, state.showsSidebarTopTabs ? SidebarTopTabs.height(state) + state.tabsToolbarHeight + 12 : 56)
            // Beside the page assistant when it is open, not under it.
            .padding(.trailing, 16 + pageAssistantWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            if let suggestions = chrome.autofillSuggestions {
                GeometryReader { geometry in
                    let frame = suggestions.frame(in: geometry.size)
                    AutofillSuggestionsView(suggestions: suggestions, colors: state.palette.card)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
                .id(suggestions.id)
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
            if let suggestions = chrome.passwordSuggestions {
                GeometryReader { geometry in
                    let frame = suggestions.frame(in: geometry.size)
                    PasswordSuggestionsView(suggestions: suggestions, colors: state.palette.card)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
                .id(suggestions.id)
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
            if showsAssistantPanel {
                GeometryReader { geometry in
                    AssistantPanel(state: state, chrome: chrome, commands: commands, maxWidth: geometry.size.width / 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onChange(of: state.browserPreferences.pageIntelligence) { _, enabled in
            if enabled != true { chrome.showPageAssistant = false; chrome.assistant.clear() }
        }
        // The assistant talks about the tab in front, or the one before its own page.
        .onChange(of: [state.activeTabID, state.activeTab?.url], initial: true) { chrome.assistant.follow(state.activeTab) }
        .onChange(of: state.activeTabID) { _, _ in if !chrome.peekExpanding { commands?.closePeek() }; chrome.hoverTabID = nil; chrome.showClearData = false; chrome.showSavePage = false; chrome.showPrintPage = false; chrome.showSiteInfo = false; chrome.translationJob = nil; chrome.extensionAccessOffer = nil; PasswordSuggestionsPresenter.shared.dismiss(); AutofillSuggestionsPresenter.shared.dismiss() }
        // Every way of switching Spaces ends here: the capsule names the one the window is now in.
        .onChange(of: state.activeSpaceID) { _, _ in chrome.spaceCapsule.show(state.activeSpace, colors: state.palette) }
        .onChange(of: chrome.inlineAddress) { _, editing in if editing { chrome.hoverTabID = nil } }
        // The window in front is where an update shows, and where it stays while Ikago is in the background.
        .onChange(of: appearsActive, initial: true) { _, active in if active { AppUpdates.shared.prompt.host = ObjectIdentifier(chrome) } }
        // The update went (installed, cancelled, or Sparkle put it away): its notes go with it.
        .onChange(of: AppUpdates.shared.prompt.phase == nil) { _, gone in if gone { chrome.showsUpdateNotes = false } }
        .animation(reduceMotion ? nil : .ikago, value: chrome.showsUpdateNotes)
        .animation(reduceMotion ? nil : .ikago, value: chrome.quickNote?.id)
        .animation(reduceMotion ? nil : .ikago, value: chrome.showClearData)
        .animation(reduceMotion ? nil : .ikago, value: chrome.showSavePage)
        .animation(reduceMotion ? nil : .ikago, value: chrome.showPrintPage)
        .animation(reduceMotion ? nil : .ikagoQuick, value: chrome.showSiteInfo)
        .animation(reduceMotion ? nil : .ikago, value: chrome.textPrompt?.id)
        .animation(reduceMotion ? nil : .ikago, value: chrome.editFolderID)
        .animation(reduceMotion ? nil : .ikago, value: chrome.liveFolderSheet?.id)
        .animation(reduceMotion ? nil : .ikago, value: chrome.showNewSpace)
        .animation(reduceMotion ? nil : .ikago, value: chrome.editSpaceID)
        .animation(reduceMotion ? nil : .ikago, value: chrome.showManageSpaces)
        .animation(reduceMotion ? nil : .ikago, value: showsAssistantPanel)
        .animation(reduceMotion ? nil : .ikagoQuick, value: chrome.passwordSuggestions?.id)
        .animation(reduceMotion ? nil : .ikago, value: chrome.passwordSave?.id)
        .animation(reduceMotion ? nil : .ikagoQuick, value: chrome.autofillSuggestions?.id)
        .animation(reduceMotion ? nil : .ikago, value: chrome.autofillSave?.id)
        .animation(reduceMotion ? nil : .ikago, value: state.engineSuggestion)
        .environment(\.chromeModel, chrome)
        .recordLayout("shell")
        .overlayPreferenceValue(DownloadsAnchorKey.self) { anchors in
            // The sidebar's Downloads button reports its frame from the sidebar's own host.
            GeometryReader { geometry in
                let toolbar = anchors.toolbar.map { geometry[$0] } ?? chrome.downloadsButtonFrame
                DownloadFeedbackOverlay(toolbar: toolbar, page: anchors.page.map { geometry[$0] },
                                        colors: state.palette, content: content)
                if chrome.showDownloads { DownloadsDropdownOverlay(state: state, chrome: chrome, anchor: toolbar, commands: commands) }
                if chrome.showDevices { DevicesDropdownOverlay(state: state, chrome: chrome, anchor: anchors.devices.map { geometry[$0] }) }
            }
        }
        .onChange(of: state.activeTabID) { _, _ in chrome.showDownloads = false; chrome.showDevices = false }
        .animation(reduceMotion ? nil : .ikagoQuick, value: chrome.showDownloads)
        .animation(reduceMotion ? nil : .ikagoQuick, value: chrome.showDevices)
        // The floating address bar and the sidebar's suggestions ease in and out; typing is never delayed by it.
        .animation(reduceMotion ? nil : .ikago, value: chrome.showPalette)
        .animation(reduceMotion ? nil : .ikago, value: showsSidebarSuggestions)
        .animation(reduceMotion ? .easeInOut(duration: 0.12) : SidebarSlide.animation, value: state.sidebarVisible)
        .animation(reduceMotion ? .easeInOut(duration: 0.12) : SidebarSlide.animation, value: state.sidebarIsRail)
        .animation(revealAnimation, value: chrome.peeking)
        .animation(nil, value: state.isFullScreen)
        .onChange(of: chrome.showDownloads) { _, shown in
            if !shown { DownloadCenter.shared.dismissToolbarButton() }
        }
        .environment(\.colorScheme, colors.isDark ? .dark : .light)
        .glassButtons(colors.glass)
        .tint(colors.accent)
        .sheet(item: Binding(get: { chrome.bookmarkToEdit }, set: { chrome.bookmarkToEdit = $0 })) { bookmark in
            BookmarkEditor(state: state, bookmark: bookmark)
        }
    }


    /// The margin around the page card (`BrowserState.pageMargin`): none in web apps and full screen.
    var inset: CGFloat { state.pageMargin }
    /// The sidebar sits beside the page in its Full or Icons form, in full screen too; Hidden slides in over it.
    var docksSidebar: Bool { state.sidebarVisible }
    /// Revealed chrome arrives with a soft spring and leaves a little quicker.
    private var revealAnimation: Animation? {
        reduceMotion ? .easeInOut(duration: 0.15) : chrome.peeking ? .spring(duration: 0.22, bounce: 0) : .smooth(duration: 0.16)
    }
    var sidebarShownWidth: CGFloat { state.sidebarIsRail ? BrowserState.sidebarRailWidth : state.sidebarWidth }
    /// Width the sidebar takes before the page starts (0 without a visible sidebar).
    private var pageLeadingOffset: CGFloat {
        docksSidebar ? sidebarShownWidth + CGFloat(state.sidebarGap) : 0
    }

    /// The panel shows while Page assistance is on, except on the Assistant tab, which is the assistant itself.
    private var showsAssistantPanel: Bool {
        chrome.showPageAssistant && state.browserPreferences.pageIntelligence == true
            && state.activeTab.flatMap { InternalPage(url: $0.url) } != .assistant
    }

    var pageAssistantWidth: CGFloat { showsAssistantPanel ? chrome.assistantWidth : 0 }

    /// Everything across the window beside the page: the sidebar, the margins and the page assistant.
    private var pageSideChrome: CGFloat {
        pageLeadingOffset + (docksSidebar ? 0 : inset) + inset + pageAssistantWidth
    }

    /// Everything above and below the page: the Top Tabs rows or the address bar above the page, and the margins below
    /// the card and above it (above its bar, when it has one; in Top Tabs the tab row is above it).
    private var pageVerticalChrome: CGFloat {
        var chrome = state.showsSidebarTopTabs ? inset : inset * 2
        if state.showsSidebarTopTabs {
            chrome += SidebarTopTabs.height(state)
            if !state.showsPaneBars { chrome += state.tabsToolbarHeight }
            if state.showsBookmarksBar { chrome += TopBookmarksBar.height }
        }
        if state.showsPageBarAbove { chrome += state.tabsToolbarHeight }
        return chrome
    }

    /// The page itself, inside its card: the Sidebar layout's (`contentCard`) or Top Tabs' (`topTabsCard`).
    var pageView: some View {
        ContentHost(view: content, state: state, chrome: CGSize(width: pageSideChrome, height: pageVerticalChrome),
                    coveredLeadingEdge: chrome.rail.widePanelFrame?.maxX)
            .anchorPreference(key: DownloadsAnchorKey.self, value: .bounds) { DownloadAnchors(page: $0) }
            .recordLayout("content")
            .overlay { SplitDropOverlay(state: state, chrome: chrome) }
            .overlay { StickyNotesLayer(state: state, chrome: chrome, commands: commands) }
            .overlay(alignment: .bottom) { agentBar }
            .overlay(alignment: .top) { SpaceCapsuleView(capsule: chrome.spaceCapsule, colors: state.palette) }
    }

    /// A tab an agent drives: its bar at the foot of the page card, centred on it, so the sidebar and the page assistant
    /// beside the card are never under it. It is gone while the agent rests (back when it acts again).
    @ViewBuilder private var agentBar: some View {
        if let id = state.activeTabID, AgentActivity.shared.drives(id), !AgentActivity.shared.isResting(id) {
            AgentBar(tabID: id, colors: state.palette)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    /// The Sidebar layout's page card, in its margins.
    var contentCard: some View {
        pageView
            .padding(.trailing, pageAssistantWidth)
            // Under the address bar above the page (which holds the margin above the card), the page meets the bar directly.
            .padding(.top, state.pageHasTopBar ? 0 : inset)
            .padding([.trailing, .bottom], inset)
            // The window's margins around the page move the window in every layout (the page itself is on top).
            .background(WindowDragArea())
    }

    private var showsSidebarSuggestions: Bool {
        chrome.isEditingAddress(of: state.activeTabID)
            && (!palette.suggestions.isEmpty || palette.error != nil)
    }

    @ViewBuilder private var overlays: some View {
        // A site's permission request, over its own tab's page, centred on the page under the bars.
        if let item = chrome.permissionPrompt, item.tabID == state.activeTabID {
            PermissionPrompt(item: item, state: state) { commands?.finishPermission($0) }
                .id(item.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 64)
                .padding(.leading, pageLeadingOffset)
                .transition(.scale(scale: 0.96, anchor: .top).combined(with: .opacity))
        }
        // The quick note, opening centred on the page under the bars, where it may be dragged within the window.
        if let session = chrome.quickNote {
            GeometryReader { room in
                QuickNoteCard(session: session, state: state, chrome: chrome, area: room.size, commands: commands)
                    .id(session.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, QuickNoteCard.top)
            }
            .padding(.leading, pageLeadingOffset)
            .transition(.scale(scale: 0.96, anchor: .top).combined(with: .opacity))
        }
        // Over Ikago Home the command bar is the page's own search field (`HomePage`).
        if chrome.showPalette && !(state.activeTabIsHome && palette.docksInHome) {
            Color.black.opacity(state.isDark ? 0.25 : 0.08)
                .ignoresSafeArea()
                .onTapGesture { palette.onDismiss() }
                .transition(.opacity)
            CommandPaletteView(model: palette, colors: state.palette, commands: commands)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 110)
                .padding(.leading, pageLeadingOffset)  // centred on the page, not the window
                .transition(.scale(scale: 0.96, anchor: .top).combined(with: .opacity))
        }
        if showsSidebarSuggestions, state.pageHasTopBar, let field = chrome.addressFieldFrame {
            // Hanging from the address bar above the page, at least wide enough to read.
            let width = max(field.width, 460)
            SuggestionList(model: palette, colors: state.palette)
                .frame(width: width)
                .padding(.leading, max(8, field.midX - width / 2))
                .padding(.top, field.maxY + 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.scale(scale: 0.98, anchor: .top).combined(with: .opacity))
        } else if showsSidebarSuggestions {
            // Under the sidebar's address field.
            SuggestionList(model: palette, colors: state.palette)
                .frame(width: 520)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 92)
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.scale(scale: 0.98, anchor: .topLeading).combined(with: .opacity))
        }
        if chrome.showFind {
            VStack(alignment: .trailing, spacing: 8) {
                FindBarView(model: find, colors: state.palette.card)
                if find.allTabs {
                    TabFindResultsView(model: find, state: state, colors: state.palette.card)
                        .transition(.scale(scale: 0.98, anchor: .topTrailing).combined(with: .opacity))
                }
            }
            .animation(.ikagoQuick, value: find.allTabs)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, state.showsSidebarTopTabs ? SidebarTopTabs.height(state) + state.tabsToolbarHeight + 12
                         : state.showsPageBarAbove ? inset + state.tabsToolbarHeight + 12 : 20)
                .padding(.trailing, 20)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

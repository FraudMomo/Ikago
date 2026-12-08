import Foundation

extension BrowserState {
    /// `main` as it looks in Space `space`, so a swipe can draw that Space's list beside the real one (`SpaceSwipe`). It
    /// shares `main`'s tabs, so titles, icons and badges stay live. Read-only: it never saves, changes nothing on the tabs
    /// it shares, and nothing in it is a visit to a tab.
    convenience init(previewing space: UUID, of main: BrowserState) {
        self.init(store: SessionStore(directory: FileManager.default.temporaryDirectory.appending(path: "IkagoPreview-\(UUID())")))
        isFrozen = true
        isPreview = true
        // The preferences first: their change rewrites the layouts, which are copied after them.
        browserPreferences = main.browserPreferences
        colorMode = main.colorMode
        systemIsDark = main.systemIsDark
        sidebarWidth = main.sidebarWidth
        chromeLayout = main.chromeLayout
        otherChromeLayout = main.otherChromeLayout
        sidebarVisible = main.sidebarVisible
        isFullScreen = main.isFullScreen
        spaces = main.spaces
        folders = main.folders
        tabs = main.tabs
        splits = main.splits
        splitLayout = main.splitLayout
        lastActiveTab = main.lastActiveTab
        // Set directly, not by `switchSpace`: choosing a tab there would rewrite the shared tabs' links.
        activeSpaceID = space
        activeTabID = main.tabShownOnSwitch(to: space)
    }

    /// The tab a Space shows as a swipe brings it in: the one last open there, else its first tab among the loose ones.
    func tabShownOnSwitch(to space: UUID) -> String? {
        lastActiveTab[space].flatMap { id in tabs.first { $0.id == id && $0.spaceID == space }?.id }
            ?? tabs.first { $0.spaceID == space && !$0.pinned }?.id
    }
}

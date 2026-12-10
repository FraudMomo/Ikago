#if DEBUG
import AppKit
import SwiftUI

/// Test-driver actions that run a check suite, seed a fixture, measure a probe or render Settings.
extension TestDriver {
    /// Returns false for an action this file doesn't know.
    static func performCheck(_ action: String, _ arg: String, _ c: BrowserWindowController) async -> Bool {
        let state = c.state
        switch action {
        case "pinassistantchecks": await PinAssistantChecks.run(c)
        case "assistantchatchecks": await AssistantChatChecks.run(c, base: arg)  // <fixture server address>
        case "refinementchecks": await InteractionRefinementChecks.run(c, base: arg)
        case "sidebarvisibilitychecks": await SidebarVisibilityChecks.run(c)
        case "featurebatchchecks": await FeatureBatchChecks.run(c)
        case "nestedgroupchecks": NestedGroupChecks.run(c)
        case "shortcutchecks": ShortcutChecks.run(c)
        case "assistantdemo": await AssistantChatChecks.demo(c, question: arg)  // <question>: the chat panel answering about this Space's tabs
        case "livefolderchecks": await LiveFolderChecks.run(c, base: arg)  // <fixture server address>/live-folders
        case "livefolderdemo": await LiveFolderChecks.demo(c, base: arg)  // <fixture server address>/live-folders: a feed folder, a GitHub one and a failing one, for windowshots
        case "livefoldersheet": LiveFolderChecks.sheet(c, edit: arg == "edit")  // the Live Folder sheet: new, or Edit Source of the GitHub folder
        case "noteschecks": await NotesChecks.run(c, base: arg)  // <fixture server address>
        case "notesdemo": NotesChecks.seed(c)  // notes on a board, and two stuck on the page in front, for screenshots
        case "quicknotedemo": await NotesChecks.quickDemo(c, text: arg)  // <text>: the quick note, written in
        case "outlinechecks": OutlineChecks.run(c)
        case "outlinedragchecks": await OutlineDragChecks.run(c)
        case "raildragchecks": await OutlineDragChecks.run(c, rail: true)
        case "outlinestresschecks": await OutlineStressChecks.run(c, rail: false)
        case "railstresschecks": await OutlineStressChecks.run(c, rail: true)
        case "outlinedropchecks": await OutlineDropChecks.run(c)
        case "raildropchecks": await OutlineDropChecks.run(c, rail: true)
        case "outlinebugchecks": await OutlineBugChecks.run(c)
        case "pinsabovegridchecks": await PinsAboveGridChecks.run(c)
        case "chromelayoutchecks": ChromeLayoutChecks.run()
        case "toolpinchecks": await ToolPinChecks.run(c)
        case "railbugchecks": await OutlineBugChecks.run(c, rail: true)
        case "sidebardrag":  // <seed>: one random drag in the sidebar's list, when it is on screen (crash walks)
            await OutlineDragRig(c)?.randomDrag(seed: UInt64(arg) ?? 1)
        case "reopenchecks": ReopenChecks.run(c)
        case "spacecapsulechecks": await SpaceCapsuleChecks.run(c)
        case "spaceswipechecks": await SpaceSwipeChecks.run(c, base: arg)
        case "chatschecks": await ChatsChecks.run(c)
        case "chatsdemo": ChatsChecks.demo(c, arg)  // <full|rail|top[,tabrow]>[,top|above|bottom][,folded][,hidden]: eight sleeping chats, for windowshots
        case "attentionchecks": await AttentionChecks.run(c, base: arg)
        case "watchchecks": await WatchChecks.run(c, base: arg)
        case "watchdemo": await WatchChecks.demo(c, base: arg)  // a watched tab with a change dot, for windowshots
        case "attentiondemo": AttentionChecks.demo(c, news: arg == "news")  // tabs with each kind of news, for windowshots: open them, then "news"
        case "settingsshot":
            // settingsshot:<category>|<dark or light>|<file.png>[|<width>]: renders Settings to an image.
            let parts = arg.split(separator: "|").map(String.init)
            if parts.count >= 3, let category = SettingsCategory(rawValue: parts[0]) {
                let width = parts.count > 3 ? CGFloat(Double(parts[3]) ?? 1120) : 1120
                state.settingsCategory = category
                state.colorMode = parts[1] == "dark" ? .dark : .light
                await render(InternalPageView(page: .settings, state: state), size: NSSize(width: width, height: 1400), to: parts[2])
            }
        case "welcomeshot":
            // welcomeshot:<step 0…3>|<dark or light>|<file.png>: renders one step of the welcome page.
            let parts = arg.split(separator: "|").map(String.init)
            if parts.count >= 3, let index = Int(parts[0]), WelcomeStep.allCases.indices.contains(index) {
                state.colorMode = parts[1] == "dark" ? .dark : .light
                let page = WelcomePage(state: state, tabID: nil, initialStep: WelcomeStep.allCases[index])
                    .environment(\.colorScheme, state.palette.isDark ? .dark : .light)
                await render(page, size: NSSize(width: 900, height: 640), to: parts[2])
            }
        case "mediademo": await MediaIslandDemo.run(c)
        case "sidebarprobe": await SidebarToggleProbe.run(c)
        case "islandprobe": await GroupDisclosureProbe.shared.runIsland(c)
        case "mediafullscreenchecks": await MediaFullscreenChecks.run(c)
        case "fullscreenescapechecks": await FullscreenEscapeChecks.run(c)
        case "devtoolsdockchecks": await DevToolsDockChecks.run(c)  // a Chromium page in front
        case "mediadetectionchecks": await MediaDetectionChecks.run(c)
        case "performancechecks": await PerformanceChecks.run(c)
        case "resourcechecks": await TabMemoryChecks.run(c, base: arg)
        case "downloadpopupchecks": await DownloadPopupChecks.run(c)
        case "downloadchecks": await DownloadChecks.run(c, base: arg)
        case "backgroundtabchecks": await BackgroundTabChecks.run(c, base: arg)
        case "extensionstoragechecks": await ExtensionStorageChecks.run(c, phase: arg.isEmpty ? "cycle" : arg)
        case "chromechecks": await ChromeExtensionChecks.run(c)
        case "importdemo":
            do { try OneClickImportChecks.fixture(home: SessionStore.testDirectory.appending(path: "ImportSources")) } catch { print("IKTEST importdemo FAIL \(error)") }
            await state.importer.refresh()
        case "importfixture":  // sample browser profiles for screenshots of the import lists
            try? OneClickImportChecks.fixture(home: SessionStore.testDirectory.appending(path: "ImportSources"))
            await state.importer.refresh()
        case "importaccessdemo":
            do {
                let home = SessionStore.testDirectory.appending(path: "ImportSources")
                try OneClickImportChecks.fixture(home: home)
                let profile = home.appending(path: "Library/Application Support/Google/Chrome/Profile 2")
                for file in ["Bookmarks", "Cookies", "Sessions"] {
                    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: profile.appending(path: file).path)
                }
                await state.importer.refresh()
                if let source = state.importer.profiles.first(where: { $0.directory == profile }) {
                    await state.importer.importProfile(source, into: state)
                }
            } catch { print("IKTEST importaccessdemo FAIL \(error)") }
        case "importfirst":
            if let source = state.importer.profiles.first(where: { $0.browser == "Google Chrome" && $0.preferred }) {
                await state.importer.importProfile(source, into: state)
                print("IKTEST oneclick \(state.importer.result ?? "nil")")
            }
        case "groupdemo":
            do {
                let tabs = try ChromiumSessionParser.read(ChromiumGroupFixture.grouped(), groupNamespace: "Visual fixture")
                _ = await state.applyImport(BrowserImportData(tabs: tabs), selection: ImportSelection(), to: state.activeSpaceID)
            } catch { print("IKTEST groupdemo FAIL \(error)") }
        case "importchecks": await BrowserImportChecks.run(c)
        case "mediaparserchecks": MediaParserChecks.run(iterations: Int(arg) ?? 4000)
        case "homephotochecks": await HomePhotoChecks.run(base: arg)
        case "homegreetingchecks": HomeGreetingChecks.run(c)
        case "linkstatuschecks": await LinkStatusChecks.run(c)
        case "findalltabs":  // <text>: the find bar open on All Tabs, searching for text (screenshots)
            c.showFindBar(); c.find.text = arg; c.find.allTabs = true
        case "readinglater":  // adds the active tab to the Reading List (screenshots)
            if let tab = c.state.activeTab { c.state.addToReadingList(tab) }
        case "readinglistchecks": await ReadingListChecks.run(c, base: arg)
        case "findtabschecks": await FindInTabsChecks.run(c, base: arg)
        case "viewsourcechecks": await ViewSourceChecks.run(c, base: arg)
        case "signinchecks": await SignInPromptChecks.run(c, base: arg)
        case "printchecks": await PrintChecks.run(c, base: arg)
        case "historystorechecks": await HistoryStoreChecks.run()
        case "parserfuzzchecks": ParserFuzzChecks.run(iterations: Int(arg) ?? 3000)
        case "newtabfocuschecks": await NewTabFocusChecks.run(c, base: arg)
        case "bookmarkdemo": BookmarkBarChecks.seed(c)
        case "bookmarkbarchecks": await BookmarkBarChecks.run(c)
        case "bookmarkschecks": await BookmarksChecks.run(c, shots: arg)  // [<dir>]: also saves screenshots of the page there
        case "storebridgechecks": await StoreBridgeChecks.run(c)
        case "groupseed": GroupDisclosureProbe.seed(c, perGroup: Int(arg) ?? 8)
        case "groupprobe":  // <group number>[,<scroll fraction 0…1>]
            let p = arg.split(separator: ",").map(String.init)
            await GroupDisclosureProbe.shared.run(c, group: Int(p.first ?? "") ?? 1, scrollTo: p.count > 1 ? Double(p[1]) : nil)
        case "groupsmotionprobe":  // <show|fold|unfold>,<x>,<top>,<bottom>,<captures>,<red of a group's pill>[,<folder for the captures>]: where the pills are drawn, capture by capture
            let parts = arg.split(separator: ",").map(String.init), p = parts.dropFirst().compactMap { Int($0) }
            if p.count >= 5 {
                let samples = await GroupsShowProbe.record(c, doing: GroupsMotionChecks.change(parts[0], state), column: p[0], rows: p[1]...p[2], captures: p[3],
                                                           saveTo: parts.count > 6 ? parts[6] : nil)
                for sample in samples {
                    print("IKTEST motionprobe t=\(Int(sample.time)) " + GroupsShowProbe.runs(sample.column, lit: p[4]).map { "\($0.lowerBound + p[1])-\($0.upperBound + p[1])" }.joined(separator: " "))
                }
            }
        case "groupsmotionchecks": await GroupsMotionChecks.run(c)
        case "layoutdemo": LayoutChecks.seed(c)
        case "sizingchecks": await LayoutChecks.run(c)
        case "hiddenreachchecks": await HiddenReachChecks.run(c)
        case "transitionchecks": await TransitionChecks.run(c)
        case "overlayhoverchecks": await OverlayHoverChecks.run(c)
        case "pagekeychecks": await PageKeyChecks.run(c)
        case "layoutmetrics": LayoutChecks.dump(c)
        case "splitinteractionchecks":
            await SplitInteractionChecks.run(c)
            // Fixture cleanup restores the original layout; let its transition finish
            // before subsequent native-scroll geometry checks start.
            try? await Task.sleep(for: .milliseconds(500))
        case "tabanimationchecks": await TabAnimationChecks.run()
        case "securitychecks": await SecurityChecks.run(c, base: arg)
        case "applinkchecks": await ExternalLinkChecks.run(c, base: arg)
        case "privacychecks": await PrivacyChecks.run(c, base: arg)
        case "safetychecks": await SafetyChecks.runAlone(c)
        case "datapersistencechecks": await WebsiteDataPersistenceChecks.run(c, arg: arg)
        case "defaultbrowserchecks": await DefaultBrowserChecks.run()
        case "autocompletechecks": await AutocompleteChecks.run()
        case "addresstypingchecks": await AddressTypingChecks.run(c)
        case "safariscanchecks": await SafariExtensionScanChecks.run()
        case "shiftpeekchecks": await ShiftClickPeekChecks.run(c, base: arg)
        case "pagegrabchecks": await PageGrabChecks.run(c, base: arg)
        case "extensionaccesschecks": await ExtensionAccessChecks.run(c, base: arg)
        case "tabplacementchecks": await TabPlacementChecks.run()
        case "spacemovechecks": SpaceMoveChecks.run()
        case "glasslaunchchecks": await GlassLaunchChecks.run(c)
        case "glasslevelchecks": await GlassLevelChecks.run(c)
        case "spacebarchecks": await SpaceBarChecks.run(c)
        case "animationprobe": await AnimationProbe.run(c, only: arg)  // [<phase>]: one phase only
        case "sidebarmotionchecks": await SidebarMotionChecks.run(c, base: arg)
        case "sidebartimeline": await SidebarMotionProbe.timeline(c, only: arg)  // [hide|to-icons|assistant]
        case "addressprobe": await SidebarMotionProbe.addressSwitch(c, toggles: Int(arg.split(separator: ",").first ?? "") ?? 4, animated: !arg.contains("noanim"))  // <toggles>[,noanim]
        case "sidebarrapid": await SidebarMotionProbe.rapid(c)
        case "sidebarshots": await SidebarMotionProbe.shots(c, arg: arg)  // <folder>[,<ms>…]: window images mid-motion
        case "chromiumremovalchecks": await ChromiumRemovalChecks.run()
        case "siteenginespreview":  // <open list ids, comma separated>|<search text>: how the next settingsshot of Engine by Site looks
            let parts = arg.components(separatedBy: "|")
            SiteEnginesSection.previewOpen = Set(parts[0].split(separator: ",").map(String.init))
            SiteEnginesSection.previewQuery = parts.count > 1 ? parts[1] : ""
        case "siteenginelistchecks": await SiteEngineListChecks.run()
        case "enginesuggestionchecks": await SiteEngineListChecks.suggestions(c, base: arg)
        case "findchecks": await FindChecks.run(c, base: arg)
        case "tabscrollprobe": await TabRowScrollChecks.scrollProbe(c)
        case "panebarchecks": await PaneBarChecks.run(c)
        case "railhoverchecks": await RailHoverChecks.run(c)
        case "edgepeekchecks": await EdgePeekChecks.run(c)
        case "railseed": RailHoverShots.seed(Int(arg) ?? 8, c)  // <tabs>: tabs with cached sharp icons
        case "tooltipprobe": await RailHoverShots.tooltip(arg, c)  // <layout name>: the help tip a pointer resting on it opens
        case "railcloseprobe": await RailHoverShots.closeProbe(arg, c)  // <points from the rail's top>,<folder>: the screen as Magnify closes
        case "startupchecks": await StartupChecks.run(c)
        case "railwatch": await RailHoverShots.watch(arg, c)  // <seconds>,<folder>: the rail as the screen shows it, while a real pointer is used
        case "railhoverat": await RailHoverShots.point(arg, c)  // <points from the rail's top>|off[,<png>]: window + effects, one picture
        case "tabrowscrollchecks": await TabRowScrollChecks.run(c)
        case "findtrailprobe": await FindChecks.trailProbe(c, base: arg)
        case "importexportchecks": await ImportExportChecks.run()
        case "topbargroupchecks": TopBarGroupChecks.run()
        case "groupnewtabchecks": await GroupNewTabChecks.run(c)
        case "startpagechecks": await StartPageChecks.run(c)
        case "middleclickchecks": await MiddleClickChecks.run(c, base: arg)
        case "passwordautofillchecks": await PasswordAutoFillChecks.run(c, base: arg)
        case "pagetoolshots": await PageToolChecks.shots(c, base: arg.components(separatedBy: "|")[0], dir: arg.components(separatedBy: "|").last ?? "/tmp")
        case "pagetoolchecks": await PageToolChecks.run(c, base: arg)
        case "passwordsavechecks": await PasswordSaveChecks.run(c, base: arg)
        case "passwordexportchecks": await PasswordExportAttentionChecks.run()
        case "passwordstrongchecks": await PasswordStrongChecks.run(c, base: arg)
        case "autofillchecks": await AutofillChecks.run(c, base: arg)
        case "agentchecks": await AgentChecks.run(c, base: arg)
        case "agentpulsechecks": await AgentPulseChecks.run(c, base: arg)  // <fixture server address>
        case "agentgroupchecks": await AgentGroupChecks.run(c, base: arg)  // <fixture server address>
        case "agentconnectionchecks": await AgentConnectionChecks.run(c)
        case "featurechecks": await BrowserFeatureChecks.run(c)
        case "faviconstabilitychecks": await FaviconStabilityChecks.run(c)
        case "faviconappearancechecks": await FaviconAppearanceChecks.run(c)
        case "sidebarinteractionchecks": await SidebarInteractionChecks.run(c)
        case "windowchecks": await WindowChecks.run(c)
        case "pipchecks": await PictureInPictureChecks.run(c)
        case "historychecks": await HistoryChecks.run(c)
        case "selectionpeekchecks": await SelectionPeekChecks.run(c)
        case "permissionchecks": await PermissionChecks.run(c)
        case "screensharechecks": await ScreenShareChecks.run(c, base: arg)
        case "tabreorderingchecks": await TabReorderingChecks.run(c)
        case "essentialschecks": await EssentialsChecks.run(c)
        case "bookmarknavigationchecks": await BookmarkNavigationChecks.run(c)
        case "protectedaddresschecks":
            await ProtectedAddressChecks.run(c)
            // Let the restored layout dismiss outgoing chrome before another fixture records geometry.
            try? await Task.sleep(for: .milliseconds(500))
        default: return false
        }
        return true
    }
}
#endif

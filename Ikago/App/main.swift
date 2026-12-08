import AppKit
import IKCEFBridge

let app = IKCEFApplication.shared

/// A locked or denied Keychain must never look like lost data, or start a new empty session over it.
@MainActor func unlockLocalData() {
    while true {
        do { return try SealedStorage.prepare() } catch {
            let alert = NSAlert()
            alert.messageText = "Ikago can’t unlock your browsing data"
            alert.informativeText = "\(error.localizedDescription) Your history and tabs are safe. Unlock your Keychain and try again."
            alert.addButton(withTitle: "Try Again")
            alert.addButton(withTitle: "Quit")
            if alert.runModal() != .alertFirstButtonReturn { exit(0) }
        }
    }
}

#if IKAGO_CHECKS
if CommandLine.arguments.contains("--cef-smoke") {
    CEFSmoke.runAndExit(app)
}
#endif

/// Data moved into protected storage that this build can't open must never look like a fresh start.
@MainActor func openProtectedStorage() {
    guard !WebProfiles.isTestMode else { return }
    do { try ProtectedStorage.prepare() } catch {
        let alert = NSAlert()
        alert.messageText = "Ikago can’t open your data"
        alert.informativeText = "\(error.localizedDescription) Nothing was changed. Install a signed copy of Ikago to continue."
        alert.addButton(withTitle: "Quit")
        alert.runModal()
        exit(0)
    }
}

/// A second copy of the same app (Ikago, or Ikago Test, which has its own data) never opens that data while another runs.
@MainActor func ensureOnlyCopy() {
    guard !WebProfiles.isTestMode else { return }
    let me = ProcessInfo.processInfo.processIdentifier
    guard let other = NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentity.bundleID)
        .first(where: { $0.processIdentifier != me && !$0.isTerminated }) else { return }
    let name = other.localizedName ?? "Ikago"
    let alert = NSAlert()
    alert.messageText = "\(name) is already open"
    alert.informativeText = "Another copy of \(name) uses the same tabs, history and passwords, so only one can be open at a time. Quit it, then open this one again."
    alert.addButton(withTitle: "Show \(name)")
    alert.addButton(withTitle: "Quit")
    if alert.runModal() == .alertFirstButtonReturn { other.activate() }
    exit(0)
}

ensureOnlyCopy()
#if DEBUG
// Test runs stop at an Objective-C exception instead of AppKit logging and swallowing it: one thrown inside a SwiftUI
// update (a table row of no height) left Observation's tracking state behind and crashed at a later, unrelated read.
if ProcessInfo.processInfo.environment["IKAGO_TEST_MODE"] != nil {
    UserDefaults.standard.register(defaults: ["NSApplicationCrashOnExceptions": true])
}
#endif
openProtectedStorage()
unlockLocalData()
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate

// The default engine and the engines site rules and Spaces need are fixed for this launch; changes apply after a relaunch.
switch SessionStore.standard.load() {
case .loaded(let session):
    let preferences = session.browser ?? BrowserPreferences()
    BrowserRuntime.engine = preferences.preferredEngine
    // WebKit is always available; only Chromium has to start at launch.
    BrowserRuntime.running = SiteEngines.engines(for: preferences, spaces: session.spaces ?? []).union([.webkit])
case .fresh where BrowserState.isRealProfile(.standard):
    // A new profile starts on its default engine; the welcome page can still choose the other one.
    BrowserRuntime.engine = BrowserState.newProfileEngine
    BrowserRuntime.running = [BrowserState.newProfileEngine, .webkit]
default:
    break
}

do {
    if BrowserRuntime.runs(.chromium) {
        #if DEBUG
        // Debug test runs keep Chromium's data in a temporary folder: they never touch the login keychain.
        IKCEFRuntime.usesMockKeychain = ProcessInfo.processInfo.environment["IKAGO_TEST_MODE"] != nil
        #endif
        // Chromium names its Keychain key "Chromium Safe Storage" whatever app runs it, so Ikago Test would read the
        // installed Ikago's key, and macOS asked for the password on every launch. Its Chromium data stays in its own
        // protected container.
        if AppIdentity.isTestBuild { IKCEFRuntime.usesMockKeychain = true }
        try CEFGoogleServices.prepare()
        try CEFSessions.clearScheduledData()
        ChromiumNativeHosts.prepare(root: CEFSessions.root)
        try IKCEFRuntime.start(withArgc: CommandLine.argc, argv: CommandLine.unsafeArgv, root: CEFSessions.root,
                               helper: BrowserRuntime.helperExecutable, ready: {
            delegate.applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
            delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        })
        IKCEFRuntime.runMessageLoop()
        // Everything is saved by now, but CefShutdown can take about 10 seconds, so leave the Dock first.
        app.setActivationPolicy(.prohibited)
        try IKCEFRuntime.shutdown()
    } else {
        // Chromium's data removed while it was running goes now, before anything opens (Settings ▸ Remove Chromium).
        ChromiumRemoval.applyPendingAtLaunch()
        app.run()
        app.reply(toApplicationShouldTerminate: true)
    }
} catch {
    let alert = NSAlert()
    alert.messageText = "Ikago could not start"
    alert.informativeText = error.localizedDescription
    alert.runModal()
}

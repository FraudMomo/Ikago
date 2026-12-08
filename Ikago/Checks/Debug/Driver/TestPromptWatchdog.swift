#if DEBUG
import AppKit

/// A test run never waits for a person: an alert, sheet or panel left up for `patience` (an install prompt a check
/// didn't expect, an open panel) is answered and logged as `IKTEST prompt …`. With IKAGO_TEST_AUTO_APPROVE its default
/// button is pressed; otherwise it is cancelled, as a person declining would (fail closed). Checks that open a prompt
/// and answer it themselves do so well within `patience`.
@MainActor
enum TestPromptWatchdog {
    static let patience: TimeInterval = 5
    private static var seen: [ObjectIdentifier: Date] = [:]

    static func start() {
        let timer = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { tick() } }
        // Common modes include the modal panel mode, so it also runs while `runModal` blocks.
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func tick() {
        let prompts = Set((NSApp.windows.compactMap(\.attachedSheet) + [NSApp.modalWindow].compactMap { $0 }).filter(\.isVisible))
        let ids = Set(prompts.map(ObjectIdentifier.init))
        seen = seen.filter { ids.contains($0.key) }
        for prompt in prompts {
            let id = ObjectIdentifier(prompt)
            guard let since = seen[id] else { seen[id] = Date(); continue }
            guard Date().timeIntervalSince(since) >= patience else { continue }
            seen[id] = nil
            answer(prompt)
        }
    }

    private static func answer(_ prompt: NSWindow) {
        let approve = DebugEnvironment.value("IKAGO_TEST_AUTO_APPROVE") != nil
        let buttons = (prompt.contentView.map(Self.buttons) ?? []).filter { $0.isEnabled && !$0.isHidden }
        let choice = approve ? buttons.first { $0.keyEquivalent == "\r" }
                             : buttons.first { $0.keyEquivalent == "\u{1b}" } ?? buttons.last { $0.keyEquivalent != "\r" }
        let text = (prompt.contentView.map(Self.texts) ?? []).joined(separator: " | ").prefix(200)
        print("IKTEST prompt answered=\(choice?.title ?? "cancel") after \(Int(patience))s: \(text)")
        if let choice { choice.performClick(nil); return }
        // No button to press (a panel): cancel it the way Esc would.
        if let parent = prompt.sheetParent { parent.endSheet(prompt, returnCode: .cancel) }
        else if NSApp.modalWindow === prompt { NSApp.abortModal() }
        prompt.orderOut(nil)
    }

    private static func buttons(in view: NSView) -> [NSButton] {
        ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap(buttons)
    }

    private static func texts(in view: NSView) -> [String] {
        let own = (view as? NSTextField).map { [$0.stringValue] }?.filter { !$0.isEmpty } ?? []
        return own + view.subviews.flatMap(texts)
    }
}
#endif

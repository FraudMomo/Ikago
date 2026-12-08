import Foundation

/// The AI chat sites the Chats section takes (`BrowserState+Chats`): a short list by host, a host covering its
/// subdomains, and Ikago's own assistant page. Only a tab on one of them can be added to Chats.
enum ChatSites {
    /// Each site with the tint of its tiles (a quiet backdrop behind the icon, never the page's own colors).
    private static let sites: [(host: String, tint: UInt32)] = [
        ("chatgpt.com", 0x10A37F), ("chat.openai.com", 0x10A37F), ("claude.ai", 0xD97757), ("gemini.google.com", 0x4285F4),
        ("perplexity.ai", 0x20808D), ("copilot.microsoft.com", 0x2E8AE6), ("chat.mistral.ai", 0xFF7000),
    ]
    /// Where a new chat starts on each site, for the section's New Chat menu, Ikago's own assistant last.
    static let starts: [(name: String, url: String)] = [
        ("ChatGPT", "https://chatgpt.com/"), ("Claude", "https://claude.ai/new"), ("Gemini", "https://gemini.google.com/app"),
        ("Perplexity", "https://www.perplexity.ai/"), ("Copilot", "https://copilot.microsoft.com/"),
        ("Le Chat", "https://chat.mistral.ai/chat"), ("Ikago Assistant", InternalPage.assistant.url),
    ]
    /// Ikago's assistant, and the Chats section's own glyph.
    static let assistantTint: UInt32 = 0x8E6CF0

    static func matches(_ url: String) -> Bool { tint(of: url) != nil }

    /// The tint (0xRRGGBB) of a chat site's tile, or nil for a page that isn't one.
    static func tint(of url: String) -> UInt32? {
        if InternalPage(url: url) == .assistant { return assistantTint }
        let host = AddressResolver.hostname(url).lowercased()
        return sites.first { host == $0.host || host.hasSuffix("." + $0.host) }?.tint
    }
}

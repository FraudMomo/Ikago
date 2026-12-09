import AppKit
import Foundation
import SwiftUI

/// Ikago Home's greeting ("Good morning, Sam") over or under the search field, and its quote of the day at the bottom.
/// Both are the person's choice in Customize and off until chosen. The greeting's name is the Mac account's first name
/// unless the person types their own or chooses none (`name(for:)`). The quotes are Ikago's own short list of old,
/// public-domain lines, one a day, the same all day.
enum HomeGreeting {
    static func text(hour: Int, name: String) -> String {
        let part = switch hour {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        default: "Hello"
        }
        return name.isEmpty ? part : "\(part), \(name)"
    }

    /// The first name macOS has for the person, or nothing.
    static var firstName: String {
        String(NSFullUserName().split(separator: " ").first ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// The longest custom name taken.
    static let nameLimit = 40

    /// The name the greeting uses: the one the person typed, none when they chose none, else the Mac's first name
    /// (also when what they typed is empty). A profile that never chose has both unset and keeps the Mac's.
    static func name(for preferences: BrowserPreferences, macName: String = firstName) -> String {
        if preferences.homeGreetingHidesName == true { return "" }
        let custom = String((preferences.homeGreetingName ?? "").prefix(nameLimit)).trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? macName : custom
    }

    /// Opens the window's small text editor for the name; Return saves, Esc leaves things as they are, and an empty
    /// name goes back to the Mac's.
    @MainActor static func askName(in window: NSWindow, state: BrowserState) async {
        guard let name = await TextPrompt.ask("Greeting Name", value: "Your name", text: state.browserPreferences.homeGreetingName ?? "",
                                              limit: nameLimit, allowsEmpty: true, in: window) else { return }
        state.browserPreferences.homeGreetingName = name.isEmpty ? nil : name
        state.browserPreferences.homeGreetingHidesName = nil
    }

    struct Quote: Equatable {
        let text: String
        let author: String
    }

    static func quote(on date: Date, calendar: Calendar = .current) -> Quote {
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        return quotes[((day % quotes.count) + quotes.count) % quotes.count]
    }

    static let quotes: [Quote] = [
        Quote(text: "Well begun is half done.", author: "Aristotle"),
        Quote(text: "The journey of a thousand miles begins with a single step.", author: "Laozi"),
        Quote(text: "We suffer more often in imagination than in reality.", author: "Seneca"),
        Quote(text: "While we are postponing, life speeds by.", author: "Seneca"),
        Quote(text: "Begin at once to live.", author: "Seneca"),
        Quote(text: "The best way out is always through.", author: "Robert Frost"),
        Quote(text: "Nothing is impossible to a willing heart.", author: "John Heywood"),
        Quote(text: "Fortune favors the bold.", author: "Virgil"),
        Quote(text: "He who has a why to live can bear almost any how.", author: "Friedrich Nietzsche"),
        Quote(text: "Energy and persistence conquer all things.", author: "Benjamin Franklin"),
        Quote(text: "No man ever steps in the same river twice.", author: "Heraclitus"),
        Quote(text: "Waste no more time arguing what a good man should be. Be one.", author: "Marcus Aurelius"),
        Quote(text: "What stands in the way becomes the way.", author: "Marcus Aurelius"),
        Quote(text: "Dwell on the beauty of life. Watch the stars, and see yourself running with them.", author: "Marcus Aurelius"),
        Quote(text: "Make the best use of what is in your power, and take the rest as it happens.", author: "Epictetus"),
        Quote(text: "First say to yourself what you would be; and then do what you have to do.", author: "Epictetus"),
        Quote(text: "Know thyself.", author: "Delphic maxim"),
        Quote(text: "To be, rather than to seem.", author: "Cicero"),
        Quote(text: "Hope is a waking dream.", author: "Aristotle"),
        Quote(text: "Hope springs eternal in the human breast.", author: "Alexander Pope"),
        Quote(text: "To err is human; to forgive, divine.", author: "Alexander Pope"),
        Quote(text: "Whatever is worth doing at all is worth doing well.", author: "Lord Chesterfield"),
        Quote(text: "Simplicity, simplicity, simplicity!", author: "Henry David Thoreau"),
        Quote(text: "Do what you can, with what you have, where you are.", author: "Theodore Roosevelt"),
        Quote(text: "The only way to have a friend is to be one.", author: "Ralph Waldo Emerson"),
        Quote(text: "Write it on your heart that every day is the best day in the year.", author: "Ralph Waldo Emerson"),
        Quote(text: "Adopt the pace of nature: her secret is patience.", author: "Ralph Waldo Emerson"),
    ]
}

/// The greeting line, large and light, centered over the search field's width.
struct HomeGreetingLine: View {
    let colors: Palette
    let name: String
    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(HomeGreeting.text(hour: Calendar.current.component(.hour, from: context.date), name: name))
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .foregroundStyle(colors.text)
                .lineLimit(1).fadeTruncated()
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// The quote of the day: small, muted, centered at the page's foot.
struct HomeQuoteLine: View {
    let colors: Palette
    var body: some View {
        TimelineView(.everyMinute) { context in
            let quote = HomeGreeting.quote(on: context.date)
            Text("“\(quote.text)”  \(Text("— \(quote.author)").foregroundStyle(colors.tertiary))")
                .font(.system(size: 12))
                .foregroundStyle(colors.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .accessibilityLabel("Quote of the day: \(quote.text), \(quote.author)")
        }
    }
}

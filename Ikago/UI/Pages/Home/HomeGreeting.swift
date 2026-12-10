import AppKit
import Foundation
import SwiftUI

/// Ikago Home's greeting ("Good morning, Sam") over or under the search field, and its quote of the day at the bottom.
/// Both are the person's choice in Customize and off until chosen. The greeting follows the time of day with a few quiet
/// easter eggs, and clicking the greeting edits the name inline. Quotes rotate once per day.
enum HomeGreeting {
    static func text(hour: Int, name: String) -> String {
        let part = switch hour {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        case 22..<24: "Good night"
        case 0..<3: "Up late"
        default: "Still awake"
        }
        if hour >= 0 && hour < 5 {
            return name.isEmpty ? "\(part)?" : "\(part), \(name)?"
        }
        return name.isEmpty ? part : "\(part), \(name)"
    }

    /// Time-aware greeting with occasional playful easter eggs (11:11, 4:04, midnight, Friday evening).
    static func text(date: Date, name: String, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let weekday = calendar.component(.weekday, from: date)
        if hour == 4 && minute == 4 {
            return name.isEmpty ? "404: Sleep not found" : "404: Sleep not found, \(name)"
        }
        if hour == 11 && minute == 11 {
            return name.isEmpty ? "Make a wish" : "Make a wish, \(name)"
        }
        if hour == 0 && minute == 0 {
            return name.isEmpty ? "A brand new day" : "A brand new day, \(name)"
        }
        if weekday == 6 && (17..<21).contains(hour) {
            return name.isEmpty ? "Happy Friday" : "Happy Friday, \(name)"
        }
        return text(hour: hour, name: name)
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
        Quote(text: "Simplicity is the ultimate sophistication.", author: "Leonardo da Vinci"),
        Quote(text: "The only way to do great work is to love what you do.", author: "Steve Jobs"),
        Quote(text: "Do what you can, with what you have, where you are.", author: "Theodore Roosevelt"),
        Quote(text: "Nothing in life is to be feared, it is only to be understood.", author: "Marie Curie"),
        Quote(text: "It always seems impossible until it is done.", author: "Nelson Mandela"),
        Quote(text: "The secret of getting ahead is getting started.", author: "Mark Twain"),
        Quote(text: "Somewhere, something incredible is waiting to be known.", author: "Carl Sagan"),
        Quote(text: "In the middle of difficulty lies opportunity.", author: "Albert Einstein"),
        Quote(text: "Action is the foundational key to all success.", author: "Pablo Picasso"),
        Quote(text: "What we think, we become.", author: "Buddha"),
        Quote(text: "Stay hungry, stay foolish.", author: "Stewart Brand"),
        Quote(text: "We are what we repeatedly do. Excellence, then, is not an act, but a habit.", author: "Will Durant"),
        Quote(text: "The future belongs to those who believe in the beauty of their dreams.", author: "Eleanor Roosevelt"),
        Quote(text: "You miss 100% of the shots you don’t take.", author: "Wayne Gretzky"),
        Quote(text: "Be yourself; everyone else is already taken.", author: "Oscar Wilde"),
        Quote(text: "The best way to predict the future is to invent it.", author: "Alan Kay"),
        Quote(text: "Make each day your masterpiece.", author: "John Wooden"),
        Quote(text: "Small deeds done are better than great deeds planned.", author: "Peter Marshall"),
        Quote(text: "What stands in the way becomes the way.", author: "Marcus Aurelius"),
        Quote(text: "You have power over your mind — not outside events. Realize this, and you will find strength.", author: "Marcus Aurelius"),
        Quote(text: "Begin at once to live, and count each separate day as a separate life.", author: "Seneca"),
        Quote(text: "Luck is what happens when preparation meets opportunity.", author: "Seneca"),
        Quote(text: "The journey of a thousand miles begins with a single step.", author: "Laozi"),
        Quote(text: "Well begun is half done.", author: "Aristotle"),
        Quote(text: "The best way out is always through.", author: "Robert Frost"),
        Quote(text: "Nothing will work unless you do.", author: "Maya Angelou"),
        Quote(text: "Done is better than perfect.", author: "Sheryl Sandberg"),
        Quote(text: "Keep your eyes on the stars, and your feet on the ground.", author: "Theodore Roosevelt"),
        Quote(text: "Success is the sum of small efforts, repeated day in and day out.", author: "Robert Collier"),
        Quote(text: "Creativity is intelligence having fun.", author: "Albert Einstein"),
        Quote(text: "Focus is a matter of deciding what things you’re not going to do.", author: "John Carmack"),
        Quote(text: "Details matter, it’s worth waiting to get it right.", author: "Steve Jobs"),
        Quote(text: "A smooth sea never made a skilled sailor.", author: "Franklin D. Roosevelt"),
        Quote(text: "Everything you can imagine is real.", author: "Pablo Picasso"),
        Quote(text: "If you’re going through hell, keep going.", author: "Winston Churchill"),
        Quote(text: "Study hard what interests you the most in the most undisciplined, irreverent and original manner possible.", author: "Richard Feynman"),
        Quote(text: "Absorb what is useful, discard what is not, add what is uniquely your own.", author: "Bruce Lee"),
        Quote(text: "Write it on your heart that every day is the best day in the year.", author: "Ralph Waldo Emerson"),
        Quote(text: "Adopt the pace of nature: her secret is patience.", author: "Ralph Waldo Emerson"),
        Quote(text: "Energy and persistence conquer all things.", author: "Benjamin Franklin"),
    ]
}

/// The greeting line, large and light, centered over the search field's width. Hovering highlights it with a quiet
/// edit hint; clicking turns it into an inline name editor (Return saves, Esc cancels).
struct HomeGreetingLine: View {
    let colors: Palette
    let name: String
    var onSaveName: ((String) -> Void)? = nil

    @State private var hovering = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            Group {
                if editing {
                    inlineEditor
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    Button {
                        guard onSaveName != nil else { return }
                        draft = name
                        withAnimation(.ikagoQuick) { editing = true }
                        focused = true
                    } label: {
                        HStack(spacing: 8) {
                            Text(HomeGreeting.text(date: context.date, name: name))
                                .font(.system(size: 30, weight: .semibold, design: .rounded))
                                .foregroundStyle(colors.text)
                                .lineLimit(1)
                                .fadeTruncated()
                            if onSaveName != nil {
                                Image(systemName: "pencil")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(colors.secondary)
                                    .opacity(hovering ? 0.9 : 0)
                                    .scaleEffect(hovering ? 1 : 0.85)
                            }
                        }
                        .padding(.leading, 18)
                        .padding(.trailing, onSaveName != nil ? 12 : 18)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(colors.text.opacity(hovering && onSaveName != nil ? 0.08 : 0))
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(SiteCardPressStyle(scale: 0.98))
                    .onHover { hovering = $0 }
                    .help(onSaveName != nil ? "Click to edit your greeting name" : "")
                    .accessibilityAddTraits(.isHeader)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            .animation(.ikagoQuick, value: hovering)
            .animation(.ikagoQuick, value: editing)
        }
    }

    private var inlineEditor: some View {
        HStack(spacing: 8) {
            TextField("Your name (blank for none)", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(colors.text)
                .multilineTextAlignment(.center)
                .focused($focused)
                .frame(minWidth: 160, maxWidth: 280)
                .onSubmit(commit)
                .onChange(of: draft) { _, value in
                    if value.count > HomeGreeting.nameLimit {
                        draft = String(value.prefix(HomeGreeting.nameLimit))
                    }
                }
            Button(action: commit) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(colors.inkInverse)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(colors.ink))
                    .contentShape(Circle())
            }
            .buttonStyle(SiteCardPressStyle(scale: 0.9))
            .help("Save name")
            Button(action: cancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(colors.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(colors.text.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(SiteCardPressStyle(scale: 0.9))
            .help("Cancel")
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(colors.text.opacity(0.08))
                .overlay(Capsule().strokeBorder(colors.text.opacity(0.16), lineWidth: 0.75))
        )
        .onExitCommand(perform: cancel)
        .onChange(of: focused) { _, isFocused in
            if !isFocused && editing { commit() }
        }
    }

    private func commit() {
        guard editing else { return }
        let trimmed = String(draft.prefix(HomeGreeting.nameLimit)).trimmingCharacters(in: .whitespacesAndNewlines)
        editing = false
        onSaveName?(trimmed)
    }

    private func cancel() {
        editing = false
        focused = false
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

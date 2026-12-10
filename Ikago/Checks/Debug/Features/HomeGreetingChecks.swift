#if DEBUG
import Foundation

/// Ikago Home's greeting and quote of the day: off until chosen, the greeting for the time of day, and one quote a day
/// that stays all day and changes the next.
@MainActor
enum HomeGreetingChecks {
    static func run(_ browser: BrowserWindowController) {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST homegreeting \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let preferences = BrowserPreferences()
        check(preferences.homeGreeting == nil && preferences.homeQuote == nil && preferences.homeGreetingBelow == nil
              && preferences.homeGreetingName == nil && preferences.homeGreetingHidesName == nil,
              "a profile without the settings keeps Home as it was")
        var named = BrowserPreferences()
        check(HomeGreeting.name(for: named, macName: "Sam") == "Sam", "no choice of name: the Mac's first name")
        named.homeGreetingName = "  Alex  "
        check(HomeGreeting.name(for: named, macName: "Sam") == "Alex", "a custom name is used, trimmed")
        named.homeGreetingName = String(repeating: "a", count: 100)
        check(HomeGreeting.name(for: named, macName: "Sam").count == HomeGreeting.nameLimit, "a long custom name is cut")
        named.homeGreetingName = "   "
        check(HomeGreeting.name(for: named, macName: "Sam") == "Sam", "an empty custom name falls back to the Mac's")
        named.homeGreetingName = nil
        named.homeGreetingHidesName = true
        check(HomeGreeting.name(for: named, macName: "Sam").isEmpty, "no name: the greeting alone")
        named.homeGreetingName = "Alex"
        check(HomeGreeting.name(for: named, macName: "Sam").isEmpty, "no name wins over a custom one")
        check(IntegratedTextPrompt.confirmed("  Alex  ", placeholder: "Your name", limit: 40, allowsEmpty: true) == "Alex"
              && IntegratedTextPrompt.confirmed("   ", placeholder: "Your name", limit: 40, allowsEmpty: true) == ""
              && IntegratedTextPrompt.confirmed("   ", placeholder: "", limit: 40, allowsEmpty: false) == nil,
              "the name editor trims, and an empty field answers empty when allowed")
        check(HomeGreeting.text(hour: 8, name: "Sam") == "Good morning, Sam" && HomeGreeting.text(hour: 14, name: "") == "Good afternoon"
              && HomeGreeting.text(hour: 19, name: "Sam") == "Good evening, Sam" && HomeGreeting.text(hour: 23, name: "Sam") == "Good night, Sam"
              && HomeGreeting.text(hour: 1, name: "Sam") == "Up late, Sam?" && HomeGreeting.text(hour: 3, name: "Sam") == "Still awake, Sam?",
              "the greeting follows the time of day")
        var easterCal = Calendar(identifier: .gregorian)
        easterCal.timeZone = TimeZone(identifier: "UTC")!
        let wish = easterCal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 11, minute: 11))!
        let notFound = easterCal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 4, minute: 4))!
        check(HomeGreeting.text(date: wish, name: "Sam", calendar: easterCal) == "Make a wish, Sam"
              && HomeGreeting.text(date: notFound, name: "Sam", calendar: easterCal) == "404: Sleep not found, Sam",
              "time easter eggs appear on their minutes")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let morning = Date(timeIntervalSince1970: TimeInterval(1_800_000_000 - 1_800_000_000 % 86_400 + 3_600))
        let evening = morning.addingTimeInterval(20 * 3_600), tomorrow = morning.addingTimeInterval(86_400)
        check(HomeGreeting.quote(on: morning, calendar: calendar) == HomeGreeting.quote(on: evening, calendar: calendar)
              && HomeGreeting.quote(on: morning, calendar: calendar) != HomeGreeting.quote(on: tomorrow, calendar: calendar),
              "one quote a day, the same all day")
        check(HomeGreeting.quotes.count >= 20 && HomeGreeting.quotes.allSatisfy { !$0.text.isEmpty && !$0.author.isEmpty && $0.text.count <= 120 },
              "every quote is short and attributed")
        print("IKTEST homegreetingchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif

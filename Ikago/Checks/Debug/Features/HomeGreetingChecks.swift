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
        check(preferences.homeGreeting == nil && preferences.homeQuote == nil && preferences.homeGreetingBelow == nil,
              "a profile without the settings keeps Home as it was")
        check(HomeGreeting.text(hour: 8, name: "Sam") == "Good morning, Sam" && HomeGreeting.text(hour: 14, name: "") == "Good afternoon"
              && HomeGreeting.text(hour: 19, name: "Sam") == "Good evening, Sam" && HomeGreeting.text(hour: 2, name: "Sam") == "Hello, Sam",
              "the greeting follows the time of day")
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

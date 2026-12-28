import Foundation

/// Sizes and time spans in words, in the language of the app or in the one given.
public enum Amount {
    /// "850 MB", "64.2 GB", "118 GB". Decimal, as Finder counts.
    public static func size(_ bytes: UInt64, language: String = AppLanguage.code) -> String {
        let speech = KitWords.speech(language), value = Double(bytes)
        func tenth(_ number: Double) -> String {
            number.formatted(.number.precision(.fractionLength(0...1)).rounded(rule: .toNearestOrAwayFromZero).grouping(.never).locale(speech.locale))
        }
        if value < 999_500 { return speech.say("\(Int((value / 1000).rounded(.up))) KB") }
        if value < 995e6 { return speech.say("\(value < 9.95e6 ? tenth(value / 1e6) : "\(Int((value / 1e6).rounded()))") MB") }
        return speech.say("\(value < 99.95e9 ? tenth(value / 1e9) : "\(Int((value / 1e9).rounded()))") GB")
    }

    /// "3 days", "7 months", "2 years 2 months".
    public static func span(days: Int, language: String = AppLanguage.code) -> String {
        let speech = KitWords.speech(language)
        if days < 30 { return speech.say(days, "%@ day|%@ days") }
        let months = (days * 10 + 152) / 304
        if months < 12 { return speech.say(months, "%@ month|%@ months") }
        let years = speech.say(months / 12, "%@ year|%@ years")
        return months % 12 == 0 ? years : "\(years) \(speech.say(months % 12, "%@ month|%@ months"))"
    }
}

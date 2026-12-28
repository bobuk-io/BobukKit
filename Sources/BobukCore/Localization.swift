import Foundation

/// Text that has a translation. The English words are the key and every value in them becomes "%@":
/// "Close \(name) first." is looked up as "Close %@ first.".
public struct Phrase: ExpressibleByStringInterpolation, Sendable {
    public let key: String
    public let values: [String]

    public init(stringLiteral value: String) { key = value; values = [] }
    public init(stringInterpolation parts: StringInterpolation) { key = parts.key; values = parts.values }

    public struct StringInterpolation: StringInterpolationProtocol {
        var key = "", values: [String] = []
        public init(literalCapacity: Int, interpolationCount: Int) { key.reserveCapacity(literalCapacity + interpolationCount * 2) }
        public mutating func appendLiteral(_ literal: String) { key += literal }
        public mutating func appendInterpolation(_ value: some Any) { key += "%@"; values.append("\(value)") }
    }
}

/// One language with its words. A plain dictionary, much faster than Foundation's own lookup: an app
/// may ask for words in a loop over a whole disk. A phrase without a translation stays English.
public struct Speech: Sendable {
    public let code: String
    public let locale: Locale
    public let table: [String: String]

    public init(_ code: String, table: [String: String] = [:]) {
        self.code = code
        locale = Locale(identifier: code)
        self.table = table
    }

    /// The words of `<code>.lproj/<name>.strings` in a SwiftPM resource bundle such as
    /// "Ahti_AhtiCore.bundle" (`AppBundle.resourceBundle`). English needs no file: it is in the code.
    public init(_ code: String = AppLanguage.code, bundle: String, strings name: String = "Localizable") {
        let url = code == "en" ? nil : AppBundle.resourceBundle(named: bundle)?
            .url(forResource: name, withExtension: "strings", subdirectory: nil, localization: code)
        let read = url.flatMap { NSDictionary(contentsOf: $0) as? [String: String] } ?? [:]
        // Copied into Swift's own strings: the bridged ones are several times slower to look up.
        func own(_ text: String) -> String { String(decoding: Array(text.utf8), as: UTF8.self) }
        self.init(code, table: Dictionary(uniqueKeysWithValues: read.map { (own($0.key), own($0.value)) }))
    }

    public func say(_ phrase: Phrase) -> String { Self.fill(table[phrase.key] ?? phrase.key, phrase.values) }

    /// A number with its word. The forms stand beside each other: "%@ file|%@ files" in English,
    /// "%@ файл|%@ файла|%@ файлов" (1, 2, 5) in Russian and Ukrainian.
    public func say(_ count: Int, _ phrase: Phrase) -> String {
        let forms = (table[phrase.key] ?? phrase.key).split(separator: "|").map(String.init)
        let units = abs(count % 10), tens = abs(count % 100)
        let form = if forms.count < 3 { count == 1 ? 0 : 1 }
            else if units == 1 && tens != 11 { 0 }
            else if (2...4).contains(units) && !(12...14).contains(tens) { 1 }
            else { 2 }
        guard let text = forms.isEmpty ? nil : forms[min(form, forms.count - 1)] else { return "" }
        return Self.fill(text, [count.formatted(.number.locale(locale))])
    }

    /// "%@" takes the next value, "%2$@" the second one; a value is never read as a pattern.
    static func fill(_ text: String, _ values: [String]) -> String {
        if values.isEmpty { return text }
        var out = "", rest = text[...], next = 0
        while let sign = rest.firstIndex(of: "%") {
            out += rest[..<sign]
            rest = rest[sign...]
            if rest.hasPrefix("%@") {
                if next < values.count { out += values[next] }
                next += 1
                rest = rest.dropFirst(2)
            } else if let place = rest.dropFirst().first?.wholeNumberValue, rest.dropFirst(2).hasPrefix("$@"), values.indices.contains(place - 1) {
                out += values[place - 1]
                rest = rest.dropFirst(4)
            } else {
                out += "%"
                rest = rest.dropFirst()
            }
        }
        return out + rest
    }
}

/// The language of the running app, one for the app and for the kit's own texts: the first language of
/// the person that the app declares in `CFBundleLocalizations`. An app that declares none is English,
/// so its windows never mix two languages.
public enum AppLanguage {
    /// Fixed for the run. `BOBUKKIT_LANGUAGE=ru` draws previews and pictures in one language; without it
    /// `swift run` and `swift test` speak English.
    public static let code = choose(override: ProcessInfo.processInfo.environment["BOBUKKIT_LANGUAGE"],
                                    declared: AppBundle.info["CFBundleLocalizations"] as? [String] ?? [],
                                    preferred: Locale.preferredLanguages)

    static func choose(override: String?, declared: [String], preferred: [String]) -> String {
        if let override, !override.isEmpty { return override }
        guard !declared.isEmpty else { return "en" }
        // English first: it is the answer when the person has none of the languages.
        let ordered = declared.contains("en") ? ["en"] + declared.filter { $0 != "en" } : declared
        return Bundle.preferredLocalizations(from: ordered, forPreferences: preferred).first ?? "en"
    }
}

/// The kit's own texts in the language of the app. Only the kit sees these two; an app has its own `L`.
package func L(_ phrase: Phrase) -> String { KitWords.current.say(phrase) }
package func L(_ count: Int, _ phrase: Phrase) -> String { KitWords.current.say(count, phrase) }

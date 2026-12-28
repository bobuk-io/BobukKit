import BobukTestSupport
import Foundation
import Testing
@testable import BobukCore

struct LocalizationTests {
    let ru = KitWords.speech("ru"), uk = KitWords.speech("uk"), en = KitWords.speech("en")
    static let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("ReleaseKit/release/localize.py")
    /// A vendored snapshot has the tests but not the release kit.
    static var hasScript: Bool { FileManager.default.fileExists(atPath: script.path) }

    private func localize(_ arguments: [String], in folder: URL) async -> ChildProcessOutcome {
        await ChildProcess.run(ChildProcessRequest(executable: "/usr/bin/python3", arguments: [Self.script.path] + arguments,
                                                   environment: ["PATH": "/usr/bin:/bin", "PYTHONDONTWRITEBYTECODE": "1"],
                                                   workingDirectory: folder.path, timeLimit: 30))
    }

    /// Every `L("…")` of the kit, the same keys and values in both languages.
    @Test(.enabled(if: hasScript)) func everyTextOfTheKitHasBothTranslations() async throws {
        let root = Self.script.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let end = await localize(["--keys"], in: root)
        #expect(end.end == .exited(0), "\(String(decoding: end.stderr, as: UTF8.self))")
        let keys = Set(try JSONDecoder().decode([String: String].self, from: end.stdout).keys)
        for speech in [ru, uk] {
            #expect(keys.subtracting(speech.table.keys) == [], "\(speech.code): missing")
            #expect(Set(speech.table.keys).subtracting(keys) == [], "\(speech.code): no longer in the code")
            for (key, text) in speech.table {
                if key.contains("|") {
                    #expect(text.split(separator: "|").allSatisfy { $0.contains("%@") } && text.split(separator: "|").count == 3, "\(key)")
                } else {
                    #expect(text.components(separatedBy: "%@").count == key.components(separatedBy: "%@").count, "\(key)")
                }
            }
        }
    }

    @Test func theLanguageIsTheFirstOfThePersonsThatTheAppDeclares() {
        func choose(_ declared: [String], _ preferred: [String], _ override: String? = nil) -> String {
            AppLanguage.choose(override: override, declared: declared, preferred: preferred)
        }
        #expect(choose(["en", "ru", "uk"], ["uk-UA", "en-US"]) == "uk")
        #expect(choose(["en", "ru", "uk"], ["de-DE", "ru-RU"]) == "ru")
        #expect(choose(["ru", "en"], ["de-DE"]) == "en" && choose(["ru", "en"], []) == "en")
        // An app without translations stays English as a whole, the kit's windows too.
        #expect(choose([], ["ru-RU"]) == "en")
        #expect(choose([], ["en-US"], "ru") == "ru" && choose(["en", "uk"], ["uk"], "") == "uk")
        #expect(KitWords.speech("de").code == "en")
    }

    @Test func numbersTakeTheirForm() {
        let files: Phrase = "%@ file|%@ files"
        let russian = Speech("ru", table: ["%@ file|%@ files": "%@ файл|%@ файла|%@ файлов"])
        #expect([0, 1, 2, 21].map { en.say($0, files) } == ["0 files", "1 file", "2 files", "21 files"])
        #expect([1, 2, 5, 11, 12, 21, 22, 112].map { russian.say($0, files) }
            == ["1 файл", "2 файла", "5 файлов", "11 файлов", "12 файлов", "21 файл", "22 файла", "112 файлов"])
        #expect(ru.say(3, "%@ tool|%@ tools") == "3 инструмента" && uk.say(5, "%@ tool|%@ tools") == "5 інструментів")
    }

    /// A name from the outside is a value: a sign of a placeholder in it stays as it is.
    @Test func valuesGoToTheirPlaces() {
        #expect(Speech.fill("%2$@ of %1$@", ["a", "b"]) == "b of a" && Speech.fill("100% %@", ["x"]) == "100% x")
        let name = "50%@ %1$@"
        #expect(ru.say("Hide \(name)") == "Скрыть 50%@ %1$@" && en.say("Hide \(name)") == "Hide 50%@ %1$@")
        #expect(ru.say("Not translated \(1)") == "Not translated 1")
    }

    @Test func sizesAndSpansAreInWords() {
        #expect(Amount.size(64_200_000_000, language: "ru") == "64,2 ГБ" && Amount.size(1_000_000_000, language: "uk") == "1 ГБ")
        #expect(Amount.size(1_500_000, language: "en") == "1.5 MB" && Amount.size(0) == "0 KB" && Amount.size(1) == "1 KB")
        #expect(Amount.size(999_600, language: "en") == "1 MB" && Amount.size(996_000_000, language: "en") == "1 GB" && Amount.size(118_200_000_000) == "118 GB")
        #expect(Amount.span(days: 1) == "1 day" && Amount.span(days: 1, language: "uk") == "1 день")
        #expect(Amount.span(days: 213, language: "ru") == "7 месяцев" && Amount.span(days: 800, language: "ru") == "2 года 2 месяца")
        #expect(Amount.span(days: 730) == "2 years")
    }

    @Test func wordsComeFromAResourceBundle() throws {
        #expect(Speech("ru", bundle: "Nothing_Here.bundle").table.isEmpty)
    }

    // MARK: localize.py

    private func app(_ code: String, ru: String) throws -> TemporaryDirectory {
        let folder = try TemporaryDirectory()
        for (path, text) in ["Sources/App/Main.swift": code, "Sources/App/Resources/en.lproj/Localizable.strings": "",
                             "Sources/App/Resources/ru.lproj/Localizable.strings": ru] {
            let url = folder.url.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        return folder
    }

    @Test(.enabled(if: hasScript)) func theScriptWritesEnglishAndChecksTheOthers() async throws {
        let good = try app(#"let a = L("Close \(f("x)")) first.") + L(n, "%@ file|%@ files") // L("no")"# + "\n// L(\"never\")\nfunc L(_ p: Phrase) {}",
                           ru: "\"Close %@ first.\" = \"Сначала закройте %@.\";\n\"%@ file|%@ files\" = \"%@ файл|%@ файла|%@ файлов\";\n\"no\" = \"нет\";\n")
        #expect(await localize([], in: good.url).end == .exited(0))
        let english = try String(contentsOf: good.url.appendingPathComponent("Sources/App/Resources/en.lproj/Localizable.strings"), encoding: .utf8)
        #expect(english.contains(#""Close %@ first." = "Close %@ first.";"#) && !english.contains("never"))
        #expect(await localize(["--check"], in: good.url).end == .exited(0))
    }

    @Test(.enabled(if: hasScript), arguments: [
        (#"L("A") + L("B")"#, "\"A\" = \"А\";", "missing 'B'"),
        (#"L("A")"#, "\"A\" = \"А\";\n\"B\" = \"Б\";", "no longer in the code 'B'"),
        (#"L("A \(1)")"#, "\"A %@\" = \"А\";", "other values"),
        (#"L("\(1) of \(2)")"#, "\"%@ of %@\" = \"%2$@ из %2$@\";", "other values"),
        (#"L(1, "%@ a|%@ b")"#, "\"%@ a|%@ b\" = \"%@ а|%@ б\";", "needs 3 forms"),
        (#"L(yes ? "A" : "B")"#, "", "takes one plain literal"),
        (#"L("A" + "B")"#, "", "takes one plain literal"),
    ]) func theScriptFindsAFault(code: String, ru: String, fault: String) async throws {
        let folder = try app(code, ru: ru + "\n")
        let end = await localize([], in: folder.url)
        let said = String(decoding: end.stdout, as: UTF8.self)
        #expect(end.end == .exited(1) && said.contains(fault), "\(said)")
    }
}

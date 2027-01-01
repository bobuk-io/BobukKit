import Foundation
import Testing
@testable import BobukCore

/// Every folder here is a temporary one: no test reads the real Homebrew prefixes or runs `brew`.
@Suite(.serialized) struct HomebrewDetectionTests {
    private let root: URL
    private let fm = FileManager.default
    private let cask = HomebrewCask(name: "ting", appBundleName: "Ting.app")

    init() throws {
        root = fm.temporaryDirectory.appendingPathComponent("ting-homebrew-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// A fake prefix with an executable `bin/brew`.
    private func prefix(_ name: String, brew: Bool = true) throws -> URL {
        let prefix = root.appendingPathComponent(name)
        try fm.createDirectory(at: prefix.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try fm.createDirectory(at: prefix.appendingPathComponent("Caskroom"), withIntermediateDirectories: true)
        if brew {
            let file = prefix.appendingPathComponent("bin/brew")
            try "#!/bin/sh\nexit 0\n".write(to: file, atomically: false, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        return prefix
    }

    private func app(_ path: String) throws -> URL {
        let app = root.appendingPathComponent(path)
        try fm.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        return app
    }

    /// `<prefix>/Caskroom/<cask>/<version>/Ting.app` as a symlink to `target`.
    private func record(_ prefix: URL, cask: String = "ting", version: String = "0.7.3", to target: URL) throws -> URL {
        let folder = prefix.appendingPathComponent("Caskroom/\(cask)/\(version)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let link = folder.appendingPathComponent("Ting.app")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        return link
    }

    @Test func homebrewOptPrefixManagesTheApp() throws {
        let brew = try prefix("opt/homebrew")
        let bundle = try app("Applications/Ting.app")
        let link = try record(brew, to: bundle)
        let install = try #require(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [brew]))
        #expect(install.prefix.path == brew.path)
        #expect(install.record.path == link.path)
        #expect(install.brew.path == brew.appendingPathComponent("bin/brew").path)
        #expect(install.app.resolvingSymlinksInPath().path == bundle.resolvingSymlinksInPath().path)
    }

    @Test func usrLocalPrefixManagesTheApp() throws {
        let opt = try prefix("opt/homebrew")
        let local = try prefix("usr/local")
        let bundle = try app("Applications/Ting.app")
        _ = try record(local, to: bundle)
        let install = try #require(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [opt, local]))
        #expect(install.prefix.path == local.path)
    }

    @Test func customPrefixFromEnvironmentAndFoundBrew() throws {
        let custom = try prefix("custom")
        let other = try prefix("elsewhere")
        let prefixes = HomebrewDetection.prefixes(environment: [
            "HOMEBREW_PREFIX": custom.path,
            "PATH": "\(root.appendingPathComponent("nothing").path):\(other.appendingPathComponent("bin").path)",
        ])
        #expect(prefixes.map(\.path) == [custom.path, other.path, "/opt/homebrew", "/usr/local"])

        let bundle = try app("Applications/Ting.app")
        _ = try record(other, to: bundle)
        let install = try #require(HomebrewDetection.install(of: bundle, cask: cask, prefixes: prefixes.filter { $0.path.hasPrefix(root.path) }))
        #expect(install.prefix.path == other.path)
        #expect(install.brew.path == other.appendingPathComponent("bin/brew").path)
    }

    @Test func caskroomCopyOfTheRunningApp() throws {
        let brew = try prefix("opt/homebrew")
        let copy = try app("opt/homebrew/Caskroom/ting/0.7.3/Ting.app")
        let install = try #require(HomebrewDetection.install(of: copy, cask: cask, prefixes: [brew]))
        #expect(install.record.path == copy.path)
    }

    @Test func recordPointingElsewhereIsNotManaged() throws {
        let brew = try prefix("opt/homebrew")
        let bundle = try app("Applications/Ting.app")
        let other = try app("Other/Ting.app")
        _ = try record(brew, to: other)
        #expect(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [brew]) == nil)
    }

    @Test func homebrewWithoutTheTingCaskIsNotManaged() throws {
        let brew = try prefix("opt/homebrew")
        let bundle = try app("Applications/Ting.app")
        _ = try record(brew, cask: "other-app", to: bundle)
        #expect(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [brew]) == nil)
        #expect(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [root.appendingPathComponent("missing")]) == nil)
    }

    @Test func unreadableCaskroomIsNotManaged() throws {
        let brew = try prefix("opt/homebrew")
        let bundle = try app("Applications/Ting.app")
        _ = try record(brew, to: bundle)
        let caskroom = brew.appendingPathComponent("Caskroom/ting")
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: caskroom.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: caskroom.path) }
        #expect(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [brew]) == nil)
    }

    @Test func unclearStatesAreNotManaged() throws {
        // A record without a runnable brew next to it cannot be updated by that prefix.
        let noBrew = try prefix("broken", brew: false)
        let bundle = try app("Applications/Ting.app")
        _ = try record(noBrew, to: bundle)
        #expect(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [noBrew]) == nil)

        // Two prefixes that both claim the same copy: nobody knows which brew owns it.
        let first = try prefix("first")
        let second = try prefix("second")
        _ = try record(first, to: bundle)
        _ = try record(second, to: bundle)
        #expect(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [first, second]) == nil)
    }

    @Test func updateCommandIsOnlyTheTingCask() throws {
        let brew = try prefix("opt/homebrew")
        let bundle = try app("Applications/Ting.app")
        _ = try record(brew, to: bundle)
        let install = try #require(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [brew]))
        #expect(HomebrewUpdate.arguments(for: cask) == ["upgrade", "--cask", "--greedy", "bobuk-io/tap/ting"])
        #expect(HomebrewUpdate.commandLine(for: install)
            == "\(brew.appendingPathComponent("bin/brew").path) upgrade --cask --greedy bobuk-io/tap/ting")
    }

    /// brew refreshes the taps before every upgrade, or a release from today stays invisible.
    @Test func environmentRefreshesTheTaps() {
        let prefix = URL(fileURLWithPath: "/opt/homebrew")
        let environment = HomebrewUpdate.environment(
            ["PATH": "/usr/bin", "HOME": "/Users/x", "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_AUTO_UPDATE_SECS": "86400"],
            prefix: prefix)
        #expect(environment["PATH"] == "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/bin:/bin:/usr/sbin:/sbin")
        #expect(environment["HOMEBREW_AUTO_UPDATE_SECS"] == "0")
        #expect(environment["HOMEBREW_NO_AUTO_UPDATE"] == nil)
        #expect(environment["HOME"] == "/Users/x")
    }

    @Test func untrustedRefusalIsRecognised() {
        let refusal = "Error: Refusing to load cask bobuk-io/tap/ting from untrusted tap bobuk-io/tap.\n"
        #expect(HomebrewUpdate.refusesUntrusted(refusal, cask: cask))
        #expect(!HomebrewUpdate.refusesUntrusted(refusal, cask: HomebrewCask(name: "splash-finish", appBundleName: "Splash Finish.app")))
        #expect(!HomebrewUpdate.refusesUntrusted("Error: Download failed", cask: cask))
        #expect(HomebrewUpdate.trustArguments(for: cask) == ["trust", "--cask", "bobuk-io/tap/ting"])
    }

    @Test func outcomeOfTheCommand() {
        let upgraded = "==> Upgrading 1 outdated package:\nbobuk-io/tap/ting 0.7.2 -> 0.7.3\n🍺  ting was successfully upgraded!\n"
        #expect(HomebrewUpdate.outcome(exitCode: 0, output: upgraded, cancelled: false) == .upgraded)
        let current = "Warning: Not upgrading ting, the latest version is already installed\n"
        #expect(HomebrewUpdate.outcome(exitCode: 0, output: current, cancelled: false) == .upToDate)
        #expect(HomebrewUpdate.outcome(exitCode: 0, output: "", cancelled: false) == .upToDate)
        let locked = "Error: A `brew upgrade` process has already locked /opt/homebrew/Caskroom/ting.\n"
        #expect(HomebrewUpdate.outcome(exitCode: 1, output: locked, cancelled: false) == .failed(exitCode: 1, output: locked))
        let network = "curl: (6) Could not resolve host: github.com\nError: Download failed\n"
        #expect(HomebrewUpdate.outcome(exitCode: 1, output: network, cancelled: false) == .failed(exitCode: 1, output: network))
        let sudo = "sudo: a terminal is required to read the password\n"
        #expect(HomebrewUpdate.outcome(exitCode: 1, output: sudo, cancelled: false) == .failed(exitCode: 1, output: sudo))
        #expect(HomebrewUpdate.outcome(exitCode: 143, output: "partial", cancelled: true) == .cancelled(output: "partial"))
        // A cancel never counts as success, even if brew happened to exit 0.
        #expect(HomebrewUpdate.outcome(exitCode: 0, output: upgraded, cancelled: true) == .cancelled(output: upgraded))
    }

    @Test func updaterChoice() throws {
        let brew = try prefix("opt/homebrew")
        let bundle = try app("Applications/Ting.app")
        _ = try record(brew, to: bundle)
        let install = try #require(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [brew]))
        #expect(UpdaterChoice.choose(homebrew: install, hasFeed: true, hasKey: true) == .homebrew(install))
        #expect(UpdaterChoice.choose(homebrew: nil, hasFeed: true, hasKey: true) == .sparkle)
        #expect(UpdaterChoice.choose(homebrew: nil, hasFeed: false, hasKey: false) == .none)
        #expect(UpdaterChoice.choose(homebrew: nil, hasFeed: true, hasKey: false) == .none)
    }

    @Test func bundleNamesWithSpacesAreFound() throws {
        let splash = HomebrewCask(name: "splash-finish", appBundleName: "Splash Finish.app")
        let brew = try prefix("opt/homebrew")
        let bundle = try app("Applications/Splash Finish.app")
        let folder = brew.appendingPathComponent("Caskroom/splash-finish/0.3.14")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: folder.appendingPathComponent("Splash Finish.app"), withDestinationURL: bundle)
        let install = try #require(HomebrewDetection.install(of: bundle, cask: splash, prefixes: [brew]))
        #expect(install.caskroom.path == brew.appendingPathComponent("Caskroom/splash-finish").path)
        #expect(HomebrewUpdate.arguments(for: splash) == ["upgrade", "--cask", "--greedy", "bobuk-io/tap/splash-finish"])
        #expect(HomebrewDetection.install(of: bundle, cask: cask, prefixes: [brew]) == nil)
    }

    @Test func developmentBuildsNeverLookForHomebrew() throws {
        let brew = try prefix("opt/homebrew")
        let bundle = try app("Applications/Ting.app")
        _ = try record(brew, to: bundle)
        let environment = ["HOMEBREW_PREFIX": brew.path, "PATH": ""]
        let release: [String: Any] = ["SUFeedURL": "https://example.com/appcast.xml", "SUPublicEDKey": "key"]
        #expect(UpdaterChoice.detect(cask: cask, bundle: bundle, info: [:], environment: environment) == .none)
        #expect(UpdaterChoice.detect(cask: nil, bundle: bundle, info: release, environment: environment) == .sparkle)
        guard case .homebrew = UpdaterChoice.detect(cask: cask, bundle: bundle, info: release, environment: environment) else {
            Issue.record("A release copy in the Caskroom is Homebrew's")
            return
        }
    }

    @Test func relaunchArgument() {
        let base = URL(fileURLWithPath: "/tmp/base")
        #expect(HomebrewUpdate.resultDirectory(in: ["--homebrew-update-log", "/tmp/base/run-1"], base: base)?.path == "/tmp/base/run-1")
        #expect(HomebrewUpdate.resultDirectory(in: ["--homebrew-update-log", "/etc"], base: base) == nil)
        #expect(HomebrewUpdate.resultDirectory(in: ["--homebrew-update-log", "/tmp/base/../x"], base: base) == nil)
        #expect(HomebrewUpdate.resultDirectory(in: ["--homebrew-update-log"], base: base) == nil)
        #expect(HomebrewUpdate.resultDirectory(in: [], base: base) == nil)
        #expect(HomebrewUpdate.isUpdateLaunch(["app", "--homebrew-update-viewer", "/tmp/base/run"]))
        #expect(!HomebrewUpdate.isUpdateLaunch(["app", "status"]))
    }

    // MARK: The cask of an app, found by its path

    private func write(_ text: String, _ path: String) throws {
        let file = root.appendingPathComponent(path)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: false, encoding: .utf8)
    }

    private func confirmed(_ owner: HomebrewOwner) -> HomebrewInstall? {
        if case .confirmed(let install) = owner { install } else { nil }
    }

    @Test func ownerIsFoundByTheExactPathWithItsPrefixAndTap() throws {
        let opt = try prefix("opt/homebrew"), local = try prefix("usr/local")
        let bundle = try app("Applications/Ting.app"), copy = try app("Other/Ting.app")
        _ = try record(opt, cask: "ting-beta", to: copy)
        // An older layout: the link is inside the folder that the archive had.
        let link = try record(local, cask: "someones-ting", version: "1.0/Ting 2026", to: bundle)
        try write(#"{"source":{"tap":"someone/apps"}}"#, "usr/local/Caskroom/someones-ting/.metadata/INSTALL_RECEIPT.json")

        let install = try #require(confirmed(HomebrewDetection.owner(of: bundle, prefixes: [opt, local])))
        #expect(install.brew.path == local.appendingPathComponent("bin/brew").path)
        #expect(install.record.path == link.path)
        #expect(install.cask == HomebrewCask(name: "someones-ting", tap: "someone/apps/someones-ting", appBundleName: "Ting.app"))

        // A damaged or missing receipt costs only the name of the tap, and it is never guessed.
        try write("{", "usr/local/Caskroom/someones-ting/.metadata/INSTALL_RECEIPT.json")
        #expect(confirmed(HomebrewDetection.owner(of: bundle, prefixes: [opt, local]))?.cask.tap == "someones-ting")
    }

    @Test func ownerIsAbsentOnlyWhenEveryCaskSpeaksOfAnotherApp() throws {
        let brew = try prefix("opt/homebrew"), empty = root.appendingPathComponent("no-homebrew")
        let bundle = try app("Applications/Ting.app"), copy = try app("Other/Ting.app")
        _ = try record(brew, to: copy)
        // A disk image brings a link to the folder of all apps; a renamed cask leaves a linked folder.
        try fm.createSymbolicLink(at: brew.appendingPathComponent("Caskroom/ting/0.7.3/Applications"),
                                  withDestinationURL: root.appendingPathComponent("Applications"))
        try fm.createSymbolicLink(at: brew.appendingPathComponent("Caskroom/old-ting"),
                                  withDestinationURL: brew.appendingPathComponent("Caskroom/ting"))
        #expect(HomebrewDetection.owner(of: bundle, prefixes: [brew, empty]) == .absent)
        #expect(confirmed(HomebrewDetection.owner(of: copy, prefixes: [brew, brew]))?.cask.name == "ting")
    }

    @Test func severalOwnersAreAmbiguous() throws {
        let opt = try prefix("opt/homebrew"), local = try prefix("usr/local", brew: false)
        let bundle = try app("Applications/Ting.app")
        _ = try record(opt, to: bundle)
        _ = try record(opt, cask: "ting-beta", to: bundle)
        guard case .ambiguous(let casks) = HomebrewDetection.owner(of: bundle, prefixes: [opt]) else {
            Issue.record("Two casks of one prefix claim the app"); return
        }
        #expect(casks.map(\.cask.name) == ["ting", "ting-beta"])

        try fm.removeItem(at: opt.appendingPathComponent("Caskroom/ting-beta"))
        _ = try record(local, to: bundle)
        guard case .ambiguous(let prefixes) = HomebrewDetection.owner(of: bundle, prefixes: [opt, local]) else {
            Issue.record("Two prefixes claim the app, one without brew"); return
        }
        #expect(prefixes.map(\.prefix.path) == [opt.path, local.path])
    }

    @Test func anUnfinishedCheckIsNeverAbsence() throws {
        let brew = try prefix("opt/homebrew"), local = try prefix("usr/local", brew: false)
        let bundle = try app("Applications/Ting.app")
        let caskroom = brew.appendingPathComponent("Caskroom"), missing = root.appendingPathComponent("Applications/Gone.app")
        #expect(HomebrewDetection.owner(of: bundle, prefixes: []) == .unavailable([]))
        #expect(HomebrewDetection.owner(of: missing, prefixes: [brew]) == .unavailable([.unreadable(missing)]))
        #expect(HomebrewDetection.owner(of: bundle, prefixes: [brew], fileManager: ClosedFiles([caskroom])) == .unavailable([.unreadable(caskroom)]))

        // The owner is known, and a second one could hide in the folder that cannot be read.
        _ = try record(brew, to: bundle)
        try write("x", "opt/homebrew/Caskroom/other/1.0/file")
        let closed = caskroom.appendingPathComponent("other/1.0")
        #expect(HomebrewDetection.owner(of: bundle, prefixes: [brew], fileManager: ClosedFiles([closed])) == .unavailable([.unreadable(closed)]))

        let link = try record(local, to: bundle)
        guard case .unavailable(let problems) = HomebrewDetection.owner(of: bundle, prefixes: [local]),
              case .noBrew(let install)? = problems.first else { Issue.record("The prefix has no brew"); return }
        #expect(install.record.path == link.path)
    }

    @Test func aCaskWithoutALinkToTheAppIsNotAbsence() throws {
        let brew = try prefix("opt/homebrew")
        let bundle = try app("Applications/Ting.app"), inner = try app("Applications/Suite/Inner.app")
        try write("pkg", "opt/homebrew/Caskroom/ting-pkg/1.0/Ting.pkg")
        #expect(HomebrewDetection.owner(of: bundle, prefixes: [brew]) == .absent)
        try write(#"{"artifacts":[{"uninstall":[{"quit":"com.example.ting"}]}]}"#,
                  "opt/homebrew/Caskroom/ting-pkg/.metadata/1.0/2026/Casks/ting-pkg.json")
        #expect(HomebrewDetection.owner(of: bundle, prefixes: [brew]) == .absent)
        try plist(["CFBundleIdentifier": "com.example.ting"], "Applications/Ting.app/Contents/Info.plist")
        #expect(HomebrewDetection.owner(of: bundle, prefixes: [brew]) == .unavailable([.namedByCask(cask: "ting-pkg", prefix: brew)]))

        try write("x", "opt/homebrew/Caskroom/suite/1.0/readme")
        let record = brew.appendingPathComponent("Caskroom/suite/1.0/Suite")
        try fm.createSymbolicLink(at: record, withDestinationURL: root.appendingPathComponent("Applications/Suite"))
        #expect(HomebrewDetection.owner(of: inner, prefixes: [brew]) == .unavailable([.insideCaskItem(cask: "suite", record: record)]))
    }

    // MARK: The files of an app

    private func plist(_ info: [String: Any], _ path: String) throws {
        let file = root.appendingPathComponent(path)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: file)
    }

    private func library(_ path: String) -> URL { root.appendingPathComponent("home/Library/\(path)") }

    private func folders(_ paths: [String]) throws {
        for path in paths { try fm.createDirectory(at: library(path), withIntermediateDirectories: true) }
    }

    /// Paths below `Library`, to compare whole answers.
    private func short(_ url: URL) -> String { url.path.replacingOccurrences(of: library("").path + "/", with: "") }

    private func files(_ app: InstalledApplication, others: [InstalledApplication] = [], isComplete: Bool = true,
                       closed: [URL] = []) -> ApplicationFiles {
        ApplicationOwnership.files(of: app, inventory: ApplicationInventory(applications: [app] + others, isComplete: isComplete),
                                   home: root.appendingPathComponent("home"), fileManager: ClosedFiles(closed))
    }

    private func installed(_ path: String, _ identifier: String) -> InstalledApplication {
        InstalledApplication(url: root.appendingPathComponent(path), identity: .identifier(identifier))
    }

    @Test func filesAreOwnedByIdentifierAndContainerMetadata() throws {
        let host = "647E590C-51F6-55E2-854F-967BBF8BD53B", container = "138C3E69-A335-49EC-A26A-F5452E204E3B"
        let metadata = ".com.apple.containermanagerd.metadata.plist"
        try plist(["CFBundleIdentifier": "com.example.ting"], "Applications/Ting.app/Contents/Info.plist")
        try plist(["CFBundleIdentifier": "com.example.ting.widget"], "Applications/Ting.app/Contents/PlugIns/W.appex/Contents/Info.plist")
        try plist(["CFBundleIdentifier": "org.sparkle.Installer"], "Applications/Ting.app/Contents/XPCServices/I.xpc/Contents/Info.plist")
        try folders(["Application Support/com.example.ting", "Application Support/Ting", "Caches/com.example.ting", "Caches/org.sparkle.Installer",
                     "Logs/com.example.ting", "Saved Application State/com.example.ting.savedState", "Containers/com.example.ting.widget",
                     "Group Containers/com.example.ting", "WebKit/com.example.ting"])
        try plist([:], "home/Library/Preferences/com.example.ting.plist")
        try plist([:], "home/Library/Preferences/ByHost/com.example.ting.\(host).plist")
        try plist(["MCMMetadataIdentifier": "com.example.ting"], "home/Library/Containers/\(container)/\(metadata)")

        let result = files(.read(root.appendingPathComponent("Applications/Ting.app")))
        #expect(result.owned.map { short($0.url) } == [
            "Application Support/com.example.ting", "Caches/com.example.ting", "Containers/\(container)",
            "Containers/com.example.ting.widget", "Logs/com.example.ting", "Preferences/ByHost/com.example.ting.\(host).plist",
            "Preferences/com.example.ting.plist", "Saved Application State/com.example.ting.savedState",
        ])
        #expect(result.owned.filter { $0.evidence == .containerMetadata }.map { short($0.url) } == ["Containers/\(container)"])
        #expect(result.owned.first { $0.location == .containers && $0.evidence == .name }?.identifier == "com.example.ting.widget")
        #expect(result.rejected.isEmpty && result.unknown.isEmpty)
    }

    @Test func sharedAmbiguousAndLinkedDataIsNeverOwned() throws {
        let metadata = ".com.apple.containermanagerd.metadata.plist"
        let ting = installed("Applications/Ting.app", "com.example.ting"), beta = installed("Applications/Beta.app", "com.example.ting.beta")
        try folders(["Caches/com.example.ting", "Caches/com.example.ting.beta", "Caches/com.example.ting.beta.helper", "Caches/com.example.ting.ShipIt",
                     "Containers/A1B2C3D4E5.com.example.ting", "Application Support/group.com.example.ting", "Real"])
        try plist(["MCMMetadataIdentifier": "com.example.else"], "home/Library/Containers/com.example.ting/\(metadata)")
        try fm.createSymbolicLink(at: library("Application Support/com.example.ting"), withDestinationURL: library("Real"))
        try fm.createDirectory(at: library("Real/com.example.ting"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: library("Logs"), withDestinationURL: library("Real"))

        let result = files(ting, others: [beta])
        #expect(result.owned.map { short($0.url) } == ["Caches/com.example.ting"])
        #expect(result.unknown == [UnknownApplicationFile(url: library("Caches/com.example.ting.ShipIt"), reason: .similarIdentifier)])
        #expect(Dictionary(uniqueKeysWithValues: result.rejected.map { (short($0.url), $0.reason) }) == [
            "Application Support/com.example.ting": .symbolicLink,
            "Application Support/group.com.example.ting": .sharedContainer,
            "Caches/com.example.ting.beta": .belongsTo([beta.url]),
            "Caches/com.example.ting.beta.helper": .belongsTo([beta.url]),
            "Containers/A1B2C3D4E5.com.example.ting": .sharedContainer,
            "Containers/com.example.ting": .containerOf("com.example.else"),
            "Logs": .symbolicLink,
        ])

        let copy = installed("Other/Ting.app", "com.Example.Ting")
        #expect(files(ting, others: [beta, copy]).owned.isEmpty)
        #expect(files(ting, others: [beta, copy]).rejected.contains { $0.url == library("Caches/com.example.ting") && $0.reason == .sharedWith([copy.url]) })
        #expect(files(copy, others: [beta, ting]).rejected.contains { $0.url == library("Caches/com.example.ting") && $0.reason == .sharedWith([ting.url]) })

        // The letter case differs between the app, the names on the disk and the container's metadata.
        try plist(["MCMMetadataIdentifier": "com.Example.ting"], "home/Library/Containers/com.example.ting/\(metadata)")
        let mixed = files(copy, others: [beta])
        #expect(mixed.owned.map { short($0.url) } == ["Caches/com.example.ting", "Containers/com.example.ting"])
        #expect(mixed.owned.allSatisfy { $0.identifier == "com.Example.Ting" })
    }

    @Test func whatCannotBeReadIsUnknown() throws {
        let ting = installed("Applications/Ting.app", "com.example.ting")
        try folders(["Caches/com.example.ting", "Logs", "Containers/com.example.ting", "Containers/138C3E69-A335-49EC-A26A-F5452E204E3B"])
        let container = library("Containers/com.example.ting"), metadata = container.appendingPathComponent(".com.apple.containermanagerd.metadata.plist")
        try plist(["MCMMetadataIdentifier": "com.example.ting"], "home/Library/Containers/com.example.ting/\(metadata.lastPathComponent)")
        let closed = files(ting, closed: [library("Logs"), metadata])
        #expect(closed.owned.map { short($0.url) } == ["Caches/com.example.ting"])
        #expect(closed.unknown == [UnknownApplicationFile(url: library("Containers"), reason: .unidentifiedContainers(1)),
                                   UnknownApplicationFile(url: container, reason: .unreadable),
                                   UnknownApplicationFile(url: library("Logs"), reason: .unreadable)])

        // An app with damaged metadata, or a folder of apps that was not read, may hide a second copy.
        try write("damaged", "Other/Broken.app/Contents/Info.plist")
        let broken = InstalledApplication.read(root.appendingPathComponent("Other/Broken.app"))
        for (result, apps) in [(files(ting, others: [broken]), [broken.url]), (files(ting, isComplete: false), [])] {
            #expect(result.owned.isEmpty)
            #expect(result.unknown.contains(UnknownApplicationFile(url: library("Caches/com.example.ting"), reason: .unverifiedInventory(apps))))
        }

        // Nothing to compare with: damaged metadata, and a name that is no reverse-DNS identifier.
        for app in [broken, installed("Applications/Notes.app", "Notes")] {
            #expect(files(app) == ApplicationFiles(unknown: [UnknownApplicationFile(url: app.url, reason: .noIdentifier)]))
        }
    }
}

/// A disk where these files and folders exist and refuse to be read.
private final class ClosedFiles: FileManager {
    private let closed: Set<String>

    init(_ closed: [URL]) {
        self.closed = Set(closed.map(\.path))
        super.init()
    }

    override func contentsOfDirectory(atPath path: String) throws -> [String] {
        if closed.contains(path) { throw CocoaError(.fileReadNoPermission) }
        return try super.contentsOfDirectory(atPath: path)
    }

    override func contents(atPath path: String) -> Data? {
        closed.contains(path) ? nil : super.contents(atPath: path)
    }
}

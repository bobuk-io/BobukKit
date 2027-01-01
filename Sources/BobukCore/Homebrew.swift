// Homebrew-aware updates: which copy Homebrew manages, the one command an app runs and what its
// result means. Pure logic over paths and text; the process run and the window are BobukUpdates.
// From Ting and Splash Finish, which had identical copies apart from the names.
import Foundation

/// One app's cask, in the bobuk-io tap unless `tap` says otherwise.
public struct HomebrewCask: Equatable, Sendable {
    /// Cask name, such as `ting` or `splash-finish`.
    public var name: String
    /// Fully qualified token, such as `bobuk-io/tap/ting`. In a cask that `HomebrewDetection.owner`
    /// found without a receipt it is the name alone, which `brew` takes for an installed cask too.
    public var tap: String
    /// The bundle the cask installs, such as `Ting.app` or `Splash Finish.app`.
    public var appBundleName: String

    public init(name: String, tap: String? = nil, appBundleName: String) {
        self.name = name
        self.tap = tap ?? "bobuk-io/tap/\(name)"
        self.appBundleName = appBundleName
    }
}

/// An app that a Caskroom record of its cask points to.
public struct HomebrewInstall: Equatable, Sendable {
    /// The Homebrew prefix that owns the record, such as `/opt/homebrew`.
    public let prefix: URL
    /// `<prefix>/Caskroom/<cask>/<version>/<App>.app`, a symlink or a copy.
    public let record: URL
    /// The installed app the record resolves to: the place to start the app again after an update.
    public let app: URL
    public let cask: HomebrewCask

    public init(prefix: URL, record: URL, app: URL, cask: HomebrewCask) {
        self.prefix = prefix
        self.record = record
        self.app = app
        self.cask = cask
    }

    /// The `brew` of the owning prefix, never one found elsewhere.
    public var brew: URL { prefix.appendingPathComponent("bin/brew") }
    /// `<prefix>/Caskroom/<cask>`.
    public var caskroom: URL { prefix.appendingPathComponent("Caskroom/\(cask.name)") }
}

/// Which cask an installed app belongs to, found without knowing the name of the cask.
public enum HomebrewOwner: Equatable, Sendable {
    /// One cask has a record of exactly this app, and its prefix has a runnable `brew`.
    case confirmed(HomebrewInstall)
    /// Every prefix was read, and no cask has or names this app.
    case absent
    /// Several casks or prefixes have a record of this app.
    case ambiguous([HomebrewInstall])
    /// Not known, for these reasons. Never read it as `absent`. Empty when there was no prefix to check.
    case unavailable([HomebrewCheckProblem])
}

public enum HomebrewCheckProblem: Equatable, Sendable {
    /// The app, a folder of the Caskroom or the metadata of a cask cannot be read.
    case unreadable(URL)
    /// The record is there, but its prefix has no runnable `brew`.
    case noBrew(HomebrewInstall)
    /// The app is inside a folder or another app that this cask installed as a whole.
    case insideCaskItem(cask: String, record: URL)
    /// The cask has no link to an installed app (it ran an installer, or an upgrade broke off), and
    /// its metadata names this app's path, file name or bundle identifier.
    case namedByCask(cask: String, prefix: URL)
}

public enum HomebrewDetection {
    public static let defaultPrefixes = ["/opt/homebrew", "/usr/local"]

    /// Prefixes to look at, in order: `HOMEBREW_PREFIX`, the prefix of each `brew` found in `PATH`,
    /// then the default Apple silicon and Intel prefixes. No duplicates.
    public static func prefixes(environment: [String: String],
                                fileManager: FileManager = .default) -> [URL] {
        var paths: [String] = []
        if let custom = environment["HOMEBREW_PREFIX"], custom.hasPrefix("/") { paths.append(custom) }
        for folder in (environment["PATH"] ?? "").split(separator: ":") where folder.hasPrefix("/") {
            let brew = URL(fileURLWithPath: String(folder)).appendingPathComponent("brew")
            if fileManager.isExecutableFile(atPath: brew.path) {
                // `<prefix>/bin/brew`: the prefix is the parent of `bin`.
                paths.append(brew.deletingLastPathComponent().deletingLastPathComponent().path)
            }
        }
        paths += defaultPrefixes
        var seen = Set<String>()
        return paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
            .filter { seen.insert($0.path).inserted }
    }

    /// The Homebrew record of this bundle, or nil when Homebrew does not clearly manage it.
    /// Nil keeps the Sparkle updates of a directly downloaded copy: no record, a record of another
    /// path, an unreadable Caskroom, a prefix without a runnable `brew`, or two prefixes that both
    /// claim the copy.
    public static func install(of bundle: URL, cask: HomebrewCask, prefixes: [URL],
                               fileManager: FileManager = .default) -> HomebrewInstall? {
        let target = resolved(bundle)
        var found: [HomebrewInstall] = []
        for prefix in prefixes {
            let caskroom = prefix.appendingPathComponent("Caskroom/\(cask.name)")
            guard let versions = try? fileManager.contentsOfDirectory(atPath: caskroom.path) else { continue }
            let match = versions.filter { !$0.hasPrefix(".") }.sorted().compactMap { version -> URL? in
                let record = caskroom.appendingPathComponent(version).appendingPathComponent(cask.appBundleName)
                var isFolder: ObjCBool = false
                guard fileManager.fileExists(atPath: record.path, isDirectory: &isFolder), isFolder.boolValue,
                      resolved(record) == target else { return nil }
                return record
            }.last
            guard let match else { continue }
            guard fileManager.isExecutableFile(atPath: prefix.appendingPathComponent("bin/brew").path) else { return nil }
            found.append(HomebrewInstall(prefix: prefix, record: match, app: bundle.standardizedFileURL, cask: cask))
        }
        return found.count == 1 ? found[0] : nil
    }

    /// The cask that owns the app at exactly this path, whatever its name and tap are. It only reads
    /// the Caskrooms and never runs `brew`. An app with the same name elsewhere is no evidence.
    ///
    /// Any problem makes the whole answer `.unavailable`, except when two records already disagree.
    public static func owner(of bundle: URL, prefixes: [URL], fileManager: FileManager = .default) -> HomebrewOwner {
        guard let identity = identity(bundle, fileManager) else { return .unavailable([.unreadable(bundle)]) }
        guard !prefixes.isEmpty else { return .unavailable([]) }
        let target = Target(bundle: bundle.standardizedFileURL, path: resolved(bundle), identity: identity)
        var found: [HomebrewInstall] = [], problems: [HomebrewCheckProblem] = [], seen = Set<String>()
        for prefix in prefixes {
            let caskroom = prefix.appendingPathComponent("Caskroom")
            guard seen.insert(resolved(caskroom)).inserted else { continue }
            switch fileManager.entries(of: caskroom.path) {
            case .missing: continue
            case .unreadable: problems.append(.unreadable(caskroom))
            case .found(let names):
                for name in names where !name.hasPrefix(".") {
                    // A linked folder is the old name of a renamed cask.
                    switch fileManager.kind(of: caskroom.appendingPathComponent(name).path) {
                    case .found(.typeDirectory): break
                    case .unreadable: problems.append(.unreadable(caskroom.appendingPathComponent(name))); continue
                    case .found, .missing: continue
                    }
                    if let install = record(of: target, cask: name, prefix: prefix, problems: &problems, fileManager) {
                        found.append(install)
                    }
                }
            }
        }
        if found.count > 1 { return .ambiguous(found) }
        if let install = found.first, !fileManager.isExecutableFile(atPath: install.brew.path) { problems.append(.noBrew(install)) }
        guard problems.isEmpty else { return .unavailable(problems) }
        return found.first.map(HomebrewOwner.confirmed) ?? .absent
    }

    private struct Target {
        let bundle: URL
        let path: String
        let identity: [Int]
    }

    /// Looks through the versions of one cask. Homebrew leaves a link where the app was unpacked, and
    /// that may be a folder deep in the version.
    private static func record(of target: Target, cask: String, prefix: URL, problems: inout [HomebrewCheckProblem],
                               _ fileManager: FileManager) -> HomebrewInstall? {
        let root = prefix.appendingPathComponent("Caskroom/\(cask)")
        var match: URL?, hasLink = false, folders = [root]
        while let folder = folders.popLast() {
            guard case .found(let names) = fileManager.entries(of: folder.path) else {
                problems.append(.unreadable(folder))
                continue
            }
            for name in names where !name.hasPrefix(".") {
                let entry = folder.appendingPathComponent(name), isApp = name.hasSuffix(".app")
                switch fileManager.kind(of: entry.path) {
                case .found(.typeSymbolicLink): hasLink = hasLink || isApp
                case .found(.typeDirectory):
                    if !isApp { folders.append(entry); continue }
                case .unreadable: problems.append(.unreadable(entry)); continue
                case .found, .missing: continue
                }
                if isApp, identity(entry, fileManager) == target.identity {
                    if match.map({ $0.path < entry.path }) ?? true { match = entry }
                } else if covers(resolved(entry), target.path) {
                    problems.append(.insideCaskItem(cask: cask, record: entry))
                }
            }
        }
        if let match {
            let tap = tap(root, fileManager).map { "\($0)/\(cask)" } ?? cask
            return HomebrewInstall(prefix: prefix, record: match, app: target.bundle,
                                   cask: HomebrewCask(name: cask, tap: tap, appBundleName: match.lastPathComponent))
        }
        if !hasLink, names(target, in: root, problems: &problems, fileManager) {
            problems.append(.namedByCask(cask: cask, prefix: prefix))
        }
        return nil
    }

    /// True when the record is a folder above the app. Disk images carry a link to `/Applications`,
    /// which says nothing about the apps there.
    private static func covers(_ record: String, _ path: String) -> Bool {
        path.hasPrefix(record + "/") && (record as NSString).lastPathComponent != "Applications"
    }

    private static func receipt(_ root: URL) -> URL { root.appendingPathComponent(".metadata/INSTALL_RECEIPT.json") }

    /// `homebrew/cask` or `someone/tap` from the receipt. Casks from before the receipts have none.
    private static func tap(_ root: URL, _ fileManager: FileManager) -> String? {
        guard case .found(let data) = fileManager.bytes(at: receipt(root).path),
              let receipt = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tap = (receipt["source"] as? [String: Any])?["tap"] as? String,
              tap.range(of: #"^[A-Za-z0-9_][\w.-]*/[A-Za-z0-9_][\w.-]*$"#, options: .regularExpression) != nil else { return nil }
        return tap
    }

    /// Whether the metadata of a cask has the app's path, file name or bundle identifier as a whole string.
    private static func names(_ target: Target, in root: URL, problems: inout [HomebrewCheckProblem],
                              _ fileManager: FileManager) -> Bool {
        var words = [target.bundle.path, target.path, target.bundle.lastPathComponent]
        switch InstalledApplication.read(target.bundle, fileManager: fileManager).identity {
        case .identifier(let identifier): words.append(identifier)
        case .none: break
        case .unreadable: problems.append(.unreadable(target.bundle))
        }
        // The receipt, and `.metadata/<version>/<time>/Casks/<cask>.json` or `.rb`.
        var files = [receipt(root)], folders = [(root.appendingPathComponent(".metadata"), 0)]
        while let (folder, depth) = folders.popLast() {
            switch fileManager.entries(of: folder.path) {
            case .missing: continue
            case .unreadable: problems.append(.unreadable(folder))
            case .found(let names):
                let entries = names.map(folder.appendingPathComponent)
                if depth == 3 { files += entries } else {
                    folders += entries.filter { if case .found(.typeDirectory) = fileManager.kind(of: $0.path) { true } else { false } }
                        .map { ($0, depth + 1) }
                }
            }
        }
        for file in files {
            switch fileManager.bytes(at: file.path) {
            case .missing: continue
            case .unreadable: problems.append(.unreadable(file))
            case .found(let data):
                let text = String(decoding: data, as: UTF8.self)
                if words.contains(where: { text.contains("\"\($0)\"") }) { return true }
            }
        }
        return false
    }

    /// Volume and file number behind the links: the same app, however its path is written.
    private static func identity(_ url: URL, _ fileManager: FileManager) -> [Int]? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: resolved(url)),
              let volume = attributes[.systemNumber] as? Int, let file = attributes[.systemFileNumber] as? Int else { return nil }
        return [volume, file]
    }

    private static func resolved(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}

/// The result of one Homebrew update.
public enum HomebrewUpdateOutcome: Equatable, Sendable {
    case upgraded
    case upToDate
    case failed(exitCode: Int32, output: String)
    case cancelled(output: String)
}

public enum HomebrewUpdate {
    /// The argument with which the helper starts the installed copy again to show the result.
    public static let resultArgument = "--homebrew-update-log"
    /// The argument with which the helper starts the progress viewer, the copy of the app in the
    /// run folder, while the installed app is gone.
    public static let viewerArgument = "--homebrew-update-viewer"

    /// Only this app: the cask is always named, so Homebrew never upgrades anything else.
    /// `--greedy` so that a cask with `auto_updates true` is never skipped.
    public static func arguments(for cask: HomebrewCask) -> [String] {
        ["upgrade", "--cask", "--greedy", cask.tap]
    }

    /// The environment of the brew run, from the app's own.
    /// - `PATH` starts with the prefix: an app started by Finder or at login has a minimal PATH.
    /// - `brew upgrade` refreshes the taps first, every time. By default brew refreshes them at most
    ///   once a day, so a release published since then is invisible: brew reports "the latest
    ///   version is already installed" while the app has just announced the new one.
    public static func environment(_ base: [String: String], prefix: URL) -> [String: String] {
        var environment = base
        environment["PATH"] = "\(prefix.path)/bin:\(prefix.path)/sbin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["HOMEBREW_AUTO_UPDATE_SECS"] = "0"
        environment["HOMEBREW_NO_AUTO_UPDATE"] = nil
        return environment
    }

    /// The command as the window shows it.
    public static func commandLine(for install: HomebrewInstall) -> String {
        ([install.brew.path] + arguments(for: install.cask)).joined(separator: " ")
    }

    /// `brew trust --cask <tap>`: trusts only this cask, never the whole tap or anything else.
    public static func trustArguments(for cask: HomebrewCask) -> [String] {
        ["trust", "--cask", cask.tap]
    }

    /// The trust command as the window shows it.
    public static func trustCommandLine(for install: HomebrewInstall) -> String {
        ([install.brew.path] + trustArguments(for: install.cask)).joined(separator: " ")
    }

    /// True when brew refused to load this cask because the person has not trusted it or its tap.
    /// Homebrew loads casks of non-official taps only after `brew trust`, so an app installed from
    /// its own tap before that rule cannot update until the person trusts it once. The message is
    /// "Refusing to load cask bobuk-io/tap/ting from untrusted tap bobuk-io/tap."; a refusal of
    /// another cask is not ours to fix.
    public static func refusesUntrusted(_ output: String, cask: HomebrewCask) -> Bool {
        output.contains("Refusing to load cask \(cask.tap) from untrusted tap")
    }

    /// Success only on exit code 0 without a cancel. Exit 0 without an upgrade report means that
    /// nothing was upgraded ("Not upgrading ting, the latest version is already installed").
    /// Every other exit code is a failure with the real output: a network error, a Homebrew lock,
    /// a refused password prompt.
    public static func outcome(exitCode: Int32, output: String, cancelled: Bool) -> HomebrewUpdateOutcome {
        if cancelled { return .cancelled(output: output) }
        guard exitCode == 0 else { return .failed(exitCode: exitCode, output: output) }
        let upgraded = output.contains("was successfully upgraded") || output.contains("Upgrading 1 outdated")
        return upgraded ? .upgraded : .upToDate
    }

    /// The run folder named by `--homebrew-update-log <folder>` (or another `argument`), accepted
    /// only directly inside `base`.
    public static func resultDirectory(in arguments: [String], base: URL,
                                       argument: String = resultArgument) -> URL? {
        guard let index = arguments.firstIndex(of: argument), index + 1 < arguments.count else { return nil }
        let folder = URL(fileURLWithPath: arguments[index + 1]).standardizedFileURL
        guard folder.deletingLastPathComponent().path == base.standardizedFileURL.path else { return nil }
        return folder
    }

    /// True when the process was started by the update helper (viewer or result), so the app must
    /// not treat its arguments as a command line.
    public static func isUpdateLaunch(_ arguments: [String]) -> Bool {
        arguments.contains(resultArgument) || arguments.contains(viewerArgument)
    }
}

/// Who updates this copy of the app.
public enum UpdaterChoice: Equatable, Sendable {
    case homebrew(HomebrewInstall)
    case sparkle
    /// A development build without a feed: no updates.
    case none

    public static func choose(homebrew: HomebrewInstall?, hasFeed: Bool, hasKey: Bool) -> UpdaterChoice {
        if let homebrew { return .homebrew(homebrew) }
        return hasFeed && hasKey ? .sparkle : .none
    }

    /// The choice for a running copy. Only a release copy (Sparkle feed and key in Info.plist) can be
    /// one that Homebrew installed, so a development build never looks. The bundle is the real app
    /// behind the executable, also when it was started through a command-line symlink.
    public static func detect(cask: HomebrewCask?, bundle: URL?, info: [String: Any],
                              environment: [String: String]) -> UpdaterChoice {
        let hasFeed = (info["SUFeedURL"] as? String)?.isEmpty == false
        let hasKey = (info["SUPublicEDKey"] as? String)?.isEmpty == false
        var homebrew: HomebrewInstall?
        if hasFeed && hasKey, let cask, let bundle {
            homebrew = HomebrewDetection.install(of: bundle, cask: cask,
                                                 prefixes: HomebrewDetection.prefixes(environment: environment))
        }
        return choose(homebrew: homebrew, hasFeed: hasFeed, hasKey: hasKey)
    }
}

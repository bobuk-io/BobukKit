// Which files in the person's Library belong to one installed app. Read-only: it compares bundle
// identifiers and container metadata, says why it believes each file and what it could not learn.
// What to do with the answer, and every exception for one app, is the caller's.
import Foundation

/// An installed app as its own metadata describes it.
public struct InstalledApplication: Equatable, Sendable {
    public enum Identity: Equatable, Sendable {
        case identifier(String)
        /// The metadata is readable or absent, and names no bundle identifier.
        case none
        /// The metadata is there, but it cannot be read: the app may be a copy of any other.
        case unreadable
    }

    public var url: URL
    public var identity: Identity
    /// Identifiers of the extensions, XPC services and login items inside the bundle.
    public var embeddedIdentifiers: Set<String>

    public init(url: URL, identity: Identity, embeddedIdentifiers: Set<String> = []) {
        self.url = url
        self.identity = identity
        self.embeddedIdentifiers = embeddedIdentifiers
    }

    /// Reads `Info.plist` of the bundle, also of an iPhone or iPad app, and of the bundles inside it.
    public static func read(_ bundle: URL, fileManager: FileManager = .default) -> InstalledApplication {
        var app = InstalledApplication(url: bundle, identity: .none)
        for path in ["Contents/Info.plist", "WrappedBundle/Info.plist", "Info.plist"] {
            app.identity = identity(bundle.appendingPathComponent(path), fileManager: fileManager)
            if app.identity != .none { break }
        }
        for folder in ["PlugIns", "Extensions", "XPCServices", "Library/LoginItems"] {
            let folder = bundle.appendingPathComponent("Contents/\(folder)")
            switch fileManager.entries(of: folder.path) {
            case .missing: continue
            case .unreadable: app.identity = .unreadable
            case .found(let names):
                for name in names where ["appex", "xpc", "app"].contains((name as NSString).pathExtension) {
                    switch identity(folder.appendingPathComponent("\(name)/Contents/Info.plist"), fileManager: fileManager) {
                    case .identifier(let identifier): app.embeddedIdentifiers.insert(identifier)
                    case .none: continue
                    case .unreadable: app.identity = .unreadable
                    }
                }
            }
        }
        return app
    }

    private static func identity(_ plist: URL, fileManager: FileManager) -> Identity {
        switch fileManager.propertyList(at: plist.path) {
        case .missing: return .none
        case .unreadable: return .unreadable
        case .found(let info):
            guard let identifier = info["CFBundleIdentifier"] as? String, !identifier.isEmpty else { return .none }
            return .identifier(identifier)
        }
    }

    /// Lowercased: the usual Mac volume does not tell `com.Example.app` from `com.example.app`.
    fileprivate var identifiers: Set<String> {
        var all = Set(embeddedIdentifiers.map { $0.lowercased() })
        if case .identifier(let identifier) = identity { all.insert(identifier.lowercased()) }
        return all
    }
}

/// Every app the caller found on this Mac.
public struct ApplicationInventory: Equatable, Sendable {
    public var applications: [InstalledApplication]
    /// False when a folder with apps could not be read: an unseen copy may use the same files.
    public var isComplete: Bool

    public init(applications: [InstalledApplication], isComplete: Bool) {
        self.applications = applications
        self.isComplete = isComplete
    }
}

/// The only folders of `~/Library` that are looked at. Group Containers are shared by design.
public enum ApplicationFileLocation: String, CaseIterable, Sendable {
    case applicationSupport = "Application Support"
    case caches = "Caches"
    case logs = "Logs"
    case preferences = "Preferences"
    case containers = "Containers"
    case savedState = "Saved Application State"
}

/// A file or folder that belongs to the app and to no other app of the inventory.
public struct OwnedApplicationFile: Equatable, Sendable {
    public enum Evidence: Equatable, Sendable {
        /// The name is exactly the identifier, in any letter case, with the suffix that macOS gives in this location.
        case name
        /// The metadata that macOS keeps in the container names the identifier.
        case containerMetadata
    }

    public let url: URL
    public let location: ApplicationFileLocation
    /// The bundle identifier that matched, as the app spells it: its own, or of an extension or helper inside it.
    public let identifier: String
    public let evidence: Evidence
}

/// Something that looks related and is not the app's own.
public struct RejectedApplicationFile: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// Another copy, or another app with this identifier inside, uses the same file.
        case sharedWith([URL])
        /// The name starts like this app's identifier, but it is the identifier of another app.
        case belongsTo([URL])
        /// A group or team name: several apps may use it.
        case sharedContainer
        /// The container has the name of this app and the metadata of this other identifier.
        case containerOf(String)
        /// The entry, or a folder on the way to it, is a symbolic link.
        case symbolicLink
    }

    public let url: URL
    public let location: ApplicationFileLocation
    public let reason: Reason
}

/// Something that could not be decided. It is never safe to treat it as the app's own.
public struct UnknownApplicationFile: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// The app has no identifier to compare with, or its metadata cannot be read. `url` is the app.
        case noIdentifier
        /// The folder, the entry or the metadata of the container cannot be read.
        case unreadable
        /// The name continues this app's identifier; no installed app explains it.
        case similarIdentifier
        /// The identifier matches, but these apps are unreadable or, with an empty list, the
        /// inventory is not complete: another copy may use the file.
        case unverifiedInventory([URL])
        /// A file where macOS makes a folder, or the other way around.
        case unexpectedKind
        /// This many containers have an opaque name and no readable metadata. `url` is their folder.
        case unidentifiedContainers(Int)
    }

    public let url: URL
    public let reason: Reason
}

/// What is known about the files of one app, each list in the order of the paths.
///
/// It is never the whole truth: an app may keep files under another name or in another folder, and
/// this says nothing about them. Do not tell a person that every trace was found.
public struct ApplicationFiles: Equatable, Sendable {
    public var owned: [OwnedApplicationFile] = []
    public var rejected: [RejectedApplicationFile] = []
    public var unknown: [UnknownApplicationFile] = []
}

public enum ApplicationOwnership {
    /// The files of `app` in `home/Library`. Nothing is changed and no symbolic link below `home` is followed.
    public static func files(of app: InstalledApplication, inventory: ApplicationInventory, home: URL,
                             fileManager: FileManager = .default) -> ApplicationFiles {
        guard case .identifier(let identifier) = app.identity, isUsable(identifier) else {
            return ApplicationFiles(unknown: [UnknownApplicationFile(url: app.url, reason: .noIdentifier)])
        }
        var search = Search(app: app, identifier: identifier, inventory: inventory, fileManager: fileManager)
        let library = home.appendingPathComponent("Library", isDirectory: true)
        for location in ApplicationFileLocation.allCases {
            let folder = library.appendingPathComponent(location.rawValue, isDirectory: true)
            guard search.isFolder(library, location), search.isFolder(folder, location) else { continue }
            search.look(in: folder, location)
            if location == .preferences {
                let byHost = folder.appendingPathComponent("ByHost", isDirectory: true)
                if search.isFolder(byHost, location) { search.look(in: byHost, location, byHost: true) }
            }
        }
        search.files.owned.sort { $0.url.path < $1.url.path }
        search.files.rejected.sort { $0.url.path < $1.url.path }
        search.files.unknown.sort { $0.url.path < $1.url.path }
        return search.files
    }

    /// A reverse-DNS name. A single word such as `Notes` would match folders that are named for people.
    static func isUsable(_ identifier: String) -> Bool {
        identifier.range(of: #"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$"#, options: .regularExpression) != nil
    }
}

private struct Search {
    private static let containerMetadata = ".com.apple.containermanagerd.metadata.plist"

    let fileManager: FileManager
    /// The identifier of the app, then those inside it that continue it, as Apple requires of an
    /// extension. A helper with a foreign identifier, such as one of Sparkle, is in many apps.
    /// Lowercased, like every comparison here, with the spelling of the metadata as the value.
    let own: [String: String]
    let identifier: String
    let others: [InstalledApplication]
    let unreadable: [URL]
    let isComplete: Bool
    var files = ApplicationFiles()

    init(app: InstalledApplication, identifier: String, inventory: ApplicationInventory, fileManager: FileManager) {
        let stem = identifier.lowercased() + "."
        self.fileManager = fileManager
        self.identifier = identifier
        let all = app.embeddedIdentifiers.filter { ApplicationOwnership.isUsable($0) && $0.lowercased().hasPrefix(stem) }.sorted() + [identifier]
        own = Dictionary(all.map { ($0.lowercased(), $0) }) { $1 }
        let path = Self.resolved(app.url)
        others = inventory.applications.filter { Self.resolved($0.url) != path }
        unreadable = others.filter { $0.identity == .unreadable }.map(\.url)
        isComplete = inventory.isComplete
    }

    private static func resolved(_ url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }

    /// True for a real folder. A missing one has nothing to say; a link and an unreadable one are noted once.
    mutating func isFolder(_ folder: URL, _ location: ApplicationFileLocation) -> Bool {
        switch fileManager.kind(of: folder.path) {
        case .found(.typeDirectory): return true
        case .found(.typeSymbolicLink):
            if !files.rejected.contains(where: { $0.url == folder }) { reject(folder, location, .symbolicLink) }
        case .found: doubt(folder, .unexpectedKind)
        case .unreadable: doubt(folder, .unreadable)
        case .missing: break
        }
        return false
    }

    mutating func look(in folder: URL, _ location: ApplicationFileLocation, byHost: Bool = false) {
        guard case .found(let names) = fileManager.entries(of: folder.path) else {
            doubt(folder, .unreadable)
            return
        }
        var unidentified = 0
        for name in names {
            let url = folder.appendingPathComponent(name)
            if location == .containers, UUID(uuidString: name) != nil {
                // Containers of iPhone and iPad apps: only the metadata tells whose they are.
                guard case .found(.typeDirectory) = fileManager.kind(of: url.path) else { continue }
                guard case .found(let owner?) = containerOwner(url) else { unidentified += 1; continue }
                judge(url, location, named: owner, evidence: .containerMetadata)
            } else if let stem = Self.stem(of: name, location, byHost: byHost) {
                judge(url, location, named: stem, evidence: .name)
            }
        }
        if unidentified > 0 { doubt(folder, .unidentifiedContainers(unidentified)) }
    }

    /// The identifier part of a name, or nil when macOS does not name files of an app like this here.
    private static func stem(of name: String, _ location: ApplicationFileLocation, byHost: Bool) -> String? {
        func without(_ suffix: String) -> String? { name.hasSuffix(suffix) ? String(name.dropLast(suffix.count)) : nil }
        switch location {
        case .applicationSupport, .caches, .containers: return name
        case .logs: return without(".log") ?? name
        case .savedState: return without(".savedState")
        case .preferences:
            guard let stem = without(".plist"), byHost else { return without(".plist") }
            // `<identifier>.<UUID of this Mac>.plist`
            guard let dot = stem.lastIndex(of: "."), UUID(uuidString: String(stem[stem.index(after: dot)...])) != nil else { return nil }
            return String(stem[..<dot])
        }
    }

    private mutating func judge(_ url: URL, _ location: ApplicationFileLocation, named stem: String,
                                evidence: OwnedApplicationFile.Evidence) {
        let key = stem.lowercased(), mine = identifier.lowercased()
        func isMine(_ name: String) -> Bool { name == mine || name.hasPrefix(mine + ".") }
        guard isMine(key) else {
            if let rest = Self.withoutGroup(key), isMine(rest) { reject(url, location, .sharedContainer) }
            return
        }
        let match = own[key], exact = match != nil
        // The longest identifier wins: `com.example.app.beta.helper` is of the installed `com.example.app.beta`.
        let users = others.filter { other in
            other.identifiers.contains { key == $0 || (!exact && $0.count > mine.count && key.hasPrefix($0 + ".")) }
        }.map(\.url)
        guard users.isEmpty else {
            reject(url, location, exact ? .sharedWith(users) : .belongsTo(users))
            return
        }
        guard let match else { doubt(url, .similarIdentifier); return }

        let isFile = location == .preferences
        switch fileManager.kind(of: url.path) {
        case .missing: return
        case .unreadable: doubt(url, .unreadable); return
        case .found(.typeSymbolicLink): reject(url, location, .symbolicLink); return
        case .found(.typeDirectory) where !isFile: break
        case .found(.typeRegular) where location != .containers && location != .savedState: break
        case .found: doubt(url, .unexpectedKind); return
        }
        var evidence = evidence
        if location == .containers, evidence == .name {
            switch containerOwner(url) {
            case .missing: break
            case .unreadable, .found(nil): doubt(url, .unreadable); return
            case .found(let owner?):
                guard owner.lowercased() == key else { reject(url, location, .containerOf(owner)); return }
                evidence = .containerMetadata
            }
        }
        guard isComplete, unreadable.isEmpty else { doubt(url, .unverifiedInventory(unreadable)); return }
        files.owned.append(OwnedApplicationFile(url: url, location: location, identifier: match, evidence: evidence))
    }

    /// The rest of `group.<name>` or `<team>.<name>`, lowercased like the input.
    private static func withoutGroup(_ key: String) -> String? {
        guard let match = key.range(of: #"^([a-z0-9]{10}\.)?(group\.)?"#, options: .regularExpression), !match.isEmpty else { return nil }
        return String(key[match.upperBound...])
    }

    private func containerOwner(_ container: URL) -> FileAnswer<String?> {
        switch fileManager.propertyList(at: container.appendingPathComponent(Self.containerMetadata).path) {
        case .missing: return .missing
        case .unreadable: return .unreadable
        case .found(let metadata): return .found(metadata["MCMMetadataIdentifier"] as? String)
        }
    }

    private mutating func reject(_ url: URL, _ location: ApplicationFileLocation, _ reason: RejectedApplicationFile.Reason) {
        files.rejected.append(RejectedApplicationFile(url: url, location: location, reason: reason))
    }

    private mutating func doubt(_ url: URL, _ reason: UnknownApplicationFile.Reason) {
        let file = UnknownApplicationFile(url: url, reason: reason)
        if !files.unknown.contains(file) { files.unknown.append(file) }
    }
}

/// An answer of the disk that keeps "it is not there" apart from "it cannot be read".
enum FileAnswer<Value> {
    case found(Value)
    case missing
    case unreadable
}

extension FileManager {
    /// The type of the item itself; a symbolic link is not followed.
    func kind(of path: String) -> FileAnswer<FileAttributeType> {
        do {
            guard let type = try attributesOfItem(atPath: path)[.type] as? FileAttributeType else { return .unreadable }
            return .found(type)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return .missing
        } catch {
            return .unreadable
        }
    }

    /// The names in a folder, sorted.
    func entries(of path: String) -> FileAnswer<[String]> {
        if let names = try? contentsOfDirectory(atPath: path) { return .found(names.sorted()) }
        // The error of a listing says "no such file" also for a folder behind a closed one.
        if case .missing = kind(of: path) { return .missing }
        return .unreadable
    }

    func bytes(at path: String) -> FileAnswer<Data> {
        if let data = contents(atPath: path) { return .found(data) }
        if case .missing = kind(of: path) { return .missing }
        return .unreadable
    }

    func propertyList(at path: String) -> FileAnswer<[String: Any]> {
        switch bytes(at: path) {
        case .missing: return .missing
        case .unreadable: return .unreadable
        case .found(let data):
            guard let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return .unreadable }
            return .found(list)
        }
    }
}

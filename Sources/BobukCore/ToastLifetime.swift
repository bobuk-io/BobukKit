// When toasts appear, wait and expire: the pure rules behind BobukUI's `ToastController`.
// A toast waits until the user is back (the first pointer movement, click or key press after it
// appeared), then lives for its duration. Up to three stand at once, each with its own deadline.
import Foundation

/// What a toast tells the user. Warnings and errors stay longer and survive a full stack.
public enum ToastKind: String, CaseIterable, Codable, Sendable {
    /// Something worked ("Copied"). 3 s after the user is back.
    case confirmation
    /// Something worked only in part ("Copied, not pasted"). 6 s.
    case warning
    /// Something failed ("Could not open the event"). 6 s.
    case error

    /// Seconds the toast stays after the user's first input.
    public var defaultDuration: TimeInterval { self == .confirmation ? 3 : 6 }

    /// A full stack evicts only confirmations; warnings and errors are never pushed out.
    public var isEvictable: Bool { self == .confirmation }
}

/// One toast of a `ToastStack`. Times are seconds on one monotonic clock
/// (`ProcessInfo.systemUptime` in the app, a fake clock in tests).
public struct ToastEntry: Identifiable, Equatable, Sendable {
    public let id: Int
    public let message: String
    public let kind: ToastKind
    /// Seconds after the deadline starts.
    public let duration: TimeInterval
    /// When the toast appeared. Only input after this moment starts its deadline.
    public let shownAt: TimeInterval
    /// When the toast goes away; nil while it waits for the user's input.
    public fileprivate(set) var deadline: TimeInterval?

    public var isWaitingForInput: Bool { deadline == nil }
}

/// The toasts on screen, oldest first: the newest is the last entry and stands at the bottom.
public struct ToastStack: Equatable, Sendable {
    public static let defaultCapacity = 3

    /// What `push` did with an incoming toast.
    public enum Admission: Equatable, Sendable {
        /// Added at the bottom; `evicted` is the oldest confirmation it replaced on a full stack.
        case added(ToastEntry, evicted: ToastEntry?)
        /// The stack was full of warnings and errors: the incoming toast was not shown.
        case dropped
    }

    public let capacity: Int
    public private(set) var entries: [ToastEntry] = []
    private var nextID = 1

    public init(capacity: Int = ToastStack.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    public var isEmpty: Bool { entries.isEmpty }
    /// True while some toast still waits for the user's input.
    public var isWaitingForInput: Bool { entries.contains { $0.isWaitingForInput } }
    /// The earliest started deadline, nil when none has started.
    public var nextDeadline: TimeInterval? { entries.compactMap(\.deadline).min() }

    /// Adds a toast at `now`. A nil or non-positive `duration` takes the kind's default. On a full
    /// stack the oldest confirmation leaves; with no confirmation the incoming toast is dropped.
    @discardableResult
    public mutating func push(_ message: String, kind: ToastKind = .confirmation,
                              duration: TimeInterval? = nil, at now: TimeInterval) -> Admission {
        var evicted: ToastEntry?
        if entries.count >= capacity {
            guard let index = entries.firstIndex(where: { $0.kind.isEvictable }) else { return .dropped }
            evicted = entries.remove(at: index)
        }
        let seconds = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? kind.defaultDuration
        let entry = ToastEntry(id: nextID, message: message, kind: kind, duration: seconds, shownAt: now)
        nextID += 1
        entries.append(entry)
        return .added(entry, evicted: evicted)
    }

    /// The user's last input was at `lastInput`. Starts the deadline of every waiting toast shown
    /// before it, once: a started deadline never moves. Returns the ids whose deadlines started.
    @discardableResult
    public mutating func noteInput(at lastInput: TimeInterval) -> [ToastEntry.ID] {
        var started: [ToastEntry.ID] = []
        for index in entries.indices where entries[index].deadline == nil && lastInput > entries[index].shownAt {
            entries[index].deadline = lastInput + entries[index].duration
            started.append(entries[index].id)
        }
        return started
    }

    /// Removes and returns the toasts whose deadline is at or before `now`.
    @discardableResult
    public mutating func expire(at now: TimeInterval) -> [ToastEntry] {
        let gone = entries.filter { ($0.deadline ?? .infinity) <= now }
        entries.removeAll { ($0.deadline ?? .infinity) <= now }
        return gone
    }

    /// Seconds from `now` until the stack must be looked at again: the next deadline, or
    /// `pollInterval` while a toast waits for input (whichever is sooner); nil when nothing is due.
    public func nextCheck(after now: TimeInterval, pollInterval: TimeInterval) -> TimeInterval? {
        var wait: TimeInterval?
        if let deadline = nextDeadline { wait = max(0, deadline - now) }
        if isWaitingForInput { wait = min(wait ?? pollInterval, pollInterval) }
        return wait
    }

    public mutating func removeAll() { entries.removeAll() }
}

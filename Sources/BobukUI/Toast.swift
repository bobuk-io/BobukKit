// Short messages near the top of the screen with the pointer ("Safari: app not found"), from Ting.
// Click-through, never activates the app. A toast waits until the user is back (the first pointer
// movement, click or key press in any app), then hides after its duration. Up to three stack,
// newest at the bottom. The rules live in BobukCore's `ToastStack`.
import AppKit
import CoreGraphics
import SwiftUI
import BobukCore

/// The user's last input in any app, read with `CGEventSource` (no event tap, no permission).
public enum ToastInput {
    /// Pointer movement, clicks and key presses. Hardware input only: the app's own synthetic
    /// key presses (a pasted ⌘V) do not count as the user being back.
    public static let eventTypes: [CGEventType] = [
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown,
    ]

    /// Seconds since the latest of `eventTypes`.
    public static func secondsSinceLastInput() -> TimeInterval {
        eventTypes.map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? .infinity
    }
}

/// The clock, the user's input, the timer and the screen of a `ToastController`. Tests pass fakes.
struct ToastEnvironment {
    var now: () -> TimeInterval
    var secondsSinceLastInput: () -> TimeInterval
    /// Runs `work` on the main actor after the delay; returns a cancel action.
    var schedule: (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void
    /// The visible frame of the screen the stack belongs on (the pointer's).
    var screenArea: @MainActor () -> CGRect?
    /// Puts the panel on screen without activating the app.
    var present: @MainActor (NSPanel) -> Void

    static let live = ToastEnvironment(
        now: { ProcessInfo.processInfo.systemUptime },
        secondsSinceLastInput: ToastInput.secondsSinceLastInput,
        schedule: { delay, work in
            let item = DispatchWorkItem { MainActor.assumeIsolated { work() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            return { item.cancel() }
        },
        screenArea: { Screens.underPointer?.visibleFrame },
        present: { $0.orderFrontRegardless() }
    )
}

@MainActor public final class ToastController {
    /// Distance from the top of the screen's visible area to the stack.
    public static let topInset: CGFloat = 80
    /// How often a waiting toast checks for the user's input.
    public static let pollInterval: TimeInterval = 0.2

    private(set) var panel: BobukPanel?
    private var hosting: NSHostingView<ToastStackView>?
    private var stack: ToastStack
    private var area: CGRect?
    private var cancelPending: (() -> Void)?
    private let staticPalette: PickerPalette
    private let theme: ThemeStore?
    private let mark: AnyView?
    private let environment: ToastEnvironment

    /// `mark` is the app's small logo before the text.
    public convenience init(palette: PickerPalette, mark: AnyView? = nil) {
        self.init(palette: palette, theme: nil, mark: mark, environment: .live)
    }

    /// Uses live colors from `theme` each time a toast is shown.
    public convenience init(theme: ThemeStore, mark: AnyView? = nil) {
        self.init(palette: theme.pickerPalette, theme: theme, mark: mark, environment: .live)
    }

    init(palette: PickerPalette, theme: ThemeStore?, mark: AnyView?, environment: ToastEnvironment,
         capacity: Int = ToastStack.defaultCapacity) {
        self.staticPalette = palette
        self.theme = theme
        self.mark = mark
        self.environment = environment
        self.stack = ToastStack(capacity: capacity)
    }

    public var isVisible: Bool { panel?.isVisible == true }
    /// The toasts on screen, oldest first (the newest stands at the bottom).
    public var entries: [ToastEntry] { stack.entries }
    /// True while a check of the input or a deadline is scheduled.
    var hasPendingWork: Bool { cancelPending != nil }

    /// Shows `message` at the bottom of the stack. It waits for the user's next pointer movement,
    /// click or key press in any app, then stays `duration` seconds (nil: 3 s for a confirmation,
    /// 6 s for a warning or an error). A full stack drops its oldest confirmation; a stack of three
    /// warnings and errors drops the incoming toast instead.
    @discardableResult
    public func show(_ message: String, kind: ToastKind = .confirmation,
                     duration: TimeInterval? = nil) -> ToastStack.Admission {
        let now = environment.now()
        stack.expire(at: now)
        let admission = stack.push(message, kind: kind, duration: duration, at: now)
        if case .added = admission {
            area = environment.screenArea() ?? area
            render()
            if let panel { environment.present(panel) }
        }
        scheduleCheck(now: now)
        return admission
    }

    /// Hides every toast at once and cancels their timers.
    public func hide() {
        cancelPending?()
        cancelPending = nil
        stack.removeAll()
        panel?.orderOut(nil)
    }

    private func check() {
        cancelPending = nil
        let now = environment.now()
        if stack.isWaitingForInput {
            stack.noteInput(at: now - environment.secondsSinceLastInput())
        }
        if !stack.expire(at: now).isEmpty { render() }
        scheduleCheck(now: now)
    }

    private func scheduleCheck(now: TimeInterval) {
        cancelPending?()
        cancelPending = nil
        guard !stack.isEmpty else {
            panel?.orderOut(nil)
            return
        }
        guard let wait = stack.nextCheck(after: now, pollInterval: Self.pollInterval) else { return }
        cancelPending = environment.schedule(wait) { [weak self] in self?.check() }
    }

    /// Lays the stack out in the panel, its top edge `topInset` below the top of `area`.
    private func render() {
        guard !stack.isEmpty else {
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? BobukPanel(contentRect: .zero, kind: .hud)
        self.panel = panel
        if let theme { panel.appearance = theme.chromeAppearance }
        let view = ToastStackView(entries: stack.entries, palette: theme?.pickerPalette ?? staticPalette, mark: mark)
        let hosting = self.hosting ?? NSHostingView(rootView: view)
        hosting.rootView = view
        if panel.contentView !== hosting { panel.contentView = hosting }
        self.hosting = hosting
        let size = hosting.fittingSize
        if let area {
            panel.setFrame(PanelPlacement.frame(size: size, in: area, anchor: .top(inset: Self.topInset), margin: 0),
                           display: true)
        } else {
            panel.setContentSize(size)
        }
    }
}

/// The stack as `ToastController` draws it, for offline renders and previews.
public struct ToastStackView: View {
    let entries: [ToastEntry]
    let palette: PickerPalette
    let mark: AnyView?

    public init(entries: [ToastEntry], palette: PickerPalette, mark: AnyView? = nil) {
        self.entries = entries
        self.palette = palette
        self.mark = mark
    }

    public var body: some View {
        VStack(spacing: 6) {
            ForEach(entries) { entry in
                ToastView(entry: entry, palette: palette, mark: mark)
            }
        }
        .padding(12)
    }
}

private struct ToastView: View {
    let entry: ToastEntry
    let palette: PickerPalette
    let mark: AnyView?

    var body: some View {
        let urgent = entry.kind != .confirmation
        HStack(spacing: 8) {
            if let mark { mark }
            Text(entry.message).font(.system(size: 12)).foregroundStyle(Color(nsColor: palette.text)).lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: 420)
        .background(Color(nsColor: palette.surface), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(nsColor: urgent ? palette.accent : palette.border),
                                        lineWidth: urgent ? 1.5 : 0.75))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }

    private var label: String {
        switch entry.kind {
        case .confirmation: entry.message
        case .warning: "Warning: \(entry.message)"
        case .error: "Error: \(entry.message)"
        }
    }
}

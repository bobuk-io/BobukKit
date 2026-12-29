import Accelerate
import AppKit
import BobukCore
import SwiftUI
import BobukUI
import BobukUpdates

// Offline, invisible windows: no activation, live websites, key presses or user settings.
@MainActor func render(width: CGFloat, dark: Bool, output: URL) throws {
    let palette = PickerPalette(surface: dark ? NSColor(calibratedWhite: 0.12, alpha: 1) : NSColor(calibratedWhite: 0.96, alpha: 1),
        text: dark ? .white : .black, secondary: dark ? .lightGray : .darkGray,
        accent: dark ? NSColor.systemOrange : NSColor.systemBlue, border: .gray,
        badgeInk: dark ? .black : .white)
    let aliases = ["HA", "NOTES", "A-VERY-LONG-ALIAS"]
    let badgeWidth = PickerMetrics.badgeWidth(for: aliases)
    let content = VStack(alignment: .leading, spacing: 0) {
        PickerSearchField(text: .constant("notes"), placeholder: "Alias or address",
                          accessibilityLabel: "Search demo items", palette: palette).padding(16)
        Divider()
        VStack(spacing: 0) {
            ForEach(Array(aliases.enumerated()), id: \.element) { index, alias in
                PickerRow(selected: index == 1, palette: palette) {
                    HStack(spacing: PickerMetrics.columnSpacing) {
                        PickerBadge(alias, width: badgeWidth, palette: palette)
                        Text(AttributedString.highlighting(["Home Control", "Project Notes", "Long labels stay inside the row"][index],
                                                            query: "notes", color: Color(nsColor: palette.accent)))
                            .font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                }
            }
            PickerRow(selected: false, palette: palette) {
                HStack(spacing: PickerMetrics.columnSpacing) {
                    PickerBadge("↺", width: badgeWidth, palette: palette, emphasized: false)
                    Text("https://example.com/demo").font(.system(size: 13)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        }.padding(.horizontal, 6).padding(.vertical, 4)
        Divider()
        ShortcutFooter([.init("↩", "open in this profile"), .init("⌘↩", "new window"),
                        .init("↑↓", "choose"), .init("⌘C", "copy URL"), .init("esc", "close")],
                       palette: palette, onSettings: {})
            .padding(16)
    }
    .foregroundStyle(Color(nsColor: palette.text))
    .padding(.top, PickerMetrics.accentHeight)
    .frame(width: width)
    .pickerPanel(palette: palette)
    let hosting = NSHostingView(rootView: content)
    let size = hosting.fittingSize
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = hosting
    hosting.setFrameSize(size)
    hosting.layoutSubtreeIfNeeded()
    guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { throw CocoaError(.fileWriteUnknown) }
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: output)
    window.close()
    print(output.path)
}

/// A window in the shared shell: accent, strip with close (left) and app buttons (right), body.
@MainActor func renderWindow(dark: Bool, output: URL) throws {
    let palette = PickerPalette.bobukAmber
    let back = StripButton(glyph: .back, label: "Back · ⌘←")
    let start = StripButton(glyph: .start, label: "Start page")
    let forward = StripButton(glyph: .forward, label: "Forward · ⌘→")
    forward.isEnabled = false
    let window = ChromeWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 300), style: palette.chromeStyle,
                              trailing: [back, start, forward], showsTitle: true)
    window.title = "Demo Settings"
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.setContent(VStack(alignment: .leading, spacing: 12) {
        MonoLabel("General").foregroundStyle(Color(nsColor: palette.secondary))
        Text("Window controls live in the strip. Content never draws its own close button.")
            .foregroundStyle(Color(nsColor: palette.text))
        HStack(spacing: 4) {
            ForEach(Glyph.allCases, id: \.self) { glyph in
                GlyphImage(glyph, size: 14).foregroundStyle(Color(nsColor: palette.text)).frame(width: 24, height: 24)
            }
        }
        HStack {
            Button("Cancel") {}.buttonStyle(QuietButtonStyle(palette: palette))
            Button("Save") {}.buttonStyle(QuietButtonStyle(palette: palette, prominent: true))
            GlyphButton(.close, label: "Dismiss", palette: palette) {}
        }
        Spacer()
    }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(Color(nsColor: palette.surface)))
    guard let view = window.contentView else { return }
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: output)
    window.close()
    print(output.path)
}

/// A themed settings window built with `ChromeWindow(theme:)`, `ThemeSettingsSection` and `.themedSurface`.
@MainActor func renderThemedSettings(preset: ThemePreset, dark: Bool, output: URL) throws {
    let suite = UserDefaults(suiteName: "bobukkit-gallery-\(UUID().uuidString)")!
    let store = ThemeStore(defaults: suite, defaultAppearance: dark ? .dark : .light,
                           defaultPreset: preset, appliesToApplication: false)
    let window = ChromeWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 420), theme: store,
                              resizable: false, showsTitle: true)
    window.title = "Settings — \(preset.title)"
    window.setContent(
        VStack(alignment: .leading, spacing: 14) {
            ThemeSettingsSection(theme: store)
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .themedSurface(store)
    )
    guard let view = window.contentView else { return }
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: output)
    window.close()
    print(output.path)
}

/// `cacheDisplay` leaves a SwiftUI `ScrollView` blank: draws the visible part of its document over it.
@MainActor func drawScrolledContent(of root: NSView, background: NSColor, into bitmap: NSBitmapImageRep) {
    func scrollViews(_ view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    for scroll in scrollViews(root) {
        guard let document = scroll.documentView else { continue }
        let visible = scroll.documentVisibleRect
        guard let part = document.bitmapImageRepForCachingDisplay(in: visible) else { continue }
        // The document has no background of its own, and a new bitmap may start opaque white.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: part)
        background.setFill()
        NSRect(origin: .zero, size: part.size).fill()
        NSGraphicsContext.restoreGraphicsState()
        document.cacheDisplay(in: visible, to: part)
        func place(_ view: NSView) -> NSRect {
            var frame = root.convert(view.bounds, from: view)
            if root.isFlipped { frame.origin.y = root.bounds.height - frame.maxY }
            return frame
        }
        background.setFill()
        place(scroll).fill()
        part.draw(in: place(scroll.contentView))
    }
}

/// A minimalist ACP chat window built with `ChromeWindow(theme:)` and `AgentChatView`.
@MainActor func renderChat(preset: ThemePreset, dark: Bool, scale: Double = 1, sendKey: ChatSendKey = .commandReturn,
                            restored: [AgentChatSession.TranscriptEntry] = [], output: URL) throws {
    let suite = UserDefaults(suiteName: "bobukkit-gallery-chat-\(UUID().uuidString)")!
    let store = ThemeStore(defaults: suite, defaultAppearance: dark ? .dark : .light,
                           defaultPreset: preset, appliesToApplication: false)
    let session = AgentChatSession(makeClient: { throw ACPError.disconnected })
    if !restored.isEmpty { session.restoreTranscript(restored) }
    let window = ChromeWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 420), theme: store,
                              trailing: [StripButton(glyph: .plus, label: "New chat"),
                                         StripButton(glyph: .settings, label: "Settings · ⌘,")],
                              showsTitle: true)
    window.title = "Agent Chat"
    window.setContent(
        AgentChatView(
            session: session,
            agent: "Local agent",
            intro: "Text-only session without file access.",
            starters: ["Draft a rule for PDF invoices", "Summarize recent changes"],
            sandboxed: .constant(true),
            tokens: store.tokens
        )
        .chatTextScale(scale)
        .chatSendKey(sendKey)
        .themedSurface(store)
    )
    guard let view = window.contentView else { return }
    view.layoutSubtreeIfNeeded()
    // A restored transcript scrolls to its end after the first layout.
    if !restored.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.8)) }
    view.displayIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    if !restored.isEmpty { drawScrolledContent(of: view, background: NSColor(store.tokens.panelColor), into: bitmap) }
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: output)
    window.close()
    print(output.path)
}

/// Assistant replies built with `ChatAssistantReply`: a finished Markdown reply and a streaming one.
@MainActor func renderReply(preset: ThemePreset, dark: Bool, scale: Double = 1, output: URL) throws {
    let tokens = ThemeTokens(colors: preset.colors(dark: dark))
    let sample = """
    ## Plan for the invoice rule

    The rule matches **PDF invoices** from known senders and files them by month.

    - Match the sender with **one** regular expression
    - Keep the original name in `notes`
    1. Read the date from the first page
    2. Move the file to `Invoices/2026-12`

    ```swift
    let folder = "Invoices/\\(year)-\\(month)"
    ```

    | App | Memory |
    |---|---:|
    | ![Finder](app:com.apple.finder) Finder | 412 MB |
    | ![](terminal) node | 98 MB |
    | ![](app:no.such.app) Missing | 1 MB |

    - A list
      - with a nested item, ~~old~~ text and https://example.com
    """
    let content = VStack(alignment: .leading, spacing: 18) {
        ChatAssistantReply(markdown: sample, tokens: tokens, onRegenerate: {})
        ChatAssistantReply(markdown: "Reading the **first page** of each invoice…", status: "GENERATING · DEMO MODEL",
                           tokens: tokens)
    }
    .chatTextScale(scale)
    .padding(20)
    .frame(width: 460, alignment: .topLeading)
    .background(tokens.panelColor)
    let hosting = NSHostingView(rootView: content)
    let size = hosting.fittingSize
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = hosting
    hosting.setFrameSize(size)
    hosting.layoutSubtreeIfNeeded()
    // The icons of the table load in the background.
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { throw CocoaError(.fileWriteUnknown) }
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: output)
    window.close()
    print(output.path)
}

@MainActor func renderAgentSettings(preset: ThemePreset, dark: Bool, output: URL) throws {
    let suite = UserDefaults(suiteName: "bobukkit-gallery-agent-settings-\(UUID().uuidString)")!
    let store = ThemeStore(defaults: suite, defaultAppearance: dark ? .dark : .light,
                           defaultPreset: preset, appliesToApplication: false)
    let prefs = AgentChatPreferences(defaults: suite, defaultAgent: .antigravity)
    prefs.model = "gemini-4-neon"
    prefs.effort = "medium"
    let window = ChromeWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 270), theme: store,
                              resizable: false, showsTitle: true)
    window.title = "AI Agent"
    window.setContent(
        VStack(alignment: .leading, spacing: 14) {
            ThemedSection("AI Agent", tokens: store.tokens) {
                AgentSettingsSection(preferences: prefs, tokens: store.tokens, autoProbe: false)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .themedSurface(store)
    )
    guard let view = window.contentView else { return }
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: output)
    window.close()
    print(output.path)
}

/// A stack of three toasts (confirmation, warning, error), newest at the bottom.
@MainActor func renderToasts(preset: ThemePreset, dark: Bool, output: URL) throws {
    let suite = UserDefaults(suiteName: "bobukkit-gallery-toasts-\(UUID().uuidString)")!
    let store = ThemeStore(defaults: suite, defaultAppearance: dark ? .dark : .light,
                           defaultPreset: preset, appliesToApplication: false)
    var stack = ToastStack()
    stack.push("Copied to the clipboard", at: 0)
    stack.push("Copied, not pasted: the window closed", kind: .warning, at: 1)
    stack.push("Could not open the event. Check My Schedule.", kind: .error, at: 2)
    let mark = AnyView(Circle().fill(Color(nsColor: store.pickerPalette.accent)).frame(width: 10, height: 10))
    let content = VStack(spacing: ToastMetrics.spacing - 2 * ToastMetrics.margin) {
        ForEach(stack.entries) { entry in
            ToastCapsule(message: entry.message, kind: entry.kind,
                         indicator: entry.kind == .error ? .failure : nil, palette: store.pickerPalette, mark: mark)
        }
    }
        .background(Color(nsColor: dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.86, alpha: 1)))
    let hosting = NSHostingView(rootView: content)
    let size = hosting.fittingSize
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = store.chromeAppearance
    window.contentView = hosting
    hosting.setFrameSize(size)
    hosting.layoutSubtreeIfNeeded()
    guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { throw CocoaError(.fileWriteUnknown) }
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: output)
    window.close()
    print(output.path)
}

/// The toast capsule with a status indicator: a running task and the same task completed. The two
/// renders must have the same size: the indicator square does not change with its kind.
@MainActor func renderToast(indicator: ToastIndicator, message: String, dark: Bool, output: URL) throws -> CGSize {
    let palette = PickerPalette.bobukAmber
    let mark = AnyView(RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: palette.accent)).frame(width: 12, height: 12))
    let hosting = NSHostingView(rootView: ToastCapsule(message: message, indicator: indicator, palette: palette, mark: mark))
    let size = hosting.fittingSize
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = hosting
    hosting.setFrameSize(size)
    hosting.layoutSubtreeIfNeeded()
    guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { throw CocoaError(.fileWriteUnknown) }
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: output)
    window.close()
    print(output.path, "\(Int(size.width))×\(Int(size.height))")
    return size
}

// MARK: Control panel: the standard surface and the system material of macOS 26

/// The two surfaces of the same panel. Everything but the fill is shared.
enum PanelSurface: String, CaseIterable {
    case standard, material

    enum Fill { case opaque, material }

    /// The system material exists from macOS 26 on.
    static var hasMaterial: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    /// Reduce Transparency and an older system both give the opaque surface.
    func fill(reduceTransparency: Bool, hasMaterial: Bool = PanelSurface.hasMaterial) -> Fill {
        self == .material && hasMaterial && !reduceTransparency ? .material : .opaque
    }
}

/// The optional animation of a moving focus outline: none with Reduce Motion.
struct FocusMotion<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func animation(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .easeOut(duration: 0.15) }

    func body(content: Content) -> some View {
        content.animation(Self.animation(reduceMotion: reduceMotion), value: value)
    }
}

/// The panel color between the system material and the content.
enum MaterialVeil { static let opacity = 0.8 }

/// The system material alone, in the shape of the panel.
@available(macOS 26, *)
struct PanelGlass: View {
    var body: some View {
        Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: PickerMetrics.panelRadius, style: .circular))
    }
}

/// The accent rule and the border of `pickerPanel` over the system material. A veil of the panel color
/// keeps the text readable on any ground; the tint of the material itself renders wrong offline.
@available(macOS 26, *)
struct MaterialSurface: View {
    let palette: PickerPalette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PickerMetrics.panelRadius, style: .circular)
        ZStack(alignment: .top) {
            PanelGlass()
            shape.fill(Color(nsColor: palette.surface).opacity(MaterialVeil.opacity))
            Rectangle().fill(Color(nsColor: palette.accent)).frame(height: PickerMetrics.accentHeight)
            shape.inset(by: PickerMetrics.borderWidth / 2)
                .stroke(Color(nsColor: palette.border), lineWidth: PickerMetrics.borderWidth)
        }
        .clipShape(shape)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct PanelSurfaceModifier: ViewModifier {
    let surface: PanelSurface
    let palette: PickerPalette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(macOS 26, *), surface.fill(reduceTransparency: reduceTransparency) == .material {
            content.background(MaterialSurface(palette: palette))
        } else {
            content.pickerPanel(palette: palette)
        }
    }
}

/// Where the named parts of the panel were laid out.
@MainActor final class PanelFrames {
    static let space = "control-panel"
    var parts: [String: CGRect] = [:]
}

/// One panel with every state of the shared components; only `surface` differs between the variants.
struct ControlPanel: View {
    struct Item: Identifiable {
        let id: String
        let alias: String
        let title: String
        var selected = false
        var focused = false
        var command: ShortcutHint?
    }

    // One description of a command serves its row, its button and its hint.
    static let open = ShortcutHint("↩", "open", help: "Open the selected item")
    static let copy = ShortcutHint("⌘D", "duplicate", help: "Duplicate the selected item")
    static let reset = ShortcutHint("⌘R", "reset layout", role: .warning, help: "Reset the layout. Undo brings it back.")
    static let delete = ShortcutHint("⌘⌫", "delete profile", role: .destructive, help: "Delete the profile for good")
    static let close = ShortcutHint("esc", "close")
    static let commands: [(hint: ShortcutHint, title: String, symbol: String)] = [
        (open, "Open", "arrow.up.forward"), (copy, "Duplicate", "plus.square.on.square"),
        (reset, "Reset layout", "exclamationmark.triangle"), (delete, "Delete profile", "trash"),
    ]
    static let items: [Item] = [
        .init(id: "plain", alias: "HA", title: "Home Control"),
        .init(id: "selected", alias: "NOTES", title: "Selected: Project Notes", selected: true),
        .init(id: "focused", alias: "MAPS", title: "Keyboard focus: Map Layers", focused: true),
        .init(id: "selected-focused", alias: "A-VERY-LONG-ALIAS", title: "Selected with focus: a long alias", selected: true, focused: true),
        .init(id: "warning", alias: "⌘R", title: "Reset layout", command: reset),
        .init(id: "destructive", alias: "⌘⌫", title: "Delete profile", command: delete),
    ]
    static let width: CGFloat = 520

    let surface: PanelSurface
    let palette: PickerPalette
    let frames: PanelFrames
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        let badgeWidth = PickerMetrics.badgeWidth(for: Self.items.map(\.alias))
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8 * scale) {
                PickerSearchField(text: .constant("pro"), placeholder: "Search", accessibilityLabel: "Search the control panel",
                                  palette: palette)
                GlyphButton(.reload, label: "Refresh", palette: palette) {}
            }
            .padding(16)
            .modifier(Tracked(id: "search", frames: frames))
            Divider()
            VStack(spacing: 0) {
                ForEach(Self.items) { item in
                    PickerRow(selected: item.selected, focused: item.focused, palette: palette) {
                        HStack(spacing: PickerMetrics.columnSpacing) {
                            PickerBadge(item.alias, width: badgeWidth, palette: palette, emphasized: item.command == nil)
                            Text(item.title).scaledFont(size: 13).lineLimit(1)
                            Spacer(minLength: 0)
                            if let command = item.command { risk(command, id: item.id) }
                        }
                    }
                    .modifier(Tracked(id: "row " + item.id, frames: frames))
                }
            }
            .modifier(FocusMotion(value: Self.items.filter(\.focused).map(\.id)))
            .padding(.horizontal, 6).padding(.vertical, 4)
            Divider()
            HStack(spacing: 8 * scale) {
                ForEach(Self.commands, id: \.hint) { command in
                    Button {} label: { Label(command.title, systemImage: command.symbol) }
                        .buttonStyle(QuietButtonStyle(palette: palette, prominent: command.hint == Self.open, role: command.hint.role))
                        .help(command.hint.help ?? command.title)
                        .accessibilityLabel(command.hint.accessibilityDescription)
                        .modifier(Tracked(id: "button " + command.hint.action, frames: frames))
                }
            }
            .padding(.horizontal, 16).padding(.top, 12)
            ShortcutFooter(Self.commands.map(\.hint) + [Self.close], palette: palette, onSettings: {})
                .padding(16)
                .modifier(Tracked(id: "footer", frames: frames))
        }
        .foregroundStyle(Color(nsColor: palette.text))
        .padding(.top, PickerMetrics.accentHeight)
        .frame(width: Self.width * scale)
        .modifier(PanelSurfaceModifier(surface: surface, palette: palette))
        .coordinateSpace(.named(PanelFrames.space))
    }

    /// The word says the risk; the symbol and the color repeat it.
    private func risk(_ command: ShortcutHint, id: String) -> some View {
        HStack(spacing: 4 * scale) {
            if let symbol = command.role.symbolName { Image(systemName: symbol).scaledFont(size: 11) }
            MonoLabel(command.role == .warning ? "Warning" : "Destructive")
        }
        .foregroundStyle(Color(nsColor: palette.riskColor(for: command.role) ?? palette.secondary))
        .modifier(Tracked(id: "risk " + id, frames: frames))
    }

    private struct Tracked: ViewModifier {
        let id: String
        let frames: PanelFrames
        func body(content: Content) -> some View {
            content.background(GeometryReader { proxy in
                let _ = frames.parts[id] = proxy.frame(in: .named(PanelFrames.space))
                Color.clear
            })
        }
    }
}

/// How one picture of the panel is made.
struct PanelShot: Hashable {
    var surface: PanelSurface
    var dark = false
    var scale: CGFloat = 1
    var reduceTransparency = false
    var reduceMotion = false
    var gray = false

    var name: String {
        ["control-panel", surface.rawValue, dark ? "dark" : "light", scale == 1 ? nil : "\(Int(scale * 100))",
         reduceTransparency ? "reduced-transparency" : nil, reduceMotion ? "reduced-motion" : nil, gray ? "gray" : nil]
            .compactMap { $0 }.joined(separator: "-") + ".png"
    }

    /// Every picture of one surface: both appearances at 100% and 200%, the two settings, and gray.
    static func all(_ surface: PanelSurface) -> [PanelShot] {
        [false, true].flatMap { dark in
            [PanelShot(surface: surface, dark: dark), .init(surface: surface, dark: dark, scale: 2),
             .init(surface: surface, dark: dark, reduceTransparency: true), .init(surface: surface, dark: dark, reduceMotion: true),
             .init(surface: surface, dark: dark, gray: true), .init(surface: surface, dark: dark, scale: 2, gray: true)]
        }
    }
}

struct PanelRender {
    static let margin: CGFloat = 24
    static let pixels: CGFloat = 2
    let shot: PanelShot
    let bitmap: NSBitmapImageRep
    /// The bare colors behind the panel, without the material.
    let backdrop: NSBitmapImageRep
    let palette: PickerPalette
    /// In points from the top left corner of the panel.
    let frames: [String: CGRect]
    let size: CGSize

    /// The color at a point of the panel, or of the backdrop behind it.
    func color(_ x: CGFloat, _ y: CGFloat, behind: Bool = false) -> RGB {
        let bitmap = behind ? backdrop : bitmap
        let x = Int((x + Self.margin) * Self.pixels), y = Int((y + Self.margin) * Self.pixels)
        guard let data = bitmap.bitmapData, (0..<bitmap.pixelsWide).contains(x), (0..<bitmap.pixelsHigh).contains(y) else {
            return RGB(r: 0, g: 0, b: 0)
        }
        // The bytes are sRGB; `colorAt` would read them as calibrated RGB.
        let pixel = data + y * bitmap.bytesPerRow + x * 4
        return RGB(r: Double(pixel[0]) / 255, g: Double(pixel[1]) / 255, b: Double(pixel[2]) / 255)
    }

    /// One veil over the material hides about 90% of the backdrop, a second one 97% and more: then the
    /// picture no longer shows the material.
    static let materialCover = MaterialVeil.opacity...0.95

    /// The part of the backdrop that the panel hides, from 0 to 1, measured on the free left edge beside the
    /// rows. Each point counts by its distance to the panel color; nil when they are nowhere far enough apart.
    func backdropCover() -> Double? {
        guard let surface = palette.surface.rgb, let first = frames["row plain"], let last = frames["row destructive"] else { return nil }
        var product = 0.0, square = 0.0
        for y in stride(from: first.minY, to: last.maxY, by: 0.5) {
            let seen = color(3, y), ground = color(3, y, behind: true)
            for channel in [\RGB.r, \.g, \.b] {
                let distance = surface[keyPath: channel] - ground[keyPath: channel]
                product += (seen[keyPath: channel] - ground[keyPath: channel]) * distance
                square += distance * distance
            }
        }
        return square > 0.5 ? product / square : nil
    }

    /// The mean and the largest difference of a channel, in steps of 255, inside the panel.
    func difference(from other: PanelRender, inset: CGFloat = 16) -> (mean: Double, max: Int)? {
        guard let a = bitmap.bitmapData, let b = other.bitmap.bitmapData, size == other.size else { return nil }
        let edge = Int((Self.margin + inset) * Self.pixels), rows = edge..<(bitmap.pixelsHigh - edge)
        let count = (bitmap.pixelsWide - 2 * edge) * 4, length = vDSP_Length(count)
        guard count > 0, !rows.isEmpty else { return nil }
        var one = [Float](repeating: 0, count: count), two = one, sum = 0.0, most: Float = 0
        for y in rows {
            vDSP_vfltu8(a + y * bitmap.bytesPerRow + edge * 4, 1, &one, 1, length)
            vDSP_vfltu8(b + y * other.bitmap.bytesPerRow + edge * 4, 1, &two, 1, length)
            let steps = vDSP.absolute(vDSP.subtract(one, two))
            sum += Double(vDSP.sum(steps))
            most = max(most, vDSP.maximum(steps))
        }
        // The fourth channel, alpha, is 255 in both.
        return (sum / Double(rows.count * count / 4 * 3), Int(most))
    }

    /// The best contrast of a text pixel in `frame` with the ground at the frame's left edge.
    func textContrast(in frame: CGRect) -> Double {
        let ground = color(frame.minX - 2, frame.midY)
        var best = 1.0
        for y in stride(from: frame.minY, to: frame.maxY, by: 0.5) {
            for x in stride(from: frame.minX, to: frame.maxX, by: 0.5) { best = max(best, ground.contrast(with: color(x, y))) }
        }
        return best
    }
}

/// Replaces every opaque pixel with the gray of the same WCAG luminance, so contrasts stay as they are.
func removeColor(_ bitmap: NSBitmapImageRep) {
    guard let data = bitmap.bitmapData else { return }
    let linear = (0...255).map { value -> Double in RGB(r: Double(value) / 255, g: Double(value) / 255, b: Double(value) / 255).luminance }
    // The nearest gray of 1024 luminance steps.
    let grays = (0...1023).map { step -> UInt8 in
        let v = Double(step) / 1023
        return UInt8(((v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055) * 255).rounded())
    }
    for y in 0..<bitmap.pixelsHigh {
        var pixel = data + y * bitmap.bytesPerRow
        for _ in 0..<bitmap.pixelsWide {
            let luminance = 0.2126 * linear[Int(pixel[0])] + 0.7152 * linear[Int(pixel[1])] + 0.0722 * linear[Int(pixel[2])]
            let gray = grays[Int((luminance * 1023).rounded())]
            pixel[0] = gray; pixel[1] = gray; pixel[2] = gray
            pixel += 4
        }
    }
}

/// The colors behind the panel. A SwiftUI gradient dithers differently from run to run; this one gives
/// the same pixels every time, so two opaque pictures can be compared exactly.
func drawBackdrop(in bitmap: NSBitmapImageRep, dark: Bool) throws {
    let colors = (dark ? [0x5E5CE6, 0x000000, 0x40C8E0] : [0x32ADE6, 0xFFFFFF, 0xFF9500]).map(RGB.init(hex:))
        .map { CGColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) }
    guard let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext, let space = CGColorSpace(name: CGColorSpace.sRGB),
          let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) else { throw CocoaError(.fileWriteUnknown) }
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: bitmap.size.height), end: CGPoint(x: bitmap.size.width, y: 0), options: [])
}

/// Draws the panel without a window on the screen. `cacheDisplay` draws the real views but not the
/// system material, and `ImageRenderer` draws the material but not AppKit views: the picture is the
/// ground with the bare material below, the content with the veil, the strip and the border above. It
/// approximates the material: the live blur and refraction exist only in the window server.
@MainActor func renderPanel(_ shot: PanelShot) throws -> PanelRender {
    let palette = ThemeTokens(colors: ThemePreset.amber.colors(dark: shot.dark)).pickerPalette()
    let frames = PanelFrames()
    let panel = ControlPanel(surface: shot.surface, palette: palette, frames: frames)
        .environment(\.panelTextScale, shot.scale)
        .environment(\._accessibilityReduceTransparency, shot.reduceTransparency)
        .environment(\._accessibilityReduceMotion, shot.reduceMotion)
        .environment(\.colorScheme, shot.dark ? .dark : .light)
    let hosting = NSHostingView(rootView: panel.padding(PanelRender.margin))
    let size = hosting.fittingSize
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.isOpaque = false
    window.backgroundColor = .clear
    window.colorSpace = .sRGB // the same pixels on every display
    window.appearance = NSAppearance(named: shot.dark ? .darkAqua : .aqua)
    window.contentView = hosting
    defer { window.close() }
    hosting.setFrameSize(size)
    hosting.layoutSubtreeIfNeeded()

    func bitmap() throws -> NSBitmapImageRep {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * PanelRender.pixels),
                                         pixelsHigh: Int(size.height * PanelRender.pixels), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
            .retagging(with: .sRGB) else { throw CocoaError(.fileWriteUnknown) }
        rep.size = size
        return rep
    }
    let content = try bitmap()
    hosting.cacheDisplay(in: hosting.bounds, to: content)

    let backdrop = try bitmap()
    try drawBackdrop(in: backdrop, dark: shot.dark)
    guard var groundImage = backdrop.cgImage, let contentImage = content.cgImage else { throw CocoaError(.fileWriteUnknown) }
    if #available(macOS 26, *), shot.surface.fill(reduceTransparency: shot.reduceTransparency) == .material {
        let glass = ImageRenderer(content: ZStack {
            Image(decorative: groundImage, scale: PanelRender.pixels)
            PanelGlass().padding(PanelRender.margin)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, shot.dark ? .dark : .light))
        glass.scale = PanelRender.pixels
        guard let image = glass.cgImage else { throw CocoaError(.fileWriteUnknown) }
        groundImage = image
    }
    let result = try bitmap()
    guard let context = NSGraphicsContext(bitmapImageRep: result) else { throw CocoaError(.fileWriteUnknown) }
    for image in [groundImage, contentImage] { context.cgContext.draw(image, in: CGRect(origin: .zero, size: size)) }
    context.flushGraphics()
    if shot.gray { removeColor(result) }
    return PanelRender(shot: shot, bitmap: result, backdrop: backdrop, palette: palette, frames: frames.parts,
                       size: CGSize(width: size.width - 2 * PanelRender.margin, height: size.height - 2 * PanelRender.margin))
}

/// Measures one picture. `faults` is empty when the panel keeps its promises.
@MainActor func inspect(_ render: PanelRender) -> (lines: [String], faults: [String]) {
    let shot = render.shot
    var lines: [String] = [], faults: [String] = []
    func check(_ good: Bool, _ text: String) {
        lines.append("\(good ? "ok  " : "FAIL") \(shot.name): \(text)")
        if !good { faults.append("\(shot.name): \(text)") }
    }
    func number(_ value: Double) -> String { String(format: "%.2f", value) }

    if !shot.gray, let accent = render.palette.accent.rgb {
        let seen = [0.25, 0.5, 0.75].map { render.color(render.size.width * $0, 1) }
        check(seen.allSatisfy { max(abs($0.r - accent.r), abs($0.g - accent.g), abs($0.b - accent.b)) < 0.03 }, "branded strip \(seen[1].hex)")
    }
    if !shot.gray, #available(macOS 26, *), shot.surface.fill(reduceTransparency: shot.reduceTransparency) == .material {
        let cover = render.backdropCover()
        check(cover.map(PanelRender.materialCover.contains) ?? false,
              "material and panel color hide \(cover.map { number($0 * 100) + "%" } ?? "an unknown part") of the backdrop")
    }
    let rows = ControlPanel.items.compactMap { render.frames["row " + $0.id] }
    let height = PickerMetrics.rowHeight * shot.scale
    check(rows.count == ControlPanel.items.count && rows.allSatisfy { abs($0.height - height) < 0.01 }
        && zip(rows, rows.dropFirst()).allSatisfy { abs($1.minY - $0.maxY) < 0.01 }, "\(rows.count) rows of \(Int(height)) pt without gaps")
    var fills: [String: RGB] = [:]
    for (item, row) in zip(ControlPanel.items, rows) {
        let edge = render.color(row.minX + 1, row.midY), fill = render.color(row.minX + 5, row.midY)
        fills[item.id] = fill
        let contrast = edge.contrast(with: fill)
        if item.focused { check(contrast >= 3, "\(item.id): outline to fill \(number(contrast)):1") }
        else { check(contrast < 1.1, "\(item.id): no outline") }
    }
    if let plain = fills["plain"], let selected = fills["selected"], let both = fills["selected-focused"] {
        check(plain.contrast(with: selected) > 1.05, "selection fill to panel \(number(plain.contrast(with: selected))):1")
        check(both.contrast(with: selected) < 1.1, "focus keeps the selection fill")
    }
    for id in ["warning", "destructive"] {
        guard let frame = render.frames["risk " + id] else { check(false, "no risk label \(id)"); continue }
        let contrast = render.textContrast(in: frame)
        check(contrast >= 4.5 && CGRect(origin: .zero, size: render.size).contains(frame),
              "risk label \(id) \(Int(frame.width))×\(Int(frame.height)) pt, \(number(contrast)):1")
    }
    return (lines, faults)
}

/// Both variants have the same size and the same frame for every part.
func layoutDifferences(_ a: PanelRender, _ b: PanelRender) -> [String] {
    var result: [String] = a.size == b.size ? [] : ["size \(a.size) and \(b.size)"]
    for id in Set(a.frames.keys).union(b.frames.keys).sorted() where a.frames[id] != b.frames[id] { result.append(id) }
    return result
}

/// Renders the panel in every variant of this runtime and compares the variants.
@MainActor func renderControlPanels(to output: URL) throws {
    var lines = ["macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
                 PanelSurface.hasMaterial ? "The material is an offline approximation: no live blur or refraction."
                                          : "The system material needs macOS 26: this runtime has only the standard panel."]
    var faults: [String] = []
    func note(_ good: Bool, _ text: String) {
        lines.append("\(good ? "ok  " : "FAIL") \(text)")
        if !good { faults.append(text) }
    }
    var standard: [PanelRender] = []
    for surface in PanelSurface.allCases where surface == .standard || PanelSurface.hasMaterial {
        for (index, shot) in PanelShot.all(surface).enumerated() {
            let render = try renderPanel(shot)
            guard let data = render.bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            let url = output.appendingPathComponent(shot.name)
            try data.write(to: url)
            print(url.path)
            let result = inspect(render)
            lines += result.lines
            faults += result.faults
            guard surface == .material else { standard.append(render); continue }
            let twin = standard[index]
            let differences = layoutDifferences(twin, render)
            note(differences.isEmpty, "\(shot.name) has the layout of \(twin.shot.name) \(differences.joined(separator: ", "))")
            guard let difference = render.difference(from: twin) else { continue } // another size: a fault already
            if shot.reduceTransparency {
                note(twin.bitmap.tiffRepresentation == render.bitmap.tiffRepresentation, "\(shot.name) is opaque: the same pixels as \(twin.shot.name)")
            } else {
                note(difference.mean > 0.5, "\(shot.name) shows the material: differs by \(String(format: "%.2f", difference.mean))/255 on average, \(difference.max)/255 at most")
            }
        }
    }
    try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: output.appendingPathComponent(GalleryOutput.comparison))
    if !faults.isEmpty { throw GalleryFault(text: "The control panel is wrong:\n" + faults.joined(separator: "\n")) }
}

struct GalleryFault: Error, CustomStringConvertible {
    let text: String
    var description: String { text }
}

/// The files a finished gallery has.
enum GalleryOutput {
    static let comparison = "control-panel-comparison.txt"
    static let themes = ["amber", "catppuccin", "kanagawa", "flexoki"]

    static func required(hasMaterial: Bool = PanelSurface.hasMaterial) -> [String] {
        var names = ["toast-running", "toast-completed", "chat-light-150", "reply-light-150", "agent-settings-light"]
        for side in ["light", "dark"] {
            names += ["picker-\(side)-340", "picker-\(side)-560"]
            names += ["window", "chat", "chat-restored", "reply", "toasts"].map { "\($0)-\(side)" }
            names += themes.map { "theme-\($0)-\(side)" }
        }
        let panels = PanelSurface.allCases.filter { $0 == .standard || hasMaterial }.flatMap(PanelShot.all)
        return names.map { $0 + ".png" } + panels.map(\.name) + [comparison]
    }

    /// Files that are absent, empty or no pictures.
    static func missing(in folder: URL, hasMaterial: Bool = PanelSurface.hasMaterial) -> [String] {
        required(hasMaterial: hasMaterial).filter { name in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)), !data.isEmpty else { return true }
            return name.hasSuffix(".png") && NSBitmapImageRep(data: data) == nil
        }
    }

    /// Removes the pictures of an earlier run, also those of a newer system: they prove nothing about this one.
    static func clear(_ folder: URL) throws {
        for name in required(hasMaterial: true) {
            let url = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }
}

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "/tmp/bobukkit-gallery", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
try GalleryOutput.clear(output)
try MainActor.assumeIsolated {
    _ = NSApplication.shared
    for dark in [false, true] {
        for width in [CGFloat(340), 560] {
            try render(width: width, dark: dark, output: output.appendingPathComponent("picker-\(dark ? "dark" : "light")-\(Int(width)).png"))
        }
        try renderWindow(dark: dark, output: output.appendingPathComponent("window-\(dark ? "dark" : "light").png"))
    }
    let running = try renderToast(indicator: .progress, message: "Backup Photos", dark: false,
                                  output: output.appendingPathComponent("toast-running.png"))
    let completed = try renderToast(indicator: .success, message: "Backup Photos", dark: false,
                                    output: output.appendingPathComponent("toast-completed.png"))
    precondition(running == completed, "toast capsule size changed with its indicator")
    for id in GalleryOutput.themes {
        if let preset = ThemePreset.named(id) {
            try renderThemedSettings(preset: preset, dark: true, output: output.appendingPathComponent("theme-\(id)-dark.png"))
            try renderThemedSettings(preset: preset, dark: false, output: output.appendingPathComponent("theme-\(id)-light.png"))
        }
    }
    if let sage = ThemePreset.named("sage") {
        try renderChat(preset: sage, dark: false, output: output.appendingPathComponent("chat-light.png"))
        try renderChat(preset: sage, dark: true, output: output.appendingPathComponent("chat-dark.png"))
        try renderChat(preset: sage, dark: false, scale: 1.5, sendKey: .return,
                       output: output.appendingPathComponent("chat-light-150.png"))
        let restored: [AgentChatSession.TranscriptEntry] = [
            .init(isUser: true, text: "Sort these invoices by month.", attachmentNames: ["march.pdf", "april.pdf"]),
            .init(isUser: false, text: "Both files are **invoices**:\n\n- `march.pdf` goes to `2026-03`\n- `april.pdf` goes to `2026-04`"),
            .init(isUser: true, text: "What should the rule look like?"),
            .init(isUser: false, text: "Match the sender first, then read the date.\n\n1. Match the sender\n2. Read the date from the first page\n3. Move the file to its month"),
            .init(isUser: true, text: "Write it for all senders."),
            .init(isUser: false, text: "For every sender the rule starts with", isInterrupted: true),
        ]
        try renderChat(preset: sage, dark: false, restored: restored, output: output.appendingPathComponent("chat-restored-light.png"))
        try renderChat(preset: sage, dark: true, restored: restored, output: output.appendingPathComponent("chat-restored-dark.png"))
        try renderAgentSettings(preset: sage, dark: false, output: output.appendingPathComponent("agent-settings-light.png"))
        try renderReply(preset: sage, dark: false, output: output.appendingPathComponent("reply-light.png"))
        try renderReply(preset: sage, dark: true, output: output.appendingPathComponent("reply-dark.png"))
        try renderReply(preset: sage, dark: false, scale: 1.5, output: output.appendingPathComponent("reply-light-150.png"))
    }
    if let amber = ThemePreset.named("amber") {
        try renderToasts(preset: amber, dark: false, output: output.appendingPathComponent("toasts-light.png"))
        try renderToasts(preset: amber, dark: true, output: output.appendingPathComponent("toasts-dark.png"))
    }
    do { try renderControlPanels(to: output) } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
}
let missing = GalleryOutput.missing(in: output)
if !missing.isEmpty {
    FileHandle.standardError.write(Data("Missing gallery output: \(missing.joined(separator: ", "))\n".utf8))
    exit(1)
}
print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString): \(GalleryOutput.required().count) files"
    + (PanelSurface.hasMaterial ? "" : "; the material variant needs macOS 26"))

// Small SwiftUI controls repeated across apps: the quiet bordered button (Splash Finish "Snooze",
// Ting dialogs), the mono tracked label and a glyph button for row actions (dismiss, remove).
import SwiftUI

private struct KeyboardFocusOverrideKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    /// Only for tests: a Button takes the focus only with Keyboard navigation on in System Settings.
    var keyboardFocusOverride: Bool? {
        get { self[KeyboardFocusOverrideKey.self] }
        set { self[KeyboardFocusOverrideKey.self] = newValue }
    }
}

/// Small bordered button. `prominent` fills it with the accent. A `role` with a risk colors the label
/// and the border, or the fill of a prominent button; give such a button a label that names the risk.
/// The keyboard focus of the button draws an outline.
public struct QuietButtonStyle: ButtonStyle {
    private let palette: PickerPalette
    private let prominent: Bool
    private let height: CGFloat
    private let prominentFill: NSColor?
    private let role: CommandRole

    /// `prominentFill` wins over the fill of the `role`.
    public init(palette: PickerPalette, prominent: Bool = false, height: CGFloat = 30, prominentFill: NSColor? = nil,
                role: CommandRole = .normal) {
        self.role = role
        self.palette = palette
        self.prominent = prominent
        self.height = height
        self.prominentFill = prominentFill
    }

    public func makeBody(configuration: Configuration) -> some View {
        QuietButton(configuration: configuration, palette: palette, prominent: prominent, height: height,
                    prominentFill: prominentFill, role: role)
    }

    private struct QuietButton: View {
        let configuration: Configuration
        let palette: PickerPalette
        let prominent: Bool
        let height: CGFloat
        let prominentFill: NSColor?
        let role: CommandRole
        @Environment(\.isFocused) private var focused
        @Environment(\.keyboardFocusOverride) private var focusOverride
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.isEnabled) private var enabled
        @Environment(\.panelTextScale) private var scale

        /// `isFocused` also reports a focused container around a button that cannot take the focus
        /// itself, and a button can take it only with Keyboard navigation on.
        private var showsFocus: Bool {
            focusOverride ?? (focused && NSApplication.shared.isFullKeyboardAccessEnabled)
        }

        var body: some View {
            let ink = Color(nsColor: palette.text)
            let risk = palette.riskColor(for: role)
            let fill = Color(nsColor: prominentFill ?? risk ?? palette.accent)
            let filledInk = prominentFill == nil ? palette.filledInk(for: role) : palette.badgeInk
            let border = risk.map { Color(nsColor: $0) } ?? ink.opacity(contrast == .increased ? 0.35 : 0.1)
            // Enlarged text may take a second line; the standard height is exact.
            let buttonHeight = height * scale
            configuration.label
                .font(.system(size: 12 * scale, weight: .medium))
                .padding(.horizontal, 13 * scale)
                .frame(minHeight: buttonHeight, maxHeight: scale > 1 ? nil : buttonHeight)
                .foregroundStyle(Color(nsColor: prominent ? filledInk : risk ?? palette.text))
                // A risk label keeps the contrast its color has on the plain surface.
                .background(prominent ? fill.opacity(configuration.isPressed ? 0.8 : 1)
                                      : ink.opacity(configuration.isPressed ? 0.14 : risk == nil ? 0.05 : 0),
                            in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(prominent ? .clear : border))
                // On a filled button the outline stands inside the fill, in the ink of its label.
                .keyboardFocusOutline(showsFocus, color: prominent ? filledInk : palette.text, cornerRadius: 6,
                                      inset: prominent ? 2 : 0)
                .opacity(enabled ? 1 : 0.45)
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}

/// Mono, tracked, upper-case label: "TING", "W / WEB", "04".
public struct MonoLabel: View {
    private let text: String
    private let size: CGFloat
    private let weight: Font.Weight
    private let tracking: CGFloat
    @Environment(\.panelTextScale) private var scale

    public init(_ text: String, size: CGFloat = 10, weight: Font.Weight = .semibold, tracking: CGFloat = 1.5) {
        self.text = text
        self.size = size
        self.weight = weight
        self.tracking = tracking
    }

    public var body: some View {
        Text(text.uppercased()).font(.system(size: size * scale, weight: weight, design: .monospaced)).tracking(tracking * scale)
    }
}

/// A square glyph button for an action inside content: dismiss a card, remove a history row.
/// Window controls are `StripButton`s in a `ChromeWindow` strip, not this.
/// The keyboard focus of the button draws an outline; a `role` with a risk colors the glyph.
public struct GlyphButton: View {
    private let glyph: Glyph
    private let label: String
    private let palette: PickerPalette
    private let width: CGFloat
    private let height: CGFloat
    private let glyphSize: CGFloat
    private let hoverFill: Bool
    private let help: String?
    private let role: CommandRole
    private let action: () -> Void
    @State private var hovering = false
    @FocusState private var focused: Bool
    @Environment(\.keyboardFocusOverride) private var focusOverride
    @Environment(\.panelTextScale) private var scale

    /// A `size`×`size` button with a hover fill.
    public init(_ glyph: Glyph, label: String, help: String? = nil, palette: PickerPalette, size: CGFloat = 22,
                role: CommandRole = .normal, action: @escaping () -> Void) {
        self.init(glyph, label: label, help: help, palette: palette, width: size, height: size, glyphSize: size * 0.5,
                  role: role, action: action)
    }

    /// A `width`×`height` hit area (a narrow row column) with a `glyphSize` glyph; `hoverFill: false`
    /// only brightens the glyph on hover.
    /// `help` is the tooltip when it differs from the spoken `label`.
    public init(_ glyph: Glyph, label: String, help: String? = nil, palette: PickerPalette, width: CGFloat, height: CGFloat,
                glyphSize: CGFloat, hoverFill: Bool = true, role: CommandRole = .normal, action: @escaping () -> Void) {
        self.help = help
        self.role = role
        self.glyph = glyph
        self.label = label
        self.palette = palette
        self.width = width
        self.height = height
        self.glyphSize = glyphSize
        self.hoverFill = hoverFill
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            GlyphImage(glyph, size: glyphSize * scale)
                .foregroundStyle(Color(nsColor: palette.riskColor(for: role) ?? (hovering ? palette.text : palette.secondary)))
                .frame(width: width * scale, height: height * scale)
                .background(Color(nsColor: palette.text).opacity(hoverFill && hovering ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 5))
                .keyboardFocusOutline(focusOverride ?? focused, color: palette.text, cornerRadius: 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .focusEffectDisabled() // the outline replaces the system ring
        .onHover { hovering = $0 }
        .help(help ?? label)
        .accessibilityLabel(label)
    }
}

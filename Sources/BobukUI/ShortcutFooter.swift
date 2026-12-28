import BobukCore
import SwiftUI

/// One description of a command: its keys, caption, risk, tooltip and spoken text. A footer shows it,
/// and a button of the same command takes its `role`, `help` and `accessibilityDescription` from it.
public struct ShortcutHint: Hashable, Identifiable {
    public let keys: String
    /// The caption.
    public let action: String
    public let role: CommandRole
    /// The tooltip; `nil` shows none.
    public let help: String?
    /// What VoiceOver reads instead of the keys and the caption.
    public let accessibilityDescription: String
    public var id: Self { self }

    public init(_ keys: String, _ action: String) {
        self.init(keys, action, role: .normal)
    }

    /// Without an `accessibilityDescription` VoiceOver reads the keys, the caption and the risk.
    public init(_ keys: String, _ action: String, role: CommandRole = .normal, help: String? = nil,
                accessibilityDescription: String? = nil) {
        self.keys = keys
        self.action = action
        self.role = role
        self.help = help
        let spoken = "\(keys): \(action)"
        self.accessibilityDescription = accessibilityDescription ?? role.spokenRisk.map { "\(spoken). \($0)" } ?? spoken
    }
}

private extension CommandRole {
    var spokenRisk: String? {
        switch self {
        case .normal: nil
        case .warning: L("Warning")
        case .destructive: L("Destructive")
        }
    }
}

/// Each shortcut and its caption stay together; complete groups wrap onto another line.
/// These are hints, never hidden keyboard handlers. Apps own all actual commands.
/// A hint with a risk has a symbol before its caption, so it reads without color.
/// Pass `onSettings` to show a trailing settings gear button in the footer bar.
public struct ShortcutFooter: View {
    private let hints: [ShortcutHint]
    private let palette: PickerPalette
    private let settingsLabel: String
    private let settingsHelp: String
    private let onSettings: (() -> Void)?
    @Environment(\.panelTextScale) private var scale

    public init(_ hints: [ShortcutHint],
                palette: PickerPalette,
                settingsLabel: String? = nil,
                settingsHelp: String? = nil,
                onSettings: (() -> Void)? = nil) {
        self.hints = hints
        self.palette = palette
        self.settingsLabel = settingsLabel ?? L("Settings")
        self.settingsHelp = settingsHelp ?? L("Settings")
        self.onSettings = onSettings
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 8 * scale) {
            HintFlowLayout(scale: scale) {
                ForEach(hints) { hint in
                    if let help = hint.help { group(hint).help(help) } else { group(hint) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)

            if let onSettings {
                GlyphButton(.settings, label: settingsLabel, help: settingsHelp, palette: palette,
                            width: 22, height: 22, glyphSize: 13, action: onSettings)
            }
        }
    }

    private func group(_ hint: ShortcutHint) -> some View {
        let caption = Color(nsColor: palette.riskColor(for: hint.role) ?? palette.secondary)
        return HStack(alignment: .firstTextBaseline, spacing: 4 * scale) {
            Text(hint.keys).fontWeight(.medium).fixedSize()
                .foregroundStyle(Color(nsColor: palette.text))
            if let symbol = hint.role.symbolName {
                Image(systemName: symbol).foregroundStyle(caption)
            }
            Text(hint.action).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(caption)
        }
        .font(.system(size: PickerMetrics.footerFontSize * scale, design: .monospaced))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hint.accessibilityDescription)
    }
}

/// Deterministic geometry, also used by tests without presenting a window.
enum HintPacking {
    static func frames(sizes: [CGSize], width: CGFloat, scale: CGFloat = 1) -> [CGRect] {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        return sizes.map { size in
            if x > 0 && x + size.width > width {
                x = 0
                y += lineHeight + PickerMetrics.footerLineSpacing * scale
                lineHeight = 0
            }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + PickerMetrics.footerSpacing * scale
            lineHeight = max(lineHeight, size.height)
            return frame
        }
    }
}

private struct HintFlowLayout: Layout {
    let scale: CGFloat

    private func frames(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        let sizes = subviews.map { view in
            let ideal = view.sizeThatFits(.unspecified)
            guard let width, width.isFinite else { return ideal }
            return view.sizeThatFits(ProposedViewSize(width: min(ideal.width, max(0, width)), height: nil))
        }
        return HintPacking.frames(sizes: sizes, width: width ?? .infinity, scale: scale)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width, subviews: subviews)
        return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? frames.map(\.maxX).max() ?? 0,
                      height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = frames(width: bounds.width, subviews: subviews)
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }
}

// Rows of whole views that wrap: shortcut hints, footer buttons, app tiles, tags. Ting and Groundwork
// each had this layout, and the kit had a private one for `ShortcutFooter`.
import SwiftUI

/// Puts its views in a row and starts a new row when the next whole view does not fit.
/// A view wider than the whole row is offered the row's width, so a text wraps or is cut there.
public struct FlowLayout: Layout {
    public var spacing: CGFloat
    public var lineSpacing: CGFloat

    /// `lineSpacing` is the distance between rows; `nil` takes `spacing`.
    public init(spacing: CGFloat = 8, lineSpacing: CGFloat? = nil) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing ?? spacing
    }

    /// The frames of views of `sizes` in rows of `width`, from the top leading corner.
    public static func frames(sizes: [CGSize], width: CGFloat, spacing: CGFloat, lineSpacing: CGFloat) -> [CGRect] {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        return sizes.map { size in
            if x > 0 && x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            return frame
        }
    }

    private func frames(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        let sizes = subviews.map { view in
            let ideal = view.sizeThatFits(.unspecified)
            guard let width, width.isFinite else { return ideal }
            return view.sizeThatFits(ProposedViewSize(width: min(ideal.width, max(0, width)), height: nil))
        }
        return Self.frames(sizes: sizes, width: width ?? .infinity, spacing: spacing, lineSpacing: lineSpacing)
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width, subviews: subviews)
        return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? frames.map(\.maxX).max() ?? 0,
                      height: frames.map(\.maxY).max() ?? 0)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = frames(width: bounds.width, subviews: subviews)
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }
}

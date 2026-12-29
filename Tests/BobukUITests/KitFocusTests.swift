import AppKit
import BobukCore
import BobukTestSupport
import SwiftUI
import Testing
@testable import BobukUI
@testable import BobukUIGallery

/// Text scale, keyboard focus, risk colors and command hints of the shared components. Every window
/// stays off the screen, and no test changes a setting of the Mac.
@MainActor @Suite(.serialized) struct KitFocusTests {
    private static let scales: [CGFloat] = [ChatTextScale.range.lowerBound, 1, ChatTextScale.range.upperBound]
    private let palette = ThemeTokens(colors: ThemePreset.amber.colors(dark: false)).pickerPalette()

    @MainActor @Observable final class SearchModel { var scale: CGFloat = 2; var text = "query" }
    @MainActor @Observable final class FocusModel { var focus = false; @ObservationIgnored var reported = false }
    @MainActor @Observable final class MotionModel {
        var focused = 0
        var reduce = false
        @ObservationIgnored var animations: [Animation?] = []
    }

    init() { _ = NSApplication.shared }

    // MARK: Helpers

    private func size(_ view: some View, scale: CGFloat = 1) -> CGSize {
        NSHostingView(rootView: view.environment(\.panelTextScale, scale)).fittingSize
    }

    /// A hosting view rounds its size up to a pixel.
    private func close(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 0.99) -> Bool { abs(a - b) <= tolerance }

    /// A window that says it is key, so SwiftUI moves the focus in it, and that is never shown.
    private final class KeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    private func mount(_ view: some View, in type: NSWindow.Type = NSWindow.self) -> (window: NSWindow, host: NSView) {
        // Without a running assistive program SwiftUI builds its accessibility tree only when asked.
        let host = NSHostingView(rootView: view.environment(\.accessibilityEnabled, true))
        let window = type.init(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.colorSpace = .sRGB
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return (window, host)
    }

    private func settle(_ host: NSView) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
    }

    /// One pixel per point, sRGB, on the panel color.
    private struct Picture: Equatable {
        let width: Int
        let height: Int
        let pixels: [UInt8]
        func color(_ x: Int, _ y: Int) -> RGB {
            let i = (y * width + x) * 4
            return RGB(r: Double(pixels[i]) / 255, g: Double(pixels[i + 1]) / 255, b: Double(pixels[i + 2]) / 255)
        }
        /// The middle of the left edge, inside a 2-point outline.
        var edge: RGB { color(1, height / 2) }
        var colors: Set<String> { Set(stride(from: 0, to: pixels.count, by: 4).map { "\(pixels[$0]) \(pixels[$0 + 1]) \(pixels[$0 + 2])" }) }
    }

    private func picture(_ view: some View, palette: PickerPalette? = nil) throws -> Picture {
        let (window, host) = mount(view.background(Color(nsColor: (palette ?? self.palette).surface)))
        defer { window.close() }
        return try picture(of: host)
    }

    private func picture(of host: NSView) throws -> Picture {
        let width = Int(host.bounds.width), height = Int(host.bounds.height)
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                bytesPerRow: width * 4, bitsPerPixel: 32)?.retagging(with: .sRGB))
        host.cacheDisplay(in: host.bounds, to: rep)
        let data = try #require(rep.bitmapData)
        return Picture(width: width, height: height, pixels: Array(UnsafeBufferPointer(start: data, count: width * height * 4)))
    }

    private func find<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        (view as? V) ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
    }

    /// Every element of the accessibility tree.
    private func elements(_ root: NSObject, _ depth: Int = 0) -> [NSObject] {
        let children = value("accessibilityChildren", of: root) as? [NSObject] ?? []
        return depth > 30 ? [] : [root] + children.flatMap { elements($0, depth + 1) }
    }

    private func value(_ name: String, of object: NSObject) -> Any? {
        let selector = NSSelectorFromString(name)
        return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
    }

    private func spoken(_ root: NSView) -> [(label: String, help: String)] {
        elements(root).map { (value("accessibilityLabel", of: $0) as? String ?? "", value("accessibilityHelp", of: $0) as? String ?? "") }
    }

    private func row(selected: Bool = false, focused: Bool = false, palette: PickerPalette? = nil) -> some View {
        PickerRow(selected: selected, focused: focused, palette: palette ?? self.palette) { Color.clear.frame(height: 10) }.frame(width: 120)
    }

    // MARK: Text scale

    @Test func componentsScaleFromTheirStandardMetrics() {
        let column = PickerMetrics.badgeWidth(for: ["NOTES"])
        for scale in Self.scales {
            let exact: CGFloat = scale == 1 ? 0.01 : 0.99 // the standard sizes to the point
            let badge = size(PickerBadge("NOTES", width: column, palette: palette), scale: scale)
            #expect(close(badge.width, column * scale, exact) && close(badge.height, 22 * scale, exact), "badge \(scale)")
            #expect(close(size(row(), scale: scale).height, 40 * scale, exact), "row \(scale)")
            let search = PickerSearchField(text: .constant("a"), placeholder: "", accessibilityLabel: "", palette: palette).frame(width: 200)
            #expect(close(size(search, scale: scale).height, 30 * scale, exact), "search \(scale)")
            let button = size(Button("Open") {}.buttonStyle(QuietButtonStyle(palette: palette)), scale: scale)
            let label = size(Text("Open").font(.system(size: 12 * scale, weight: .medium)))
            #expect(close(button.height, 30 * scale, exact) && close(button.width, label.width + 26 * scale, 1), "button \(scale)")
            let glyph = size(GlyphButton(.close, label: "Close", palette: palette) {}, scale: scale)
            #expect(close(glyph.width, 22 * scale, exact) && close(glyph.height, 22 * scale, exact), "glyph \(scale)")
            #expect(size(MonoLabel("ting"), scale: scale)
                == size(Text("TING").font(.system(size: 10 * scale, weight: .semibold, design: .monospaced)).tracking(1.5 * scale)))
            // One hint of the footer: the keys, 4 points, the caption.
            let mono = Font.system(size: 10 * scale, design: .monospaced)
            let hint = size(HStack(alignment: .firstTextBaseline, spacing: 4 * scale) { Text("esc").fontWeight(.medium); Text("close") }.font(mono))
            #expect(close(size(ShortcutFooter([.init("esc", "close")], palette: palette).fixedSize(), scale: scale).width, hint.width, 1), "footer \(scale)")
        }
    }

    @Test func aLongButtonLabelGrowsOnlyWhenEnlarged() {
        let button = Button("Delete every saved layout of this profile") {}.buttonStyle(QuietButtonStyle(palette: palette)).frame(width: 160)
        #expect(size(button).height == 30)
        #expect(size(button, scale: 2).height > 60)
        // Room above and below does not stretch a short one.
        var height: CGFloat = 0
        let roomy = NSHostingView(rootView: Button("Open") {}.buttonStyle(QuietButtonStyle(palette: palette))
            .background(GeometryReader { proxy in let _ = height = proxy.size.height; Color.clear })
            .environment(\.panelTextScale, 2).frame(width: 300, height: 200))
        roomy.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
        roomy.layoutSubtreeIfNeeded()
        #expect(height == 60)
    }

    /// The native field scales as a whole; a change of the scale keeps the field, its text and its editor.
    @Test func theSearchFieldScalesItsNativeParts() throws {
        struct Sample: View {
            @Bindable var model: SearchModel
            let palette: PickerPalette
            var body: some View {
                PickerSearchField(text: $model.text, placeholder: "Search", accessibilityLabel: "Search", palette: palette)
                    .frame(width: 240).environment(\.panelTextScale, model.scale)
            }
        }
        let model = SearchModel()
        let (window, host) = mount(Sample(model: model, palette: palette))
        defer { window.close() }
        let field = try #require(find(NSSearchField.self, in: host))
        for scale in [2, 0.8, 1.3, 1, 2] as [CGFloat] {
            model.scale = scale
            settle(host)
            #expect(find(NSSearchField.self, in: host) === field && field.stringValue == "query")
            #expect(close(field.frame.height, 30 * scale, 0.6) && close(field.bounds.height, 30, 0.6) && close(field.bounds.width, 240 / scale, 0.6), "\(scale): \(field.bounds)")
            #expect(field.font?.pointSize == 13)
        }
        #expect(window.makeFirstResponder(field) && field.currentEditor() != nil)
        field.currentEditor()?.string = "typed"
        field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
        #expect(model.text == "typed")
    }

    @Test func aLongAliasIsCutAndItsHelpIsWhole() {
        let alias = "a-very-long-alias-of-a-site", column = PickerMetrics.badgeWidth(for: [alias])
        #expect(column == 96)
        for scale in Self.scales {
            let text = size(Text(alias).font(.system(size: 10 * scale, weight: .semibold, design: .monospaced)))
            #expect(text.width > column * scale)
            #expect(close(size(PickerBadge(alias, width: column, palette: palette), scale: scale).width, column * scale))
            let (window, host) = mount(PickerBadge(alias, width: column, palette: palette).environment(\.panelTextScale, scale))
            defer { window.close() }
            #expect(spoken(host).contains { $0.help == alias }, "\(scale): \(spoken(host))")
        }
    }

    @Test func hintGroupsWrapWholeAtEveryScale() {
        let hints: [ShortcutHint] = [.init("↩", "open"), .init("⌘R", "reset layout", role: .warning), .init("⌘⌫", "delete", role: .destructive), .init("esc", "close")]
        for scale in Self.scales {
            let sizes = hints.map { size(ShortcutFooter([$0], palette: palette).fixedSize(), scale: scale) }
            let width = sizes[0].width + sizes[1].width + PickerMetrics.footerSpacing * scale + 1
            let frames = HintPacking.frames(sizes: sizes, width: width, scale: scale)
            #expect(frames[0].minY == frames[1].minY && frames[2].minY >= frames[1].maxY + 6 * scale - 0.01, "\(scale)")
            #expect(close(frames[1].minX - frames[0].maxX, 12 * scale) && frames.allSatisfy { $0.maxX <= width }, "\(scale)")
            let footer = size(ShortcutFooter(hints, palette: palette).frame(width: width), scale: scale)
            #expect(close(footer.height, frames.map(\.maxY).max() ?? 0, 1.5), "\(scale)")
        }
        #expect(HintPacking.frames(sizes: [CGSize(width: 9, height: 9)], width: 5) == [CGRect(x: 0, y: 0, width: 9, height: 9)])
    }

    // MARK: Focus

    @Test func focusAndSelectionAreIndependentInEveryPreset() throws {
        for preset in ThemePreset.all {
            for dark in [false, true] {
                let tokens = ThemeTokens(colors: preset.colors(dark: dark)), name = "\(preset.id) dark=\(dark)"
                // Luminance only: the outline shows without color, on the panel and on the selection.
                #expect(tokens.ink.contrast(with: tokens.panel) >= 3 && tokens.ink.contrast(with: tokens.selection) >= 3, "\(name)")
            }
        }
        let plain = try picture(row()), selected = try picture(row(selected: true))
        let focused = try picture(row(focused: true)), both = try picture(row(selected: true, focused: true))
        let middle = { (picture: Picture) in picture.color(picture.width / 2, picture.height / 2) }
        #expect(middle(plain) == middle(focused) && middle(selected) == middle(both) && middle(plain) != middle(selected))
        #expect(plain.edge == middle(plain) && selected.edge == middle(selected))
        #expect(focused.edge == both.edge && focused.edge.contrast(with: middle(focused)) >= 3 && both.edge.contrast(with: middle(both)) >= 3)
        // The shape: a closed line of 2 points with the fill inside.
        for image in [focused, both] {
            for (x, y) in [(image.width / 2, 1), (image.width / 2, image.height - 2), (image.width - 2, image.height / 2)] { #expect(image.color(x, y) == image.edge) }
            #expect(image.color(3, image.height / 2) == middle(image))
        }
    }

    @Test func focusKeepsTheLayoutAtEveryScale() {
        for scale in Self.scales {
            let sizes = [(false, false), (true, false), (false, true), (true, true)].map { size(row(selected: $0.0, focused: $0.1), scale: scale) }
            #expect(sizes.allSatisfy { $0 == sizes[0] })
            for focus in [true, false] {
                #expect(size(Button("Open") {}.buttonStyle(QuietButtonStyle(palette: palette)).environment(\.keyboardFocusOverride, focus), scale: scale)
                    == size(Button("Open") {}.buttonStyle(QuietButtonStyle(palette: palette)), scale: scale))
                #expect(size(GlyphButton(.close, label: "Close", palette: palette) {}.environment(\.keyboardFocusOverride, focus), scale: scale)
                    == size(GlyphButton(.close, label: "Close", palette: palette) {}, scale: scale))
            }
        }
    }

    @Test func hoverChangesTheFillAndNeverTheOutline() throws {
        func image(_ selected: Bool, _ hovering: Bool, _ focused: Bool) throws -> Picture {
            try picture(PickerRowFill(selected: selected, hovering: hovering, palette: palette).frame(width: 120, height: 40)
                .keyboardFocusOutline(focused, color: palette.text, cornerRadius: PickerMetrics.rowRadius))
        }
        #expect(try image(false, false, false) != image(false, true, false))
        #expect(try image(true, false, false) == image(true, true, false))
        for selected in [false, true] {
            let still = try image(selected, false, true), hovered = try image(selected, true, true), unfocused = try image(selected, true, false)
            #expect(still.edge == hovered.edge && hovered.edge != unfocused.edge)
            #expect(hovered.color(60, 20) == unfocused.color(60, 20))
        }
    }

    @Test func aFocusedButtonHasAnOutlineOnEveryFill() throws {
        let styles = CommandRole.allCases.flatMap { role in [false, true].map { QuietButtonStyle(palette: palette, prominent: $0, role: role) } }
        for style in styles {
            let button = Button("Open") {}.buttonStyle(style)
            let still = try picture(button.environment(\.keyboardFocusOverride, false)), focused = try picture(button.environment(\.keyboardFocusOverride, true))
            #expect(still != focused)
            // 1 point in for a bordered button, 3 for a filled one.
            let contrasts = [1, 3].map { x in focused.color(x, 15).contrast(with: still.color(x, 15)) }
            #expect(contrasts.max() ?? 0 >= 3, "\(contrasts)")
        }
        let glyph = GlyphButton(.close, label: "Close", palette: palette) {}
        let still = try picture(glyph), focused = try picture(glyph.environment(\.keyboardFocusOverride, true))
        #expect(focused.edge.contrast(with: still.edge) >= 3)
    }

    /// Real focus: SwiftUI's `isFocused` is true in a button of a focused container, which is no focus of the button.
    @Test func aButtonInAFocusedContainerShowsNoOutline() throws {
        struct Reader: View {
            @Environment(\.isFocused) private var focused
            let model: FocusModel
            var body: some View { let _ = model.reported = model.reported || focused; Color.clear.frame(width: 1, height: 1) }
        }
        struct Sample: View {
            let model: FocusModel
            let palette: PickerPalette
            @FocusState private var focused: Bool
            var body: some View {
                HStack {
                    Button("Open") {}.buttonStyle(QuietButtonStyle(palette: palette))
                    GlyphButton(.close, label: "Close", palette: palette) {}
                    Reader(model: model)
                }
                .padding(8).focusable().focusEffectDisabled().focused($focused)
                .background(Color(nsColor: palette.surface))
                .onChange(of: model.focus) { _, focus in focused = focus }
            }
        }
        // With Keyboard navigation on, the buttons are focusable themselves and the container case is another one.
        guard !NSApplication.shared.isFullKeyboardAccessEnabled else { return }
        let model = FocusModel()
        let (window, host) = mount(Sample(model: model, palette: palette), in: KeyWindow.self)
        defer { window.close() }
        let before = try picture(of: host)
        model.focus = true
        settle(host)
        #expect(model.reported, "the container took no focus")
        #expect(try picture(of: host) == before)
        #expect(!window.isVisible)
    }

    @Test func buttonsKeepTheirActionAndTheKeysPassThrough() throws {
        var pressed: [String] = []
        let hint = ShortcutHint("⌘⌫", "delete", role: .destructive, help: "Delete it")
        let (window, host) = mount(VStack(spacing: 0) {
            Button("Delete") { pressed.append("quiet") }.buttonStyle(QuietButtonStyle(palette: palette, role: hint.role)).frame(width: 100, height: 40)
            GlyphButton(.close, label: "Close", palette: palette, role: .warning) { pressed.append("glyph") }.frame(width: 100, height: 40)
            Button { pressed.append("row") } label: { row(selected: true, focused: true).frame(width: 100) }.buttonStyle(.plain).accessibilityLabel("Project")
            ShortcutFooter([hint], palette: palette).frame(width: 100, height: 40)
        })
        defer { window.close() }
        for (label, name) in [("Delete", "quiet"), ("Close", "glyph"), ("Project", "row")] {
            let button = try #require(elements(host).first { value("accessibilityLabel", of: $0) as? String == label })
            #expect(value("accessibilityRole", of: button) as? String == NSAccessibility.Role.button.rawValue)
            button.perform(NSSelectorFromString("accessibilityPerformPress"))
            #expect(pressed.last == name, "\(pressed)")
        }
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                                context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51))
        #expect(!host.performKeyEquivalent(with: key) && pressed.count == 3)
    }

    // MARK: Risk

    @Test func thePaletteCarriesTheRiskColorsOfTheTheme() {
        var colors = ThemePreset.amber.colors(dark: true)
        colors.set("#ff4466", for: .danger)
        let tokens = ThemeTokens(colors: colors), palette = tokens.pickerPalette()
        #expect(palette.danger.rgb == RGB(hex: 0xFF4466) && palette.warning.rgb == tokens.warning)
        #expect(tokens.warningNSColor.rgb == tokens.warning && palette == tokens.pickerPalette())
        #expect(palette.riskColor(for: .normal) == nil && palette.riskColor(for: .destructive) == palette.danger)
        #expect(palette.filledInk(for: .normal) == palette.badgeInk)
        #expect(CommandRole.allCases.map(\.symbolName) == [nil, "exclamationmark.triangle", "exclamationmark.octagon"])
    }

    /// A palette from the old initializer derives both colors from its surface, in either appearance.
    @Test func anOldPaletteGetsReadableRiskColors() throws {
        func old() -> PickerPalette {
            PickerPalette(surface: BobukColors.panel, text: BobukColors.ink, secondary: BobukColors.muted, accent: BobukColors.amber,
                          border: BobukColors.stroke, badgeInk: BobukColors.onAmber)
        }
        var palette = old()
        #expect(palette == old())
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
                let surface = palette.surface.rgb, warning = palette.warning.rgb, danger = palette.danger.rgb
                #expect(surface.map { ThemeTokens.warning(on: $0) } == warning && surface.map { ThemeTokens.danger(on: $0) } == danger)
                #expect((surface?.contrast(with: warning ?? BobukColorsProbe.black) ?? 0) >= 4.5)
                #expect((danger?.contrast(with: palette.filledInk(for: .destructive).rgb ?? danger!) ?? 0) >= 3)
            }
        }
        palette.danger = .purple
        #expect(palette.danger == .purple && palette != old())
    }

    private enum BobukColorsProbe { static let black = RGB(r: 0, g: 0, b: 0) }

    @Test func buttonsAndHintsShowTheirRisk() throws {
        for (role, color) in [(CommandRole.warning, palette.warning), (.destructive, palette.danger)] {
            let ink = try #require(color.rgb), key = [ink.r, ink.g, ink.b].map { "\(Int(($0 * 255).rounded()))" }.joined(separator: " ")
            #expect(try picture(Button("Go") {}.buttonStyle(QuietButtonStyle(palette: palette, role: role))).colors.contains(key))
            #expect(try picture(Button("Go") {}.buttonStyle(QuietButtonStyle(palette: palette, prominent: true, role: role))).colors.contains(key))
            #expect(try !picture(Button("Go") {}.buttonStyle(QuietButtonStyle(palette: palette))).colors.contains(key))
            // The symbol takes its own room, so the hint differs without color too.
            #expect(size(ShortcutFooter([.init("⌘⌫", "delete", role: role)], palette: palette).fixedSize()).width
                > size(ShortcutFooter([.init("⌘⌫", "delete")], palette: palette).fixedSize()).width + 8)
        }
        let own = QuietButtonStyle(palette: palette, prominent: true, prominentFill: NSColor(hex: 0x123456), role: .destructive)
        #expect(try picture(Button("Go") {}.buttonStyle(own)).colors.contains("18 52 86"))
    }

    // MARK: Hints

    @Test func oneDescriptionSuppliesTheWholeHint() {
        let plain = ShortcutHint("↩", "open")
        #expect(plain.role == .normal && plain.help == nil && plain.accessibilityDescription == "↩: open")
        let risk = ShortcutHint("⌘⌫", "delete", role: .destructive, help: "Delete it for good")
        #expect(risk.accessibilityDescription == "⌘⌫: delete. Destructive" && ShortcutHint("⌘R", "reset", role: .warning).accessibilityDescription == "⌘R: reset. Warning")
        let own = ShortcutHint("⌘D", "copy", help: "Copy it", accessibilityDescription: "Command D copies")
        #expect(own.accessibilityDescription == "Command D copies" && own != ShortcutHint("⌘D", "copy") && own.id == own)

        let (window, host) = mount(ShortcutFooter([plain, risk, own], palette: palette, onSettings: {}).frame(width: 500))
        defer { window.close() }
        let tree = spoken(host)
        #expect(tree.contains { $0.label == "↩: open" && $0.help.isEmpty })
        #expect(tree.contains { $0.label == risk.accessibilityDescription && $0.help == "Delete it for good" })
        #expect(tree.contains { $0.label == "Command D copies" && $0.help == "Copy it" })
        #expect(tree.contains { $0.label == "Settings" })
    }

    /// The calls of the apps before 0.28, as they are written there. Their look stays the same.
    @Test func olderCallsCompileAndLookTheSame() throws {
        let hints: [ShortcutHint] = [.init("↩", "open"), ShortcutHint("esc", "close")]
        let mapped = [("↩", "open"), ("esc", "close")].map(ShortcutHint.init)
        #expect(mapped == hints && Set(hints + mapped).count == 2)
        let old = PickerPalette(surface: .white, text: .black, secondary: .gray, accent: .blue, border: .gray, badgeInk: .white)
        _ = PickerPalette(surface: .white, text: .black, secondary: .gray, accent: .blue, border: .gray, badgeInk: .white, selection: .red, link: .blue)
        _ = ThemeTokens(panel: RGB(hex: 0xFFFFFF), accent: RGB(hex: 0), danger: RGB(hex: 0xFF0000), isTinted: true)
        let views: [AnyView] = [
            AnyView(PickerRow(selected: true, palette: old) { Text("Row") }),
            AnyView(ShortcutFooter(hints, palette: old)),
            AnyView(ShortcutFooter(hints, palette: old, settingsLabel: "Settings", settingsHelp: "Settings · ⌘,", onSettings: {})),
            AnyView(ShortcutFooter(hints, palette: old, settingsHelp: "Settings · ⌘,") {}),
            AnyView(Button("Open") {}.buttonStyle(QuietButtonStyle(palette: old))),
            AnyView(Button("Open") {}.buttonStyle(QuietButtonStyle(palette: old, prominent: true, height: 28, prominentFill: .red))),
            AnyView(GlyphButton(.close, label: "Close", help: "Close it", palette: old, size: 22) {}),
            AnyView(GlyphButton(.close, label: "Close", palette: old, width: 18, height: 40, glyphSize: 9, hoverFill: false, action: {})),
        ]
        for view in views { #expect(size(view).height > 0) }
        #expect(try picture(PickerRow(selected: true, palette: old) { Text("Row") }.frame(width: 90), palette: old)
            == picture(PickerRow(selected: true, focused: false, palette: old) { Text("Row") }.frame(width: 90), palette: old))
    }

    // MARK: The gallery's own rules

    @Test func theMaterialFallsBackToTheOpaqueSurface() {
        for reduce in [false, true] {
            for has in [false, true] {
                #expect(PanelSurface.standard.fill(reduceTransparency: reduce, hasMaterial: has) == .opaque)
                #expect(PanelSurface.material.fill(reduceTransparency: reduce, hasMaterial: has) == (has && !reduce ? .material : .opaque))
            }
        }
    }

    /// The animation that really reaches the panel when the focus moves.
    @Test func reduceMotionTurnsTheOptionalAnimationOff() {
        struct Probe: NSViewRepresentable {
            final class Coordinator { var value = 0 }
            let value: Int
            let model: MotionModel
            func makeCoordinator() -> Coordinator { Coordinator() }
            func makeNSView(context: Context) -> NSView { NSView() }
            func updateNSView(_ view: NSView, context: Context) {
                guard context.coordinator.value != value else { return }
                context.coordinator.value = value
                model.animations.append(context.transaction.animation)
            }
        }
        struct Sample: View {
            let model: MotionModel
            var body: some View {
                Probe(value: model.focused, model: model).frame(width: 10, height: 10).modifier(FocusMotion(value: model.focused))
                    .environment(\._accessibilityReduceMotion, model.reduce)
            }
        }
        let model = MotionModel()
        let (window, host) = mount(Sample(model: model))
        defer { window.close() }
        settle(host)
        model.focused = 1
        settle(host)
        model.reduce = true
        settle(host)
        model.focused = 2
        settle(host)
        #expect(model.animations == [.easeOut(duration: 0.15), nil])
        #expect(FocusMotion<Int>.animation(reduceMotion: true) == nil)
    }

    @Test func theGalleryKnowsItsMissingFiles() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let old = GalleryOutput.required(hasMaterial: false), new = GalleryOutput.required(hasMaterial: true)
        #expect(Set(new).count == new.count && Set(old).isSubset(of: new) && !old.contains { $0.contains("material") })
        #expect(new.count - old.count == PanelShot.all(.material).count)
        #expect(["control-panel-standard-light.png", "control-panel-standard-dark-200.png", "control-panel-standard-light-reduced-transparency.png",
                 "control-panel-standard-dark-reduced-motion.png", "control-panel-standard-light-gray.png"].allSatisfy(old.contains))
        #expect(GalleryOutput.missing(in: folder.url, hasMaterial: true) == new)
        let png = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:]))
        for name in new { try png.write(to: folder.url.appendingPathComponent(name)) }
        #expect(GalleryOutput.missing(in: folder.url, hasMaterial: true).isEmpty)
        try Data("no picture".utf8).write(to: folder.url.appendingPathComponent(old[0]))
        try Data().write(to: folder.url.appendingPathComponent(old[1]))
        #expect(GalleryOutput.missing(in: folder.url, hasMaterial: false) == Array(old[0...1]))
        let own = folder.url.appendingPathComponent("mine.png")
        try png.write(to: own)
        try GalleryOutput.clear(folder.url)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path) == ["mine.png"])
    }

    /// The measurements of the gallery on every surface of this runtime: gray, and enlarged.
    @Test func bothPanelsKeepTheirPromises() throws {
        for shot in [PanelShot(surface: .standard, gray: true), PanelShot(surface: .standard, dark: true, scale: 2)] {
            let standard = try renderPanel(shot)
            #expect(inspect(standard).faults == [])
            guard PanelSurface.hasMaterial else { continue }
            var twin = shot
            twin.surface = .material
            let material = try renderPanel(twin)
            #expect(inspect(material).faults == [] && layoutDifferences(standard, material) == [])
            // One veil, not two: the material below stays visible in the picture.
            if !shot.gray { #expect(PanelRender.materialCover.contains(try #require(material.backdropCover()))) }
        }
    }
}

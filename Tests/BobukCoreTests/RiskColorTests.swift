import Foundation
import Testing
@testable import BobukCore

/// The warning and danger inks of `ThemeTokens`, by the contrast rules of the other status colors.
struct RiskColorTests {
    @Test func derivedRiskColorsAreReadableOnEveryPreset() {
        for preset in ThemePreset.all {
            for isDark in [false, true] {
                var colors = preset.colors(dark: isDark)
                colors.danger = nil
                let tokens = ThemeTokens(colors: colors), name = "\(preset.id) dark=\(isDark)"
                #expect(tokens.panel.contrast(with: tokens.warning) >= 4.5, "\(name)")
                #expect(tokens.panel.contrast(with: tokens.danger) >= 4.5, "\(name)")
                #expect(tokens.warning != tokens.danger && tokens.warning != tokens.ink, "\(name)")
                // Text on a button filled with a risk, by the rule of `keyInk` on the accent.
                for fill in [tokens.warning, tokens.danger, ThemeTokens(colors: preset.colors(dark: isDark)).danger] {
                    #expect(fill.contrast(with: ThemeTokens.ink(on: fill)) >= 3, "\(name)")
                }
            }
        }
    }

    @Test func lightAndDarkPanelsTakeTheirOwnColors() {
        let light = ThemeTokens(colors: ThemePreset.amber.colors(dark: false))
        let dark = ThemeTokens(colors: ThemePreset.amber.colors(dark: true))
        #expect(light.warning == RGB(hex: 0x855600) && dark.warning == RGB(hex: 0xEDB84C))
        #expect(ThemeTokens.danger(on: light.panel) == RGB(hex: 0xB53D32) && ThemeTokens.danger(on: dark.panel) == RGB(hex: 0xE57A6D))
    }

    /// On a middle gray no ink reaches 4.5:1: the risk is then as readable as the text.
    @Test func aDifficultPanelStillGetsTheBestInk() {
        for value in stride(from: 0.0, through: 1.0, by: 0.05) {
            let panel = RGB(r: value, g: value, b: value)
            let best = min(4.5, panel.contrast(with: ThemeTokens.ink(on: panel)))
            #expect(panel.contrast(with: ThemeTokens.warning(on: panel)) >= best && panel.contrast(with: ThemeTokens.danger(on: panel)) >= best, "\(value)")
        }
    }

    @Test func customDangerStaysAsItIs() throws {
        // Even one with little contrast: it is the person's choice.
        let panel = RGB(hex: 0x222A2E), low = RGB(hex: 0x552222)
        #expect(ThemeTokens(panel: panel, accent: RGB(hex: 0xE7BB74), danger: low).danger == low)
        #expect(ThemeTokens(panel: panel, accent: RGB(hex: 0xE7BB74), warning: low).warning == low)
        var config = ThemePaletteConfig()
        config.set("#ff4466", for: .danger, dark: true)
        let read = try JSONDecoder().decode(ThemePaletteConfig.self, from: JSONEncoder().encode(config))
        #expect(read == config && read.tokens(dark: true).danger == RGB(hex: 0xFF4466))
        #expect(read.tokens(dark: true).warning == ThemeTokens(colors: ThemePreset.amber.colors(dark: true)).warning)
    }

    @Test func oldThemeJSONReadsAndWritesTheSame() throws {
        let old = ##"{"dark":{"accent":"#88c0d0","danger":"#bf616a","panel":"#2e3440","preset":"custom"},"light":{"accent":"#885500","panel":"#f7f8f5","preset":"custom"}}"##
        let config = try JSONDecoder().decode(ThemePaletteConfig.self, from: Data(old.utf8))
        let tokens = config.tokens(dark: true)
        #expect(tokens.danger == RGB(hex: 0xBF616A) && tokens.panel.contrast(with: tokens.warning) >= 4.5)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(config), as: UTF8.self) == old)
        #expect(!ThemeColorRole.allCases.map(\.rawValue).contains("warning"))
    }
}

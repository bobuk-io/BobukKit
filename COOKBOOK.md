# BobukKit Cookbook & API Reference for Agents

Self-contained recipes, verified API signatures, and gotchas for building native macOS apps with **BobukKit** (macOS 14+, Swift 6.2). In an app, read it in the pinned package at `.build/checkouts/BobukKit/COOKBOOK.md` (`Vendor/BobukKit/COOKBOOK.md` before the app's migration to SwiftPM). Read this instead of hunting across `Sources/`.

> Rule reminder: never edit `.build/checkouts/BobukKit`, `Vendor/BobukKit` or `Scripts/release` inside an app. Change the kit in the BobukKit repository (https://github.com/bobuk-io/BobukKit) with its tests and a raised `VERSION`; that is one Ticket. Once it has landed, each app takes it in a Ticket of its own: `Scripts/check.sh` pins public `main` in `Package.resolved`, copies the release kit of the same revision and runs the app's build and tests; commit both together. `Scripts/check.sh --locked` repeats the checks without looking at `main`.

---

## 1. Wiring an App (`Package.swift`)

Keep pure logic in `*Core` (Foundation only — no AppKit) so unit tests and CLI companions stay fast and headless.

```swift
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MyApp",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/bobuk-io/BobukKit.git", branch: "main")],
    targets: [
        .target(
            name: "MyAppCore",
            dependencies: [.product(name: "BobukCore", package: "BobukKit")]
        ),
        .executableTarget(
            name: "MyApp",
            dependencies: [
                "MyAppCore",
                .product(name: "BobukCore", package: "BobukKit"),
                .product(name: "BobukSystem", package: "BobukKit"),
                .product(name: "BobukUI", package: "BobukKit"),
                .product(name: "BobukUpdates", package: "BobukKit"), // optional
            ]
        ),
        .testTarget(
            name: "MyAppTests",
            dependencies: [
                "MyAppCore", "MyApp",
                .product(name: "BobukTestSupport", package: "BobukKit"),
            ]
        ),
    ]
)
```

Write the URL and the branch exactly so: the checks refuse another source, a local path, `swift package edit` and mirrors. `Package.resolved` is tracked and holds the revision; `Package.swift` never does.

A fresh app gets the release kit once: add `release.env` and `version.env` in the app root, then run `Scripts/sync.sh /path/to/app` from an unchanged BobukKit checkout at public `main`. That pins the revision and copies `Scripts/release` and the entry points; from then on the app uses its own `Scripts/check.sh`. Also list the app in BobukKit's `consumers.txt` (paths relative to the kit checkout) so `Scripts/sync.sh --check` without arguments covers it. An app that still has `Vendor/BobukKit`: see "Migrating an app" in the kit's `README.md`.

| Command in the app | Use |
| --- | --- |
| `Scripts/check.sh` | A new cycle: newest public kit, then build and tests. Commit `Package.resolved` and `Scripts/` when it passes. |
| `Scripts/check.sh --locked` | The same checks with the committed revision: review, Merge train, before a Deploy. |
| `Scripts/update_bobukkit.sh --check` | Read-only comparison with the locked revision; needs a resolved checkout. |
| `Scripts/release/test_spm_consumer.sh` | The short offline contract test for a Ticket's check lines. |

---

## 2. Color Themes (18 Presets, 10 Roles, Live Sync & Settings UI)

BobukKit ships 18 curated light + dark themes (`ThemePreset.all`: `amber`, `sage`, `ocean`, `clay`, `catppuccin`, `tokyo-night`, `kanagawa`, `everforest`, `rose-pine`, `flexoki`, `nord`, `dracula`, `gruvbox`, `solarized`, `one`, `ayu`, `monokai`, `github`) with 10 semantic color roles (`ThemeColorRole`: `panel`, `accent`, `ink`, `surface`, `muted`, `border`, `selection`, `link`, `success`, `danger`). Optional roles default to `nil` (WCAG auto-derived), so older 2-color JSON (`preset`, `panel`, `accent`) decodes cleanly.

### Option A: Per-app `UserDefaults`-backed `ThemeStore` (Splash Finish style)

```swift
import BobukCore
import BobukUI

@MainActor extension ThemeStore {
    static let appKeys = StorageKeys(appearance: "appTheme", palette: "appThemePalette")
    static let shared = ThemeStore(
        keys: appKeys,
        defaultAppearance: .dark,
        defaultPreset: .amber
    )
}
```

### Option B: Syncing `ThemeStore` with a JSON `Config` file (Ting style)

Set `appliesToApplication: false` if the app manages appearance per window, or `true` (default) for app-wide `NSApp.appearance`. Guard two-way sync with a re-entrancy flag:

```swift
let theme = ThemeStore(
    defaults: IsolatedDefaults.make().0, // or dedicated suite
    defaultAppearance: .dark,
    defaultPreset: .amber,
    appliesToApplication: false
)
// On config load:
theme.appearance = config.appearance
theme.palette = config.theme
// On NotificationCenter observer for ThemeStore.didChangeNotification:
config.appearance = theme.appearance
config.theme = theme.palette
```

### Option C: Page-tinted chrome without `ThemeStore` (lowkey style)

Re-export `BobukCore` from `*Core` (`@_exported import BobukCore`) and build tokens directly:

```swift
let normal = ThemeTokens(colors: colors)
let tinted = ThemeTokens(tint: pageRGB, colors: colors) // panel = tint, accent from palette, isTinted = true
```

### Reading colors from `ThemeTokens` & `ThemeStore`

| Role | `BobukCore` (`RGB`) | `BobukUI` (`Color`) | `BobukUI` (`NSColor`) |
| --- | --- | --- | --- |
| Panel background | `tokens.panel` | `tokens.panelColor` | `tokens.panelNSColor` |
| Elevated card / field | `tokens.elevated`, `tokens.field` | `tokens.elevatedColor`, `tokens.fieldColor` | `tokens.elevatedNSColor`, `tokens.fieldNSColor` |
| Primary text | `tokens.ink` | `tokens.inkColor` | `tokens.inkNSColor` |
| Secondary text | `tokens.muted` | `tokens.mutedColor` | `tokens.mutedNSColor` |
| Accent | `tokens.accent` | `tokens.accentColor` | `tokens.accentNSColor` |
| Text on accent (keycaps/badges) | `tokens.keyInk` | `tokens.keyInkColor` | `tokens.keyInkNSColor` |
| Borders & hairlines | `tokens.line`, `tokens.stroke` | `tokens.lineColor`, `tokens.strokeColor` | `tokens.lineNSColor`, `tokens.strokeNSColor` |
| Selected row fill | `tokens.selection` | `tokens.selectionColor` | `tokens.selectionNSColor` |
| Hover fill | `tokens.hover` | `tokens.hoverColor` | `tokens.hoverNSColor` |
| Link text | `tokens.link` | `tokens.linkColor` | `tokens.linkNSColor` |
| Success / Danger | `tokens.success`, `tokens.danger` | `tokens.successColor`, `tokens.dangerColor` | `tokens.successNSColor`, `tokens.dangerNSColor` |
| Warning (always derived, no saved role) | `tokens.warning` | `tokens.warningColor` | `tokens.warningNSColor` |
| Soft status badges | `tokens.successSurface`, `tokens.accentSurface` | `tokens.successSurfaceColor`, `tokens.accentSurfaceColor` | — |
| Contrast checks | `tokens.lowAccentContrast`, `tokens.lowInkContrast` | — | — |
| Picker palette | — | — | `tokens.pickerPalette(increasedContrast: false)` (**method**) or `theme.pickerPalette` (**property**) |

### Settings UI: choose the right component!

- **Card-style Settings window (no `Form`):** use `ThemeSettingsSection(theme:)` + `ThemedSection("General", tokens:)` + `.themedSurface(theme)`.
- **Grouped macOS `Form` Settings window (like Ting):** use `ThemeSettingsFormRows(theme:)` inside `Form { Section("Appearance") { ThemeSettingsFormRows(theme: theme) } }.formStyle(.grouped)`.
- **Custom Settings pane (like lowkey's 5-mode Tint/Page/System/Light/Dark):** compose `ThemeSwatchStrip(tokens:)` and `ThemePreview(tokens:)` directly.

> **Never put `ThemeSettingsSection` inside a SwiftUI `Form`**, and **never wrap a fixed-size `ChromeWindow` root view in a bare `ScrollView`** (macOS offscreen `cacheDisplay` renders a root `ScrollView` blank). Instead, resize the `ChromeWindow` height dynamically via `GeometryReader` when `More colors` expands (see Recipe 3).

---

## 3. Windows (`ChromeWindow` + `HostedWindowController`)

Every standard window (Settings, Welcome, Integrations, Permissions, Browser) is a `ChromeWindow`. Controls live in the top `strip`; **never** draw an `xmark` close button inside content.

```swift
import AppKit
import BobukUI
import SwiftUI

let settingsController = HostedWindowController(
    frameName: "Settings",
    window: { [unowned self] in
        let size = ChromeMetrics.windowSize(forBody: NSSize(width: 480, height: 590))
        let win = ChromeWindow(
            contentRect: NSRect(origin: .zero, size: size),
            theme: .shared,
            resizable: false,
            showsTitle: true
        )
        win.title = "Settings"
        return win
    },
    rootView: { [unowned self] in
        SettingsView(theme: .shared, onBodyHeight: { [weak self] h in
            self?.resizeSettings(bodyHeight: h)
        })
    }
)
```

Dynamic height resize (keeps the window's top edge pinned when `More colors` opens/closes):

```swift
private func resizeSettings(bodyHeight: CGFloat) {
    guard bodyHeight > 100, let win = settingsController.window as? ChromeWindow else { return }
    let target = win.contentSize(forBody: NSSize(width: 480, height: ceil(bodyHeight)))
    let current = win.frame
    let delta = target.height - win.contentRect(forFrameRect: current).height
    guard abs(delta) > 1 else { return }
    let next = NSRect(x: current.origin.x, y: current.origin.y - delta,
                      width: current.width, height: current.height + delta)
    win.setFrame(next, display: true, animate: win.isVisible)
}
```

Key `ChromeWindow` rules:
- Always host SwiftUI via `window.setContent(view)` or `ChromeWindow.hosting(view)` (`safeAreaRegions = []` removes the 9pt hidden-titlebar inset).
- Add window controls with `StripButton(glyph: .reload, label: "Reload · ⌘R") { _ in ... }` passed to `leading:`/`trailing:` or `strip.addTrailing(_:)`.
- Changing `glyph` on a visible window turns the old glyph out and the new one in (0.2 s; instant off screen and with Reduce Motion), so a ⌘-held X → Q swap is seen. Hide a button with `isHidden`: the strip's stack closes the gap.
- `ChromeWindow(theme:)` automatically calls `bindTheme(theme)`, keeping `chromeStyle`, `accentBar`, `strip`, `separator`, and `appearance` live-synced.
- If the app's File menu handles ⌘W (e.g., hiding vs closing), set `closesOnCommandW = false`. If hosting a `WKWebView` with a live Edit menu, set `routesEditCommands = false`.
- Inside SwiftUI content that needs to close its own window, attach `.windowReference(ref)` and call `ref.close()`.
- `HostedWindowController` is the window's delegate and its content is new after each close. Pass `releasesContentOnClose: false` to keep the state of the content; subclass it when menu actions must reach the controller through the responder chain.

### The menu bar (`MainMenu`)

```swift
let menu = MainMenu(app: "MyApp", target: self, settings: #selector(showSettings)) // About, Settings, Services, Hide, Quit
menu.file { $0.item(L("Open…"), #selector(openFile), "o") }      // `item`: the app's target
menu.edit()                                                      // or edit(undo: { $0.item(L("Put Back"), #selector(putBack), "z") })
menu.view { $0.pass(L("Reload"), #selector(Actions.reload(_:)), "r") } // `pass`: the responder chain
menu.menu(L("Go")) { $0.item(L("Up"), #selector(goUp), "\u{F700}") }
menu.window { $0.item(L("Main Window"), #selector(showMain), "1") }  // Minimize follows
menu.install()
```

Menus stand in the order of the calls. The standard titles come translated; `line()` never doubles a separator.
Titles that change and enabled items stay in the app's `validateMenuItem`.

---

## 4. Floating Panels, Pickers & Fuzzy Search (`BobukPanel` + `Picker*`)

Use `BobukPanel(kind:)` instead of subclassing `NSPanel`:
- `.floating` — non-activating panel (inbox, launcher): never steals focus from the previous app.
- `.prompt` — activating input prompt (address bar, quick input): dismisses on resign-key, deactivation, Esc, ⌘W.
- `.hud` — non-key HUD/toast overlay (`canBecomeKey == false`).

```swift
let panel = BobukPanel(kind: .floating)
panel.bindTheme(.shared)
panel.swallowsOtherCommandKeys = false // allow SwiftUI ⌘ shortcuts if needed
panel.onDismiss = { reason in /* .escape, .commandW, .resignKey, .appDeactivated, .programmatic */ }
panel.onCommandKey = { event, command in
    if KeyEquivalent.isCommand(event, latin: ",") {
        openSettings()
        return true
    }
    return false
}
```

Placement & growing top-anchored:

```swift
panel.place(size: NSSize(width: 460, height: 320), anchor: .upper(fraction: 0.22, minimum: 48))
panel.fitHeight(to: contentView, width: 460)
// Or pure math in *Core:
// PanelPlacement.place(size:remembered:screens:active:anchor:)
// PanelPlacement.resize(frame, toHeight:keepingTopIn:)
```

Standard picker SwiftUI body (matches Ting, lowkey, Splash Finish):

```swift
let palette = theme.pickerPalette
let query = FuzzyQuery(searchText) // supports Cyrillic↔Latin swap & typos
let badgeWidth = PickerMetrics.badgeWidth(for: items.map(\.badge))

VStack(alignment: .leading, spacing: 0) {
    PickerSearchField(text: $searchText, placeholder: "Search…",
                      accessibilityLabel: "Search items", palette: palette)
        .padding(16)
    Divider()
    VStack(spacing: 0) {
        ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
            PickerRow(selected: index == selectedIndex, palette: palette) {
                HStack(spacing: PickerMetrics.columnSpacing) {
                    PickerBadge(item.badge, width: badgeWidth, palette: palette)
                    Text(AttributedString.highlighting(item.title, query: searchText,
                                                       color: Color(nsColor: palette.accent)))
                        .scaledFont(size: 13).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        }
    }
    .padding(.horizontal, 6).padding(.vertical, 4)
    Divider()
    ShortcutFooter(
        [.init("↑↓", "select"), .init("↩", "open"), .init("esc", "close")],
        palette: palette,
        onSettings: openSettings // built-in bottom-right gear button!
    )
    .padding(.horizontal, 16).padding(.vertical, 10)
}
.foregroundStyle(Color(nsColor: palette.text))
.padding(.top, PickerMetrics.accentHeight)
.pickerPanel(palette: palette)
```

`.pickerPanel` draws the surface with SwiftUI shapes (`PickerSurfaceShape`). Use `PickerSurfaceView`
only in AppKit panels: an NSView under SwiftUI content makes macOS map its GPU renderer, about
100 MB per app. A test that checks a picker has its surface renders it (`cacheDisplay`) and looks
for the accent rule in the top rows.

**Text size of a picker panel.** Set `.environment(\.panelTextScale, scale)` once on the panel's
root view (clamp the stored value with `ChatTextScale`, 0.8–2.0). `PickerRow`, `PickerBadge` (pass
its standard width), `ShortcutFooter`, `MonoLabel`, `GlyphButton`, `QuietButtonStyle` and
`PickerSearchField` follow it; write the app's own fonts as `.scaledFont(size:weight:design:)`
instead of `.font(.system(size:…))`, and multiply the panel width and fixed icon frames by the
scale (`@Environment(\.panelTextScale)`). AppKit panels size their window from the same value.
At scale 1 every size is the standard one. A long alias is cut to its column at every scale and its
tooltip has the whole text; an enlarged `QuietButtonStyle` label may take a second line; the hints of a
footer wrap as whole groups. `PickerSearchField` enlarges its native field through its bounds, so
`field.font` stays 13 points.

**Keyboard focus of a row.** `selected` fills the row, `focused` draws a 2-point outline in the text ink.
They are independent, and neither changes the layout. The app says which row has the focus:

```swift
@FocusState private var focusedID: Item.ID?

Button { open(item) } label: {
    PickerRow(selected: item.id == selectedID, focused: item.id == focusedID, palette: palette) { Text(item.title) }
}
.buttonStyle(.plain)
.focused($focusedID, equals: item.id)
.focusEffectDisabled() // the outline replaces the system ring
```

`QuietButtonStyle` and `GlyphButton` outline the focus of their own Button; there is nothing to pass.
macOS gives a Button the focus only with Keyboard navigation on in System Settings. The kit moves no
focus and handles no keys.

**Commands with a risk.** Describe a command once and use it for its hint and its button:

```swift
let reset = ShortcutHint("⌘R", "reset layout", role: .warning, help: "Reset the layout. Undo brings it back.")
let delete = ShortcutHint("⌘⌫", "delete profile", role: .destructive, help: "Delete the profile for good",
                          accessibilityDescription: "Command Delete: delete the profile")

Button { deleteProfile() } label: { Label("Delete profile", systemImage: "trash") }
    .buttonStyle(QuietButtonStyle(palette: palette, role: delete.role))
    .help(delete.help ?? delete.action)
    .accessibilityLabel(delete.accessibilityDescription)

ShortcutFooter([ShortcutHint("↩", "open"), reset, delete], palette: palette, onSettings: openSettings)
```

- `CommandRole` is `.normal`, `.warning` (can be undone) or `.destructive`. The footer puts
  `role.symbolName` before a risky caption. A button needs a label that names the risk; color alone is
  not enough. Without an `accessibilityDescription` VoiceOver reads "keys: caption" and the risk.
- `ShortcutHint("↩", "open")` and all other older calls work and look as before. A hint is only a hint:
  the app still owns the key.
- `palette.warning` and `palette.danger` come from the theme with `tokens.pickerPalette()`. A palette
  made by hand derives them from its `surface` (4.5:1), or takes `PickerPalette(…, warning:, danger:)`.
  A custom `danger` of a saved theme stays as it is. `palette.filledInk(for:)` is the text on a fill.
- SwiftUI's own `Button(role: .destructive)` does not color a `QuietButtonStyle`; pass `role:` to the style.

Useful picker helpers:
- `PickerSelection.move(selected, by: 1, count: results.count, allowsEmpty: false)` for ↑/↓ wrap-safe movement.
- `FuzzyMatcher.filter(items, matching: query, texts: { [$0.title, $0.alias] })` for ranked filtering.
- `QuietButtonStyle(palette: palette, prominent: false, height: 28)` for compact bordered or accent buttons.
- `.disclosureGroupStyle(.fullRow)` on a `DisclosureGroup`: a click anywhere in the header row opens and closes it. The automatic macOS style reacts only to the chevron. The theme settings use it for `More colors`.
- `GlyphButton(.close, label: "Dismiss", help: "Dismiss", palette: palette) { ... }` for inline icon actions.
- `ToastController(theme: .shared)` for transient top-of-screen messages (see below).

### Rows that wrap (`FlowLayout`)

```swift
FlowLayout(spacing: 8, lineSpacing: 6) { ForEach(apps) { AppTile($0) } }   // lineSpacing is `spacing` by default
```

A whole view goes to the next row when it does not fit; `ShortcutFooter` wraps its hints with it. Multiply the spacing by
`panelTextScale` yourself. `FlowLayout.frames(sizes:width:spacing:lineSpacing:)` is the same geometry without a window.

### Icons from data (`IconSource` + `IconView`)

For a row whose icon comes from a script, a config file or JSON. Parsing is pure (BobukCore); the
picture loads off the main thread when the view appears, so use it in a `LazyVStack` or `List`.

```swift
import BobukCore
import BobukUI

// "app:com.apple.mail", "file:/Applications/Mail.app", "base64:iVBORw0…", "🌐" or "globe"
let icon = IconSource(text) ?? .placeholder   // a bad icon must not stop the list
IconView(icon, size: 28)
```

- `file:` shows the Finder icon of the path, never the content of the file. `base64:` takes PNG or
  JPEG, up to 64 KB of text. Web addresses are refused: showing text must not make a request.
- A missing app or file and an unknown SF Symbol show a neutral sign of the same size.

### Markdown (`MarkdownText` + `MarkdownRenderer`)

One parser for output panels and chats. `MarkdownText` is pure (BobukCore); a chat reply is
`ChatAssistantReply`, which reads it with `.chat`. For a text view:

```swift
let renderer = MarkdownRenderer(bodySize: 13, ink: .labelColor, muted: .secondaryLabelColor)
textView.textStorage?.setAttributedString(renderer.render(markdown))
textView.textStorage?.loadIcons()             // icons appear when loaded; the layout stays

// copy(_:) of the text view: an icon is one attachment character
storage.textWithIconNames(in: textView.selectedRange())
// textView(_:clickedOnLink:at:): never opens a file, only shows it in Finder
MarkdownLinkAction.follow(url)
```

- `![Mail](app:com.apple.mail)`, `![](<file:/Applications/Google Chrome.app>)`, `![](base64:…)` and
  `![](globe)` are icons as high as the line (`IconSource`). `![](https://…)` is never loaded.
- `.output` keeps program output literal where it can. `.chat` adds `~~strikethrough~~`, bare
  addresses and entities, shows only the name of a link it refuses, and has no `---` headings, as
  those flicker while a reply streams in.

### Toasts (`ToastController` + `ToastKind`)

Capsules near the top of the screen: the app's mark, an optional status indicator and up to two
lines of text. Up to three stack, newest at the bottom. Each toast is its own `BobukPanel(.hud)`:
it never activates the app and never becomes key or main, and a plain toast ignores the mouse even
when a clickable one stands next to it (the window server gives a click to the topmost window that
takes the mouse, whatever its `hitTest` says).

```swift
let toast = ToastController(theme: theme)  // mark: AnyView(...) puts the app's logo first

// Plain: clicks pass through; hides 3 s after the user's next input (ToastMetrics.defaultDuration).
toast.show("Safari: app not found")
toast.show("Copied, not pasted: \(reason)", kind: .warning)   // 6 s
toast.show("Could not open the event.", kind: .error)        // 6 s
toast.show("Copied", duration: 1.5)                           // explicit duration wins

// Running work: stays until hide() or the next show; the first click hides it and runs the action.
toast.show("Running Backup", indicator: .progress, duration: nil, onClick: { [weak self] in self?.openRun() })
// Done: replaces the running capsule (same size: every indicator takes one 14 pt square).
toast.show("Backup finished", indicator: .success, onClick: { [weak self] in self?.openResult() })

toast.hide()   // clears the whole stack, cancels the timers and drops the click actions
```

- Two overloads: `show(_:kind:indicator:onClick:)` uses the kind's default duration;
  `show(_:kind:indicator:duration:onClick:)` takes seconds, or `nil` to keep the toast until
  `hide()` or the next `show`, which replaces it. Both return `ToastStack.Admission`
  (`@discardableResult`): `.added(entry, removed:)` or `.dropped`.
- **Durations wait for the user.** A timed toast stays until the first new pointer movement, click
  or key press in any app after it appeared; only then its duration starts, once (later input never
  extends it). Input is read by polling `CGEventSource.secondsSinceLastEventType`
  (`.hidSystemState`, `ToastInput.eventTypes`) every 0.2 s while a toast waits: no event tap, no
  Accessibility or Input Monitoring prompt, and the app's own synthetic key presses do not count.
- **Up to three stack**, each with its own deadline. A full stack drops its oldest confirmation;
  when all three are warnings or errors, the incoming toast is dropped. Persistent toasts never
  wait for input and always give way to the next `show`.
- Pick the kind by meaning: `.confirmation` for success, `.warning` for partial success, `.error`
  for failure. Warnings and errors get an accent border and a "Warning:" / "Error:" VoiceOver prefix.
- The stack stands 80 pt below the top of the visible area of the screen under the pointer
  (`ToastController.topInset`), with `ToastMetrics.spacing` between capsules, and shrinks in place
  as toasts expire. `entries` lists what is on screen.
- `onClick` takes the first click even though the app is not active. Clicks on a plain capsule of
  the same stack pass through to the window below. A clickable toast's panel is its capsule plus a
  thin transparent margin (12 pt at the sides, half the spacing above and below, never over another
  capsule): a click there misses the action and does not reach the window below. That toast hides
  before the action runs; the others stay.
- Indicators: `.progress` (spinning accent arc, still with Reduce Motion), `.success` (accent check),
  `.failure` (red cross). `ToastCapsule(message:kind:indicator:palette:mark:)` renders the same
  capsule for previews and gallery PNGs.
- Pure rules (`ToastKind.defaultDuration`, `ToastStack.push/noteInput/expire/nextCheck/remove`)
  live in BobukCore and take times as plain seconds; test an app's own toast logic with them.

---

## 5. Global Hotkeys & Cyrillic-Safe Keys (`BobukSystem` + `BobukCore`)

```swift
import BobukCore
import BobukSystem

let hotkeys = GlobalHotkeyCenter(signature: OSType("MYAP"))
if let hotkey = Hotkey(string: "option+cmd+s") {
    let status = hotkeys.register(hotkey, id: 1, repeats: false) { _ in
        showPanel()
    }
    if case .failed(let reason) = status {
        log.error("Hotkey unavailable: \(reason, privacy: .public)")
    }
}
```

- Use `VirtualKey` constants (`VirtualKey.escape`, `VirtualKey.returnKey`, `VirtualKey.up`, `VirtualKey.down`, `VirtualKey.digit(keyCode)`) — never raw numbers like `53` or `36`.
- Use `KeyEquivalent.latin(of: event)` or `KeyEquivalent.isCommand(event, latin: ",")` so shortcuts work identically on Russian/Ukrainian layouts.
- Use `KeyboardLayoutSwap.variants(of: text)` when matching user queries typed on the wrong layout.
- Use `HotkeyRecordingGate` when Settings has shortcut recorders so global hotkeys pause while recording and only one recorder runs at a time.
- In unit tests, pass a mock `register:` closure to `GlobalHotkeyCenter(signature:register:)` — **never** register real Carbon global hotkeys in tests.

### Extended keys through HID (opt-in)

macOS drops some HID keys before any app sees them: Stop, Again, Undo, Cut, Copy, Paste, Find,
Execute, Menu, Select and F21–F24 (`KeyCodes.extended`). Carbon cannot register them and `NSEvent`
never reports them. `HIDKeyMonitor` reads them straight from the keyboards with `IOHIDManager`
(listen-only, never seized), and the center then registers hotkeys on them like any other key:

```swift
// Only when the person turns the option on: it asks for Input Monitoring once.
let monitor = HIDKeyMonitor()
hotkeys.extendedKeys = monitor           // nil again turns it off
hotkeys.onUnclaimedExtendedKey = { event in
    // A key no active hotkey took: feed an open menu or a recorder (`event.hotkey`, `event.pressed`).
}
hotkeys.register(Hotkey(string: "cmd+stop")!, id: 9) { _ in run() }
// monitor.problem: nil, or why it cannot read keys (Input Monitoring denied); show it in Settings.
// HIDKeyMonitor.access / .settingsURL for a status row and an "Open System Settings" button.
```

- Without a source, or while `problem` is set, extended-key registrations are `.failed`; they turn
  `.active` by themselves once Input Monitoring is allowed (the monitor checks every two seconds).
- Codes are `KeyCodes.extendedBase + HID usage` (Stop is `0x1078`); config strings use the names
  (`"stop"`, `"shift+again"`), and `Hotkey.display` shows `Stop`, `⇧Again`.
- Keys that macOS reads itself never come through the monitor, so nothing fires twice. A key reported
  by two keyboards at once (a device and Karabiner's virtual one) is one press.
- Tests: `HIDKeyMonitor(connect: false)` and its `receive(hidUsage:…)`, or a fake `ExtendedKeySource`;
  `GlobalHotkeyCenter.receiveExtended(_:)` delivers an event without a source.

### Sequence keys (leader menus)

`SequenceKey.name(keyCode:latin:)` names any key except Esc, ⌫, ⌦ and the arrows, which a menu
uses to close, go back and move: `"space"`, `"return"`, `"f1"`…, one printable ASCII character of the
ASCII-capable layout (`"a"`, `"["`, `"/"`), `"tab"`, `"home"`, `"pageup"`…, the extended names and
`"key<N>"` for a physical key with neither (ISO § is `"key10"`). `display` and `spoken` label them.

---

## 6. Paths, Persistence, Secrets, Processes & IPC

### Isolated paths (required for tests & demo runs!)

```swift
let paths = AppPaths(
    supportFolder: "MyApp",             // ~/Library/Application Support/MyApp
    configFolder: "myapp",              // ~/.config/myapp/config.json
    overrideVariable: "MYAPP_CONFIG",   // file override (like TING_CONFIG)
    folderOverrideVariable: "MYAPP_HOME"// or folder override (like SPLASH_FINISH_HOME)
)
let configURL = paths.config
let historyURL = paths.dataFile("history.json")
```

### Safe JSON storage, atomic writes & locks

```swift
let store = JSONFileStore<MyConfig>(url: paths.config, policy: .refuseWrites) { MyConfig() }
switch store.load() {
case .loaded(let config): ...
case .missing(let fallback): ...
case .unreadable(let error): ...          // .refuseWrites: the file stays, `save` throws until the person repairs it
case .recovered(let fallback, let backup): ... // .backUp: the corrupt file was moved to `backup` at load
}
try store.save(config) // atomic, refuses symlinks via SafeFile.write
let lock = try FileLock(url: paths.file("app.lock"), nonblocking: true)
```

### System utilities

- **Keychain:** `let item = KeychainItem(service: "io.bobuk.myapp.v1", account: "token")`; `try item.write(secret)`, `try item.readString()`, `try item.readCodable(Creds.self)`.
- **File watching:** `let watcher = FileWatcher(url: paths.config) { reload() }` (or `FileWatcher(folder:)`). Handles atomic saves; call `watcher.stop()` on teardown. For a folder that appears later see "Does it really fit?".
- **Launch at login:** `LoginItem.isEnabled`, `try LoginItem.set(true)`.
- **Accessibility:** `AccessibilityPermission.isTrusted`, `AccessibilityPermission.openSettings()`.
- **App activation:** `AppActivation.activate()` (never `NSApp.activate(ignoringOtherApps: true)`), `AppActivation.becomeAccessory()`.
- **Bundled resources:** `AppBundle.resourceBundle(named: "MyApp_MyApp")` — **never** use `Bundle.module` (crashes when moved into `Contents/Resources` of a packaged `.app`!).
- **Logging:** `let log = BobukLog.logger("app")`; the subsystem is the bundle identifier. A helper or a command-line tool passes `subsystem:` itself.
- **Subprocess with timeout & output cap:** `let outcome = await ChildProcess.run(ChildProcessRequest(executable: "/usr/bin/env", arguments: ["python3", "..."], timeLimit: 30))`. `environment` is empty by default: pass `ProcessInfo.processInfo.environment` to inherit it.
- **The same in a synchronous callback** (a command-line tool, a handler that must return): `ChildProcess.runBlocking(request, cancel: ChildProcessCancel())`. It blocks its thread, so never on the main thread of an app with windows. `timeLimit: .infinity` waits as `Process.waitUntilExit()` does; `.notStarted` is a program that could not start.
- **A shell command for someone else to run** (a hook, a prompt, a plan to copy): `ShellWord.quoted(path)`. Your own programs need no shell and no quoting: pass `arguments`.
- **A path for people to read:** `AppPaths.abbreviated(path, home: home)` → `~/Library/Logs` with the home folder you pass (a demo, a test, a scan of another home).
- **Supervising child groups:** By default each child starts a new session. A supervisor already in an isolated session without a controlling terminal can set `request.inheritSession = true` before calling `ChildProcess.run`. The child stays in that session and leads a new process group. Cancellation and timeout still stop that group independently. If the supervisor crashes, its surviving parent must clean up the remaining process groups in that session.
- **App ↔ CLI IPC:** `MessagePortServer(name: MessagePortServer.name(prefix: "io.bobuk.myapp")) { id, data in ... }` and `MessagePortClient.send(data, to: name)`.

### Does it really fit?

Compare these before you replace code of an app. Where the behavior differs and matters, keep the app's code.

| Component | What it does | When it does not fit |
| --- | --- | --- |
| `FileWatcher(folder:)` | The folder and the files directly in it; the folder must exist when it starts | Subfolders, and a folder that is created, removed or replaced later: combine watchers, see below |
| `JSONFileStore` | One of two corrupt-file policies, pretty JSON with sorted keys, mode 0600 for a new file, `SafeFile` refuses symbolic links | A file that people keep as a symbolic link; "a corrupt file stays until the next change and is then replaced"; a size limit |
| `Amount.size` | Decimal units: 52 428 800 bytes are 52.4 MB | Memory, where the same number is 50 MB: `ByteCountFormatter` with `.memory` |
| `HostedWindowController` | Creates the window once, remembers the frame, releases the content on close. `releasesContentOnClose: false` keeps its state; `show(activate:)` activates with `AppActivation` | A window that hides instead of closing, returns to the previous app or leaves full screen first |
| `ChildProcess` | Runs to the end, collects the output, then stops everything left in the process group | A helper that must outlive the app, a long-lived two-way process, a program that needs a terminal |
| `KeychainItem` | One item by service **and** account | A lookup by service alone |
| `IconView(.file(path:), size:)` | Loads in the background, shows a neutral sign for a missing file | An icon that must be there in the same frame (a menu, a drag image) |

A folder that may not exist yet, with a subfolder (`libs`), is three watchers. The one of the folder's URL reports
every change of the parent, so look at the folder's identity and replace the inner two only when it changed:

```swift
parentWatcher = FileWatcher(url: folder) { [weak self] in self?.folderMayHaveChanged() }

func folderMayHaveChanged() {
    let now = (try? FileManager.default.attributesOfItem(atPath: folder.path))?[.systemFileNumber] as? Int
    guard now != identity else { return }
    identity = now
    filesWatcher = now == nil ? nil : FileWatcher(folder: folder) { [weak self] in self?.reload() }
    libsWatcher = now == nil ? nil : FileWatcher(url: folder.appendingPathComponent("libs")) { [weak self] in self?.reload() }
    reload()
}
```

Call `folderMayHaveChanged()` once at the start. `FileWatcher(url:)` of `libs` reports that it comes and goes and that
files in it are added or removed; to see edits inside its files, give it a `FileWatcher(folder:)` in the same way.

### Who owns an app and its files (`HomebrewDetection.owner` + `ApplicationOwnership`)

Both only read. Nothing here runs `brew`, moves a file or decides what to remove: that is the app's.
Call them off the main thread; they take tenths of a second for one app.

```swift
let prefixes = HomebrewDetection.prefixes(environment: ProcessInfo.processInfo.environment)
switch HomebrewDetection.owner(of: appURL, prefixes: prefixes) {
case .confirmed(let install): ... // install.brew, install.prefix, install.cask.name, install.cask.tap
case .absent: ...                 // every prefix was read; no cask has or names this app
case .ambiguous(let installs): ...// two casks or two prefixes claim it
case .unavailable(let problems): ... // not known; never treat it as .absent
}
```

- The evidence is a Caskroom record that leads to exactly this app. Another app with the same name is none.
- `install.cask.tap` comes from Homebrew's receipt (`homebrew/cask/iterm2`, `someone/tap/tool`). Without a
  readable receipt it is the bare cask name, never a guessed tap. `install.brew` is the `brew` of the owning prefix.
- `.namedByCask`: the cask ran a `.pkg` installer, so the Caskroom has no link to the app, but its metadata
  names it. A cask of this kind whose metadata does not name the app at all cannot be seen: it gives `.absent`.
- An updater that knows its own cask keeps using `install(of:cask:prefixes:)`; its rules are unchanged.

```swift
let app = InstalledApplication.read(appURL)
let inventory = ApplicationInventory(applications: everyAppURL.map { .read($0) },
                                     isComplete: everyFolderWasReadable) // false: nothing is called owned
let files = ApplicationOwnership.files(of: app, inventory: inventory, home: home)
files.owned     // url, location, identifier, evidence (.name or .containerMetadata)
files.rejected  // .sharedWith, .belongsTo, .sharedContainer, .containerOf, .symbolicLink
files.unknown   // .similarIdentifier, .unreadable, .unverifiedInventory, .noIdentifier, …
```

- It looks only in Application Support, Caches, Logs, Preferences (with `ByHost`), Containers and Saved
  Application State of `home/Library`, only at their direct entries, and follows no link below `home`.
- A file is owned when its name or its container metadata is exactly the identifier (in any letter case) of the app, or of an
  extension or helper inside it that continues that identifier. A folder with the display name is not mentioned.
- Put **every** copy into the inventory, also those in `~/Applications` and on other volumes: a second copy
  with the same identifier moves the files to `rejected`. One app with damaged metadata moves them to `unknown`.
- The list is never complete. Say "found", never "all files" or "no traces left". Check each file again
  right before you change it: the answer is as old as the call.
- macOS may ask the person before an app reads the containers of other apps. A refusal gives `.unreadable`
  or `.unidentifiedContainers`, not an empty answer.
- Tests give a temporary `home`, temporary prefixes and a `FileManager` subclass that refuses some paths.

### Several languages (`Phrase` + `Speech` + `localize.py`)

English is what the code says; it is also the key. The app declares its languages in `Scripts/Info.extra.plist`
(`CFBundleLocalizations`), keeps `Sources/MyAppCore/Resources/{en,ru,uk}.lproj/Localizable.strings`, has
`defaultLocalization: "en"` and `resources: [.process("Resources")]` in `Package.swift`, and two functions:

```swift
public enum L10n { public static let speech = Speech(bundle: "MyApp_MyAppCore.bundle") } // <package>_<target>.bundle
public func L(_ phrase: Phrase) -> String { L10n.speech.say(phrase) }
public func L(_ count: Int, _ phrase: Phrase) -> String { L10n.speech.say(count, phrase) }

Text(L("Close \(name) first."))          // key: Close %@ first.
Text(L(files, "%@ file|%@ files"))        // ru: %@ файл|%@ файла|%@ файлов
```

- The text is one plain literal: write `yes ? L("On") : L("Off")`, never `L(yes ? "On" : "Off")`.
- `Scripts/release/localize.py` (in the app root) writes `en.lproj` and names each missing, left over or wrong
  translation; run it with `--check` from a test.
- `AppLanguage.code` is the first language of the person that the app declares. `swift run` and `swift test` are
  English; `BOBUKKIT_LANGUAGE=ru` draws previews in one language, the kit's texts too.
- An app without `CFBundleLocalizations` is English as a whole; the kit's windows never bring in another language.
- `Amount.size(bytes)` and `Amount.span(days:)` give "64.2 GB" and "7 months" in that language.

---

## 7. Updates: Sparkle + Homebrew (`BobukUpdates`)

Apps never link Sparkle into BobukKit directly; pass a thin `SparkleUpdating` adapter if the app ships Sparkle. Homebrew copies automatically disable Sparkle and run `brew upgrade --cask --greedy` in a themed progress window.

```swift
let identity = AppUpdateIdentity(
    displayName: "MyApp",
    executableName: "MyApp",
    cask: HomebrewCask(name: "myapp", appBundleName: "MyApp.app"),
    bundleIdentifier: "io.bobuk.myapp",
    keptNotice: "Your settings and data are kept."
)

// Early in main() / applicationDidFinishLaunching, before normal UI:
if HomebrewLaunch.runViewerIfRequested(app: identity, theme: .shared) { return }

let updates = UpdateService.detect(app: identity, theme: .shared) {
    MySparkleAdapter() // only invoked for non-Homebrew packaged copies with a feed
}
// After launch:
HomebrewLaunch.showResultIfRequested(app: identity, theme: .shared)
// In menu:
if let title = updates.menuTitle { /* menu item -> updates.checkForUpdates() */ }
```

- The update runs `brew upgrade --cask --greedy <tap>/<cask>` and refreshes the taps first
  (`HOMEBREW_AUTO_UPDATE_SECS=0`), so a release from minutes ago is found.
- **Cancel and a lost helper.** `HomebrewUpdateRunner.cancel()` works at any moment after `start`: brew
  stops with everything it started, and the result is `.cancelled`. When the helper process dies without
  a result, the run ends with `.failed(exitCode: -1, …)` and the reason, and brew is stopped too.
- **Untrusted tap.** Homebrew loads casks of non-official taps only after `brew trust`. When brew
  refuses the app's own cask ("Refusing to load cask … from untrusted tap"), the window says so and
  offers **Trust and Update**: on that click only, it runs `brew trust --cask <tap>/<cask>` (this
  cask, never the whole tap) and the same update again. Nothing to wire in the app. Never set
  `HOMEBREW_NO_REQUIRE_TAP_TRUST`: trust is the person's decision.
- `HomebrewUpdate.refusesUntrusted(_:cask:)`, `HomebrewUpdate.trustArguments(for:)` and
  `HomebrewTrust.run(_:)` are the pieces; tests replace `runTrust` and `restart` on the controller.

---

## 8. Testing & Visual Verification (`BobukTestSupport`)

```swift
import BobukTestSupport
import Testing

@MainActor @Suite(.serialized) struct MyTests {
    @Test func isolatedRoundTrip() throws {
        let dir = try TemporaryDirectory(prefix: "myapp-test")
        defer { dir.remove() }
        let (defaults, suite) = IsolatedDefaults.make()
        defer { IsolatedDefaults.remove(suite) }

        let theme = ThemeStore(defaults: defaults, defaultAppearance: .dark,
                               defaultPreset: .amber, appliesToApplication: false)
        // never activate NSApp, register real hotkeys, or open visible windows
    }
}
```

### Rendering offscreen PNG previews in tests

Support `BOBUKKIT_PREVIEW_DIR` so agents can visually inspect UI changes without opening windows on screen:

```swift
if let dir = ProcessInfo.processInfo.environment["BOBUKKIT_PREVIEW_DIR"] {
    let url = URL(fileURLWithPath: dir, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    // For ChromeWindow with VStack body:
    content.layoutSubtreeIfNeeded()
    content.displayIfNeeded()
    let bmp = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
    content.cacheDisplay(in: content.bounds, to: bmp)
    try #require(bmp.representation(using: .png, properties: [:])).write(to: url.appendingPathComponent("preview.png"))
}
```

**The kit's gallery** (`swift run BobukUIGallery .build/gallery` in the kit) shows all of this in one
control panel (`ControlPanel` in `Examples/Gallery/main.swift`), on the standard surface and on the
system material of macOS 26. It removes its own old files first and exits with 1 when a picture for this
macOS is missing or a measurement in `control-panel-comparison.txt` is wrong. What it relies on:
- `cacheDisplay` leaves the system material out, and `ImageRenderer` leaves AppKit views out. The
  gallery draws the bare material with the second and the content over it with the first. The veil, the
  strip and the border belong to the content only: drawn in both, an 80% veil becomes 96% and hides the
  material. The gallery fails when the panel hides more than 95% of the backdrop.
- A SwiftUI `LinearGradient` dithers differently from run to run. Draw a backdrop with Core Graphics when
  pictures are compared pixel by pixel.
- Set Reduce Transparency and Reduce Motion for one view with
  `.environment(\._accessibilityReduceTransparency, true)` and `\._accessibilityReduceMotion`, never in
  System Settings. `.environment(\.accessibilityEnabled, true)` makes SwiftUI build the accessibility
  tree of an offscreen view, so a test can read labels and tooltips.

- For grouped `Form` views (`formStyle(.grouped)`), capture `hosting` (`NSHostingView`) after `try await Task.sleep(for: .milliseconds(80))`.
- For non-Form `ChromeWindow` views, avoid wrapping the entire body in a root `ScrollView` (see Pitfalls below).

---

## 9. Text-only ACP Chat (`ACPAgentPreset` + `ACPClient` + `AgentChatView`)

BobukKit provides a reusable text-only chat over **ACP v1** (JSON-RPC 2.0 over stdio):
- `BobukCore`: `ACPAgentPreset` (built-in presets for **Antigravity**, **Codex**, **Claude**, **Pi**, **Kimi**, **Gemini**, **OpenCode**), `ACPProcessIsolation`, `ACPLaunchConfiguration`, `ACPClient`, `ACPModels`, `ACPError`.
- `BobukUI`: `AgentChatSession` (`@MainActor @Observable`) and `AgentChatView` (minimalist editorial thread, centered empty state with clickable `starters`, unified floating composer with `Agent · Model` switcher menu, optional sandbox pill, `⌘↩` send, `esc` stop, and inline error/recovery banner).

### Built-in ACP agent presets (`ACPAgentPreset.all`)

| Preset | Executable(s) | Arguments | Notes |
| --- | --- | --- | --- |
| `.antigravity` | `agy` | `acp --disable-telemetry --include-default-customizations=false` (`+--sandbox`) | Built-in ACP; requires model catalog |
| `.codex` | `codex-acp` | *(none)* | `npm i -g @agentclientprotocol/codex-acp` |
| `.claude` | `claude-agent-acp`, `claude-code-acp` | *(none)* | `npm i -g @agentclientprotocol/claude-agent-acp` |
| `.pi` | `pi-acp` | *(none)* | `npm i -g pi-acp` |
| `.kimi` | `kimi` | `acp` | Built-in ACP (`kimi acp --login`) |
| `.gemini` | `gemini` | `--acp` | Built-in ACP (`@google/gemini-cli`) |
| `.opencode` | `opencode` | `acp` | Built-in ACP (`brew install opencode`) |

### Step 1: Auto-detect available agents & launch in a working folder

Use `ACPAgentPreset.detectInstalled()` / `ACPAgentPreset.preferredAvailable()` to discover which CLI agents are installed on the user's Mac (`~/.local/bin`, `/opt/homebrew/bin`, `mise`, `volta`, `PATH`, or `BOBUK_ACP_<ID>_PATH`).

`ACPAgentPreset.launch(in:sandboxed:access:clientName:)` opens the agent in `directory` (`cwd`) with network access enabled:
- `access: .workspace(allowWrite: true, autoApproveTools: true)` (default) advertises ACP `fs/read_text_file` & `fs/write_text_file` scoped to `directory` (+ `additionalRoots`), allows tool calls, and streams active tool status to `session.activeTool`.
- `access: .textOnly` disables all ACP file/tool capabilities and disconnects on unexpected tool execution.
- `sandboxed: true` (default) wraps the process in `/usr/bin/sandbox-exec`, allowing reads/writes in `directory` and the agent's own state dir while blocking unrelated user folders (`~/Downloads`, `~/Desktop`, `~/Documents`, `/Volumes`, `/Network`). Never falls back to direct launch.
- `sandboxed: false` launches `.unrestricted` with the user's OS privileges.

```swift
let available = ACPAgentPreset.detectInstalled()
let agent = ACPAgentPreset.preferredAvailable()
let launch = try agent.launch(
    in: projectFolderURL,
    sandboxed: options.sandboxed,
    access: .workspace(allowWrite: true, autoApproveTools: true),
    clientName: "myapp"
)
let client = ACPClient(launch: launch)
```

For a custom agent or custom sandbox policy, construct `ACPLaunchConfiguration` directly:

```swift
import BobukCore
import Foundation

func makeAgentLaunch(
    agentURL: URL,
    workspace: URL,
    sandboxed: Bool,
    sandboxProfile: String
) throws -> ACPLaunchConfiguration {
    let isolation: ACPProcessIsolation = sandboxed
        ? .sandboxed(launcher: URL(fileURLWithPath: "/usr/bin/sandbox-exec"),
                     arguments: ["-p", sandboxProfile])
        : .unrestricted

    var args = ["acp", "--disable-telemetry"]
    if sandboxed { args.append("--sandbox") }

    return ACPLaunchConfiguration(
        executable: agentURL,
        arguments: args,
        directory: workspace,
        environment: [
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "TMPDIR": workspace.path + "/",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8",
        ],
        clientName: "myapp",
        isolation: isolation
    )
}
```

### Step 2: Wire `AgentChatSession` and `AgentChatView` in a `ChromeWindow`

```swift
import AppKit
import BobukCore
import BobukUI
import SwiftUI

@MainActor @Observable final class ChatOptions {
    var agent: ACPAgentPreset = .antigravity
    var sandboxed = true
}

struct AssistantView: View {
    let chat: AgentChatSession
    let theme: ThemeStore
    @Bindable var options: ChatOptions
    var onSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            AgentChatView(
                session: chat,
                agent: options.agent.name,
                intro: "Text-only session without file access.",
                emptyTitle: "How can I help?",
                placeholder: "Message…",
                starters: [
                    "Draft a rule for PDF invoices",
                    "Suggest an initial folder structure",
                ],
                sandboxed: $options.sandboxed,      // omit to hide the sandbox toggle
                agents: ACPAgentPreset.all,         // auto-detects Available vs Not Installed
                selectedAgent: $options.agent,
                workingDirectory: projectFolderURL, // shows active folder badge in composer
                tokens: theme.tokens                // or pass `palette: theme.pickerPalette`
            )

            // React to a complete, validated reply without mutating anything automatically:
            if let reply = chat.lastReply {
                // Parse and preview app-specific proposals here.
                EmptyView().onAppear { _ = reply }
            }

            Divider()
            ShortcutFooter(
                [.init("⌘↩", "send"), .init("esc", "stop")],
                palette: theme.pickerPalette,
                settingsHelp: "Settings · ⌘,",
                onSettings: onSettings
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .themedSurface(theme)
    }
}
```

### Step 3: Manage lifecycle in `AppDelegate`

Create the session lazily, disconnect when the window closes (releasing the child process and clearing transcript/draft), and `await chat.shutdown()` before quitting:

```swift
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let theme = ThemeStore.shared
    private let options = ChatOptions()
    private var window: ChromeWindow?
    private var terminating = false

    private lazy var chat = AgentChatSession(
        makeClient: { [weak self] in
            guard let self else { throw ACPError.disconnected }
            let launch = try makeAgentLaunch(
                agentURL: agentBinaryURL,
                workspace: privateScratchDir,
                sandboxed: self.options.sandboxed,
                sandboxProfile: mySandboxProfile
            )
            return ACPClient(launch: launch)
        },
        preparePrompt: { userText in
            "Reply with plain text and an optional JSON block.\n\n\(userText)"
        },
        displayReply: { rawReply in
            // Optional: strip wire JSON from the visible bubble while keeping `chat.lastReply` intact.
            stripJSONBlock(from: rawReply)
        },
        // Optional: block Send and show a Reconnect banner if the agent returns no model catalog.
        missingModelsMessage: "The agent did not return any models. Check your connection, then reconnect."
    )

    func openChatWindow() {
        if window == nil {
            let size = ChromeMetrics.windowSize(forBody: NSSize(width: 480, height: 560))
            let win = ChromeWindow(contentRect: NSRect(origin: .zero, size: size), theme: theme, showsTitle: true)
            win.title = "Assistant"
            win.delegate = self
            let hosting = win.setContent(AssistantView(chat: chat, theme: theme, options: options, onSettings: { /* ... */ }))
            hosting.sizingOptions = []
            win.center()
            window = win
        }
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        chat.disconnect()
        options.sandboxed = true // restore safe default
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminating else { return .terminateLater }
        terminating = true
        Task {
            await chat.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
```

### Headless one-shot call (no UI required, explicit `model` & `effort`)

Works in pure `*Core` targets, background workers, or CLI tools — no AppKit/SwiftUI needed. `model` matches exact ID, display name, or case-insensitive substring; `effort` maps to the agent's ACP `thought_level` / `reasoning_effort` option (`"low"`, `"medium"`, `"high"`, `"xhigh"`, `"max"`):

```swift
import BobukCore

let reply = try await ACPAgentPreset.antigravity.ask(
    "Classify fiber_2026-03.pdf into one folder.",
    in: archiveFolderURL,
    options: ACPPromptOptions(
        model: "gemini-3.8-flash",
        effort: "low",
        sandboxed: true,
        access: .textOnly // or .workspace(allowWrite: false) to let the agent inspect files
    ),
    clientName: "myapp"
) { chunk in
    // Optional streaming callback
}
print(reply.text, reply.model ?? "", reply.effort ?? "")

// Or auto-pick the first installed agent on the user's Mac:
let quick = try await ACPAgentPreset.ask(
    "Summarize README.md",
    in: projectFolderURL,
    options: ACPPromptOptions(effort: "medium", access: .workspace(allowWrite: false)),
    clientName: "myapp"
)
```

For UI sessions (`AgentChatSession`), pass `initialModel:` and `initialEffort:` to pre-select them automatically on connect, and `idleTimeout:` (e.g. `.seconds(15 * 60)`) to automatically terminate an idle agent subprocess after inactivity while keeping the visible transcript and draft intact (`disconnectedForInactivity` becomes `true`, and `noteActivity()` resets the timer).

### Save and restore a conversation

`AgentChatSession` keeps `messages` read-only. An app that stores conversations reads `transcript` and gives saved entries back with `restoreTranscript(_:)`. The kit has no file format, limits or list of conversations: map `TranscriptEntry` to your own `Codable` type.

```swift
let chat = AgentChatSession(
    makeClient: { try makeClient() },
    preparePrompt: { $0 },                              // every later prompt of a session
    idleTimeout: .seconds(15 * 60),
    prepareFirstPrompt: { userText, earlier in          // the first prompt of every fresh agent session
        guard !earlier.isEmpty else { return userText }
        // Your policy: which messages, in which words. Keep the result within ACPClient.maxPromptBytes.
        return recap(of: earlier, limit: ACPClient.maxPromptBytes - userText.utf8.count) + userText
    }
)

save(chat.transcript)                                   // [AgentChatSession.TranscriptEntry]

chat.restoreTranscript([
    .init(isUser: true, text: "Sort these", attachmentNames: ["march.pdf"]),
    .init(isUser: false, text: "The first file", isInterrupted: true),
])
chat.restoreTranscript([])                              // an empty chat
```

- **`transcript`** has the text, attachment names and `isInterrupted` of each message, never thoughts, tools or attachment contents. A reply that is still streaming is marked as interrupted, so you can save at any moment. Empty replies are left out.
- **`restoreTranscript(_:)`** replaces the conversation and starts no agent. Like `disconnect()`, it closes the current agent, ignores its late callbacks and clears the draft, attachments, error and pending tool approval; save the draft first if you need it. `lastReply` becomes `nil`, so code that acts on replies does not run again. `↑`/`↓` recall keeps the prompts sent in this session object and does not add the restored ones.
- **`prepareFirstPrompt`** replaces `preparePrompt` for the first prompt of each agent session: a new or restored chat, and the first prompt after an idle disconnect, a failure, a reconnect or a tool approval. It receives the user text and the transcript before that message (`[]` in a new chat). It may be called again when that prompt did not reach the agent, so do not change state in it. Without it, every prompt uses `preparePrompt`.
- `AgentChatView` opens a restored conversation at its end and shows `Interrupted` under restored incomplete replies. **Regenerate** is off when the last user message was restored with attachments, because only their names are known.
- `disconnect()` still clears the conversation, and so do the view's **Disconnect**, agent switch and **Reconnect** and the close of `AgentChatWindowController`: an empty `transcript` does not mean that the user deleted the saved copy.

### Agent auto-detection & ACP adapter setup

- Use `ACPAgentPreset.detectAll()` to distinguish `.ready(executableURL:)`, `.needsACPAdapter(cliURL:)` (base CLI like `codex`, `claude`, or `pi` is installed, but its separate `-acp` adapter is missing), and `.notInstalled`.
- Lookup scans common macOS GUI-invisible paths (`~/.local/bin`, `~/.gemini/antigravity-cli/bin`, `~/.claude/local`, `~/.local/share/mise/installs/*/latest/bin`, `~/.local/share/mise/shims`, `~/.nvm/versions/node/*/bin`, fnm in `$FNM_DIR`, `~/.fnm`, `$XDG_DATA_HOME/fnm` or `~/.local/share/fnm` and `~/Library/Application Support/fnm` (the `default` alias first, then versions, newest first), `~/.volta/bin`, `~/.bun/bin`, pnpm in `~/Library/pnpm/bin`, `~/.local/share/pnpm/bin` and `$PNPM_HOME/bin` (pnpm 11+) before the pnpm 10 folders, `~/.npmrc` `prefix`, Homebrew) and keeps shim `argv[0]` names intact.
- In tests, set `BOBUK_ACP_SYSTEM_BINS` in the passed `environment` (empty for none) so agents installed in Homebrew or `/usr/local` on the test machine never leak into detection results.
- Call `try await preset.installACPAdapter()` to install a missing npm ACP adapter (`@agentclientprotocol/codex-acp`, `@agentclientprotocol/claude-agent-acp`, `pi-acp`). `AgentChatView` automatically shows an **Install ACP Adapter** banner when a `.needsACPAdapter` agent is selected, and Settings forms can embed `ACPAdapterInstallRow(preset:onInstalled:)`.

### Rules & security boundary

- **Agent / Model / Effort picker:** embed `AgentSettingsSection(preferences:tokens:)` inside a `ThemedSection("AI Agent", tokens:)` in Settings, or open a standalone picker window via `AgentSettingsWindowController(preferences:theme:)`. It auto-detects installed agents, installs missing ACP adapters, probes live models & effort levels via `ACPAgentPreset.probeCapabilities(...)`, and persists selections in `AgentChatPreferences`.
- **Turnkey window & persistence:** use `AgentChatWindowController` (wraps `ChromeWindow` + `HostedWindowController` + `+` New Chat strip button + `ShortcutFooter`) and `AgentChatPreferences` (persists selected agent, model, and effort in `UserDefaults`).
- **Text size and send key:** `.chatTextScale(_:)` (BobukUI) scales every font of the chat (transcript, headings, code and composer; `ChatTextScale` and `ChatSendKey` live in BobukCore so app configs can store them; `ChatTextScale.range` 0.8–2.0, `stepped(_:by:)` for ⌘+/⌘−). `.chatSendKey(.return)` sends on `↩` (`⇧↩`/`⌥↩` add a line: the composer inserts it itself, because the SwiftUI `TextField` does not; an input method's `↩` still confirms its text; `ChatSendKey.returnAction(…)` holds the rule); the default `.commandReturn` keeps `⌘↩` and `↩`/`⇧↩` add a line the same way. Both are environment values, so set them on the view or any ancestor.
- **Built-in chat UX:** auto-connects on `⌘↩` from disconnected/idle state, collapsible tool/thought activity disclosure, jump-to-bottom (`↓`) pill when scrolled up, drag-and-drop files or paste images (`ACPAttachment`; `⌘V` with an image and no text on the clipboard attaches it, since the composer field pastes only text), `Regenerate` on the last reply, and `↑`/`↓` prompt history recall.
- **Markdown & raw copy:** `AgentChatView` renders Markdown (headings, lists, tables, horizontal rules, blockquotes, inline styles, and fenced code blocks with a per-block Copy button). Every message supports text selection, hover **Copy Markdown**, right-click **Copy Markdown**, and **double-click** to copy the exact raw Markdown as plain text (`NSPasteboard.PasteboardType.string`, never RTF).
- **No credentials in BobukKit:** the local CLI must already be authenticated in Terminal; `ACPClient` maps `-32000` auth errors to `ACPError.authenticationRequired`.
- **Replies in your own chat (direct API, another provider):** render each assistant message with `ChatAssistantReply(markdown:status:tokens:pasteboard:onRegenerate:activity:)` instead of a plain `Text`; it is the component `AgentChatView` uses, so lists, fenced code, bold, `.chatTextScale(_:)`, selection, double-click and hover/right-click **Copy Markdown** (the exact source as plain text) match. Pass `status:` (e.g. `"GENERATING · MODEL"`) while the reply streams, `onRegenerate:` only on the last reply, and an empty `markdown` shows `…` until text arrives. Keep composer recall identical with `ChatPromptHistory`:

```swift
@ObservationIgnored var history = ChatPromptHistory()   // in your @Observable session
func send() { history.record(draft); /* … */ }           // trims, skips empty and repeats of the latest, keeps 50

TextField("Message…", text: $chat.draft, axis: .vertical)
    .onKeyPress(.upArrow) {
        guard let text = chat.history.recallPrevious(draft: chat.draft) else { return .ignored } // only from an empty draft
        chat.draft = text
        return .handled
    }
    .onKeyPress(.downArrow) {
        guard let text = chat.history.recallNext() else { return .ignored } // past the newest: the stashed draft
        chat.draft = text
        return .handled
    }
```
- **Complete replies only:** `chat.lastReply` is populated only after `stopReason == "end_turn"` with non-empty text, never on cancelled or truncated turns. Always validate it before deriving app actions, and never execute it as code.
- **Process boundary vs. ACP callbacks:** `ACPClient` advertises empty `clientCapabilities`, attaches no MCP servers, rejects `session/request_permission` and unknown server methods, and disconnects on unexpected `tool_call` execution (`ACPError.unexpectedTool`). That does **not** restrict the agent's own built-in tools — the caller owns process confinement, working directory, and environment. Keep ACP policy and process isolation separate.
- **Offline tests:** pass a small `/bin/bash` fixture script to `ACPLaunchConfiguration(..., isolation: .unrestricted)` (see `Tests/BobukCoreTests/ACPClientTests.swift` and `Tests/BobukUITests/AgentChatSessionTests.swift`). Never call live models or real credentials in tests.

---

## 10. Known Pitfalls & Agent Checklist

| Pitfall | Fix |
| --- | --- |
| `tokens.pickerPalette` fails to compile with *"function produces expected type"* | `ThemeTokens.pickerPalette(increasedContrast: Bool = false)` is a **method** (`tokens.pickerPalette()`); `ThemeStore.pickerPalette` is a **property**. |
| `SettingsView` wrapped in a root `ScrollView` renders blank/transparent in `cacheDisplay` | Don't use a root `ScrollView` on a fixed `ChromeWindow`. Use a `VStack` + `.fixedSize(horizontal: false, vertical: true)` and dynamically resize the `ChromeWindow` height via `GeometryReader` (see Recipe 3). |
| `ThemeSettingsSection` inside `Form` renders broken/white | Use `ThemeSettingsFormRows(theme:)` inside grouped `Form`, and `ThemeSettingsSection(theme:)` inside non-Form `VStack` cards. |
| `@Environment(\.isFocused)` is true in a button that has no focus | It reports the nearest focusable ancestor, so a focused container counts when the Button itself cannot take the focus. Use `QuietButtonStyle` / `GlyphButton`, or `@FocusState` with `.focused` on the Button. |
| `NSApp` crashes with `Unexpectedly found nil` in isolated unit tests | Use `NSApplication.shared` (not `NSApp`) inside lazy singletons and test helpers. |
| Swift 6 actor error on default parameter `theme: ThemeStore = .shared` | Accept `theme: ThemeStore? = nil` and resolve `theme ?? .shared` inside the `@MainActor` body. |
| `SIGSEGV` (`signal 11`) in consumer tests after changing a public struct/class in BobukKit | Run `swift package clean` in the consumer app. **Warning:** this also deletes `.build/sparkle-tools/bin`; before running `Scripts/release/doctor.sh`, restore it from `.build/artifacts/sparkle/Sparkle/bin`. |
| `swift build` / `swift test` fails in sandbox writing `/var/folders/.../ModuleCache` | Pass `CLANG_MODULE_CACHE_PATH=/tmp/cc-<app> SWIFT_MODULE_CACHE_PATH=/tmp/sc-<app> swift test --disable-sandbox`. |
| `Bundle.module` crashes inside a packaged `.app` | Use `AppBundle.resourceBundle(named:)` — works in both `swift test` and `Contents/Resources`. |
| Name collision if a legacy app still defines `RGB` or `ThemeTokens` | Migrate `*Core` to `@_exported import BobukCore` and delete duplicate definitions (as in lowkey). |
| Drift of `Scripts/release`, an entry point or the kit checkout fails `--check` or `doctor.sh` | Never patch the copy. Restore it from git; for the checkout, remove `.build` and run `Scripts/check.sh --locked`. To change the kit, change BobukKit (`swift test`, `Scripts/test_sync.sh`, raise `VERSION`); then, in the app's own Ticket, run `Scripts/check.sh` and commit `Package.resolved` and `Scripts/`. |
| `Package.resolved` conflicts between two branches | Take either side, then run `Scripts/check.sh`: the new cycle writes one revision and its scripts. Never merge the scripts by hand. |
| A local change of the kit should be tried in an app | `swift package edit BobukKit --path ../BobukKit` for your own builds; every check and the release refuse it until `swift package unedit BobukKit`. |

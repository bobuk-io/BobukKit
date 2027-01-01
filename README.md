# BobukKit

The name is a Ukrainian pun: **Бобук Кіт** — “Bobuk the Cat”. Bobuk is the
author's name, and Ukrainian **кіт** means “cat”. A toolkit with a cat in its name. :)

The shared library of the native bobuk-io apps (Ting, lowkey, Splash Finish, HAScS, Groundwork, Ahti): their
window shell, panels, controls, system services, Homebrew updates and the release kit.
Canonical repository: https://github.com/bobuk-io/BobukKit. Requires macOS 14 and Swift 6.2.
**Before you write a window, a panel, a button style, a theme, a hotkey, a file store, a process
runner or an update flow in an app, find it in the catalog below.** If it is missing and two apps
need it, add it here, not to the app. Agents: read `AGENTS.md` and **`COOKBOOK.md`** (copy-pasteable
recipes, exact API signatures, and known macOS/Swift 6 pitfalls). When a row almost fits, see "Does it really fit?" in the cookbook. In an app, read them in the pinned
package: `.build/checkouts/BobukKit/` (`Vendor/BobukKit/` before the app's migration).

## Catalog: task → component

| Task | Use | Product |
| --- | --- | --- |
| Any app window (Settings, Welcome, permissions, update progress, browser) | `ChromeWindow`: accent line, strip with close on the left, `body` for content; `setContent(view)` / `ChromeWindow.hosting(view)` for SwiftUI (no safe-area offset); `contentSize(forBody:)`; ⌘W closes and ⌘C/⌘V/⌘Z reach text fields even without an Edit menu | BobukUI |
| A close, back, reload… button of a window | `StripButton(glyph:label:)` in `ChromeWindow(leading:trailing:)` or `strip.addTrailing` | BobukUI |
| Show/close one window, remember its frame, release or keep its content on close | `HostedWindowController` (`prepare()` builds without showing, `sizesToFitContent`, `releasesContentOnClose`, `onClose`). It owns the lifetime and the frame; the look is the `NSWindow` you return, usually a `ChromeWindow` | BobukUI |
| SwiftUI content that must close or read its own window | `.windowReference(WindowReference())` | BobukUI |
| A floating panel (launcher, inbox, prompt, HUD) | `BobukPanel(kind:)` with `onDismiss`, `onCommandKey`, `suspendDismissal()`; `swallowsOtherCommandKeys = false` when SwiftUI content has its own ⌘ shortcuts | BobukUI |
| ⌘C/⌘V/⌘Z in a non-activating panel, ⌘Q must not quit | built into `BobukPanel`; `EditCommand.classify` | BobukUI |
| Which screen and where a panel appears | `window.place(size:anchor:)`, `Screens.underPointer`, `PanelPlacement` | BobukUI / BobukCore |
| Grow a panel with its content, top edge fixed | `window.fitHeight(to:)`, `PanelPlacement.resize` | BobukUI / BobukCore |
| Line icons (close, terminate Q, back, download, lock, reload, plus, check, settings…) | `Glyph`, `GlyphView` (AppKit), `GlyphImage` (SwiftUI) | BobukUI |
| An icon action inside content (dismiss a card, remove a row) | `GlyphButton` (SwiftUI; square or `width:height:glyphSize:hoverFill:`, separate `help:`) | BobukUI |
| An icon that comes from data as one string: `app:<bundle id>`, `file:<path>`, `base64:<PNG or JPEG>`, an emoji or an SF Symbol name | `IconSource(text) ?? .placeholder`, `IconView(source, size:)`, `IconStore` (background loading, bounded cache) | BobukCore / BobukUI |
| Markdown: parse it, show it in a text view with aligned tables, links and `![name](app:…)` icons | `MarkdownText.parse(_:options:)` (`.output`, `.chat`), `MarkdownRenderer`, `NSTextStorage.loadIcons()`, `textWithIconNames(in:)`, `MarkdownLinkAction.follow` | BobukCore / BobukUI |
| Picker rows, badges, search field, shortcut hints (+ optional Settings gear), panel frame | `PickerRow`, `PickerBadge`, `PickerSearchField`, `ShortcutFooter(..., onSettings:)`, `.pickerPanel` (SwiftUI), `PickerSurfaceView` (AppKit panels); text size: `\.panelTextScale`, `.scaledFont(size:)` | BobukUI |
| Whole views in rows that wrap: footer buttons, app tiles, tags | `FlowLayout(spacing:lineSpacing:)`, `FlowLayout.frames(sizes:width:spacing:lineSpacing:)` for a test or a layout of your own | BobukUI |
| Keyboard focus of a row, apart from its selection | `PickerRow(selected:focused:palette:)`; `QuietButtonStyle` and `GlyphButton` outline their own focus | BobukUI |
| Warning and destructive commands: color, symbol, tooltip and spoken text | `CommandRole` in `ShortcutHint(_:_:role:help:accessibilityDescription:)`, `QuietButtonStyle(palette:role:)`, `GlyphButton(…, role:)`; `PickerPalette.warning`, `.danger`, `.riskColor(for:)`; `ThemeTokens.warning`, `.danger` | BobukCore / BobukUI |
| Light/dark colors from hex, the shared amber palette | `NSColor.dynamic(light:dark:)`, `BobukColors`, `PickerPalette.bobukAmber` | BobukUI |
| App-wide Light/Dark/System setting | `AppearanceChoice` (`apply()`, `stored(in:key:)`) | BobukUI |
| Color themes: 18 multi-color presets, 10 customizable color roles, WCAG contrast tokens, live store & Settings UI | `RGB`, `ThemeColorRole`, `ThemePreset`, `ThemeColors`, `ThemePaletteConfig`, `ThemeTokens`, `ThemeStore`, `ThemedSection`, `ThemeSettingsSection`, `ThemeSettingsFormRows`, `ThemeSwatchStrip`, `ThemePreview`, `.themedSurface(_:)`, `ChromeWindow.bindTheme`, `BobukPanel.bindTheme` | BobukCore / BobukUI |
| Small bordered or accent button, mono caps label | `QuietButtonStyle(palette:prominent:role:)`, `MonoLabel` | BobukUI |
| `DisclosureGroup` that opens from its whole header row, not only from the chevron | `.disclosureGroupStyle(.fullRow)` (`FullRowDisclosureStyle`) | BobukUI |
| A short message near the top of the screen: waits for the user's next input, then 3 s (confirmation) or 6 s (warning, error); up to three stacked; optionally clickable, persistent or with a running/done indicator | `ToastController.show(_:kind:indicator:duration:onClick:)`, `ToastKind`, `ToastIndicator`; rules in `ToastStack` | BobukUI / BobukCore |
| Global hotkey (no Accessibility permission) | `GlobalHotkeyCenter(signature:)` | BobukSystem |
| Hotkey strings `option+shift+cmd+f`, key names, modifier taps | `Hotkey`, `KeyCodes`, `ModifierSet`, `ModifierTapDetector` | BobukCore |
| Keys macOS never reports (Stop, Again, Undo, Cut, Copy, Paste, Find, F21–F24) as hotkeys, opt-in with Input Monitoring | `HIDKeyMonitor` → `GlobalHotkeyCenter.extendedKeys`, `onUnclaimedExtendedKey`, `KeyCodes.extended` | BobukSystem / BobukCore |
| Key names of a leader-menu sequence (any key but Esc, ⌫, ⌦, arrows) | `SequenceKey.name(keyCode:latin:)`, `isValid`, `display`, `spoken` | BobukCore |
| Named key codes instead of 53/36/126/43, layout-independent digits | `VirtualKey` | BobukCore |
| The Latin key of an event on a Russian/Ukrainian layout | `KeyTranslator.latin`, `KeyEquivalent.latin(of:)` | BobukSystem / BobukUI |
| Text typed on the wrong layout (ыфафкш → safari) | `KeyboardLayoutSwap.variants(of:)` | BobukCore |
| Fuzzy search in names and choices (1pwd, 1pvd → 1Password; vsc → Visual Studio Code; wrong layout) | `FuzzyQuery(query).match(text)` (`kind`, `score`, `positions`), `FuzzyMatcher.filter(_:matching:texts:)`, `AttributedString.highlighting(_:query:color:)` for matched letters | BobukCore / BobukUI |
| Only one shortcut recorder at a time, hotkeys off while recording | `HotkeyRecordingGate` | BobukSystem |
| Launch at login | `LoginItem` | BobukSystem |
| Accessibility permission | `AccessibilityPermission` | BobukSystem |
| Bring an accessory app to the front | `AppActivation.activate()` (never `activate(ignoringOtherApps:)`) | BobukSystem |
| Secrets | `KeychainItem(service:account:)` | BobukSystem |
| Reload when a file or a folder of files changes on disk | `FileWatcher(url:)`; `FileWatcher(folder:)` for the files directly in an existing folder. A folder that comes and goes, or a subfolder, needs a watcher of its own (cookbook §6) | BobukSystem |
| Config/support paths with one env override for tests (a file like `TING_CONFIG` or a folder like `SPLASH_FINISH_HOME`) | `AppPaths` (`config`, `file`, `dataFile`, `companion`) | BobukCore |
| A path as people read it, with `~` for a given home folder | `AppPaths.abbreviated(_:home:)` | BobukCore |
| One Codable value in a JSON file, explicit corrupt-file policy | `JSONFileStore` (`.refuseWrites` or `.backUp`; pretty JSON, no symlinks). For an existing file compare its policy first | BobukCore |
| Atomic writes that refuse symlinks; single-instance lock | `SafeFile.write`, `FileLock` | BobukCore |
| Most-recent-first history | `RecentList` | BobukCore |
| Run a program to its end with time limit, output cap and cancel | `ChildProcess.run` (async); `ChildProcess.runBlocking` in a synchronous callback. Not for a helper that must outlive the app or that needs a terminal | BobukCore |
| Text as one word of a shell command that someone else runs | `ShellWord.quoted(_:)` | BobukCore |
| Embed a full ACP agent chat (presets, settings picker, window controller, preferences, Markdown, attachments, headless `ask`) | `ACPAgentPreset`, `ACPAttachment`, `ACPClient`, `AgentChatSession`, `AgentChatView`, `AgentSettingsSection`, `AgentSettingsWindowController`, `AgentChatWindowController`, `AgentChatPreferences`, `.chatTextScale(_:)`, `.chatSendKey(_:)` | BobukCore / BobukUI |
| Save and resume agent chats: read the conversation, put a saved one back, give a fresh agent session its context | `AgentChatSession.transcript`, `restoreTranscript(_:)`, `TranscriptEntry`, `prepareFirstPrompt:` | BobukUI |
| Show an assistant reply in any chat (ACP or a direct API): Markdown, double-click / Copy Markdown of the raw source, streaming status, Regenerate; `↑`/`↓` prompt recall | `ChatAssistantReply`, `ChatPromptHistory`, `.chatTextScale(_:)` | BobukUI |
| App ↔ command-line companion IPC | `MessagePortServer`, `MessagePortClient` (`sendTimeout`, `waitForServer(keepWaiting:)`) | BobukCore |
| The real `.app`, version, resource bundles without `Bundle.module` (also under `swift test`) | `AppBundle` | BobukCore |
| Logging | `BobukLog.logger("category")`, `subsystem:` for a helper or a command-line tool | BobukCore |
| An app in several languages: English in the code, plural forms, one check for missing translations | `Phrase`, `Speech(bundle:)`, `AppLanguage`, `Scripts/release/localize.py` | BobukCore / scripts |
| Sizes and time spans in words (64.2 GB, 7 months; 64,2 ГБ, 7 месяцев) | `Amount.size(_:)` (decimal, as Finder counts disks; not for memory), `Amount.span(days:)` | BobukCore |
| The menu bar with the standard items, translated | `MainMenu(app:target:settings:)`, `file`, `edit`, `view`, `menu`, `window`, `install()` | BobukUI |
| Sparkle or Homebrew updates, the brew progress window (asks to `brew trust` the cask when Homebrew refuses it) | `UpdateService.detect(app:makeSparkle:)`, `HomebrewLaunch`, `HomebrewTrust` | BobukUpdates |
| Which Homebrew cask owns an installed app, without knowing the cask: confirmed, absent, ambiguous or unavailable | `HomebrewDetection.owner(of:prefixes:)` → `HomebrewOwner`, `HomebrewCheckProblem` | BobukCore |
| Which files in `~/Library` belong to one app, with evidence, rejected look-alikes and unknowns (read-only) | `ApplicationOwnership.files(of:inventory:home:)`, `InstalledApplication.read(_:)`, `ApplicationInventory` | BobukCore |
| Test folders, fake executables and `.app` bundles, isolated defaults | `TemporaryDirectory`, `IsolatedDefaults`, `VersionFile` | BobukTestSupport |
| Signing, notarization, GitHub release with the appcast, cask, site deploy; version bump with `prepare.sh` | `ReleaseKit/` (copied to `Scripts/release`) | scripts |

## Rules of the shell

- **Window controls live in the strip.** A window has exactly one close control: the strip's
  close button, `performClose`, ⌘W. Never draw an `xmark` button inside a window's content;
  never hand-roll a borderless window to look like `ChromeWindow`.
- **Windows** use a 2-point accent and a 20-point strip (`ChromeMetrics`). **Panels** use the
  picker surface: 14-point corners, a 3-point accent, a 1-point border (`PickerMetrics`). Panels
  have no close button: Esc, ⌘W and focus loss close them (`BobukPanel`).
- Colors come from the app (`PickerPalette`, `ChromeStyle`); the kit owns geometry and behavior.
  Identical colors across apps belong in `BobukColors`.
- Focus, selection and risk never depend on color alone: the focus is an outline in the text ink, a
  risk has a word or a symbol (`CommandRole.symbolName`).
- Use native Buttons with accessibility labels; strip buttons are accessibility buttons with
  the shortcut in their label ("Close · ⌘W"). Decorative glyphs are hidden from accessibility.
- The kit's own texts follow the language of the app (`AppLanguage`): English, Russian or Ukrainian when
  the app declares it in `CFBundleLocalizations`, else English. An app passes a title of its own translated.
- No automatic focus stealing, synthetic key events or animation beyond the chrome color fade.

## Products

| Product | Depends on | Notes |
| --- | --- | --- |
| `BobukCore` | Foundation | Safe in *Core targets and command-line tools; no AppKit. |
| `BobukSystem` | BobukCore, AppKit, Carbon, Security, ServiceManagement | |
| `BobukUI` | BobukCore, BobukSystem | |
| `BobukUpdates` | BobukCore, BobukSystem, BobukUI | Sparkle is **not** a dependency: apps that ship Sparkle pass a `SparkleUpdating` adapter. |
| `BobukTestSupport` | BobukCore | Test targets only; no assertions, works with XCTest and Swift Testing. |

## How an app takes the kit

An app pins **one public revision** for both halves of the kit: the Swift package, resolved by
SwiftPM, and the release kit, copied into `Scripts/release` and `Scripts/`.

```swift
.package(url: "https://github.com/bobuk-io/BobukKit.git", branch: "main"),
```

The tracked `Package.resolved` holds the exact revision. The URL and the branch are fixed: another
source, a local path, `swift package edit` or a mirror is refused. The repository is public, so
nothing here needs a GitHub account: the scripts run Git and SwiftPM without the person's Git
configuration, netrc, Keychain or credential helpers.

```sh
# in an app
Scripts/check.sh                 # a new cycle: fetch public main once, pin it, copy the release kit
                                 # of the same revision, then swift build, swift test, EXTRA_TESTS
Scripts/check.sh --locked        # the same checks with the committed lock; never looks at main
Scripts/update_bobukkit.sh       # only the update of a cycle, without the app's build and tests
Scripts/update_bobukkit.sh --check                # read-only: lock, source, checkout, managed files
Scripts/release/test_spm_consumer.sh              # the app's contract, offline, under a minute
Scripts/release/verify_spm_build.sh               # clean real builds, tests and both architectures

# in this repository
swift test                      # kit tests (no real hotkeys, Keychain items or brew)
swift run BobukUIGallery .build/gallery   # offline renders of panels and windows; fails when one is missing
Scripts/test_sync.sh [section]  # offline tests of sync, cycles, migration and the app contract
ReleaseKit/release/test_kit.sh  # offline release kit tests
ReleaseKit/release/verify_spm_build.sh --fixture  # real SwiftPM: main moves from A to B, no network
Scripts/sync.sh --check         # the apps of consumers.txt; never write
Scripts/sync.sh /path/to/app    # once, for a fresh app that has no update_bobukkit.sh yet
```

The gallery draws the same control panel twice, as `control-panel-standard-*.png` and, on macOS 26,
`control-panel-material-*.png`: light and dark, 100% and 200%, Reduce Transparency, Reduce Motion and
gray. `control-panel-comparison.txt` has the macOS version and the measurements: strip, rows, outline
contrast, risk labels, equal layout, how much of the backdrop the material variant hides and how much
the two variants differ. On macOS 14 and 15 it has only the standard panel and says so. The
material pictures approximate the material: its live blur exists only on the screen.

A changed `Package.resolved` and changed files in `Scripts/` are one change: they need a new commit
of the app, with `Scripts/check.sh` passed. Review, the Merge train, packaging and a Deploy use only
the locked revision. The pins of other packages stay as they are.

**Read the documents of the pinned kit** in `.build/checkouts/BobukKit/`: `README.md`, `AGENTS.md`
and `COOKBOOK.md`, after `Scripts/check.sh --locked` or `swift package resolve`. The checkout is
read-only for you: a changed file there fails the checks.

### Migrating an app from Vendor/BobukKit

1. `Scripts/update_bobukkit.sh`: the last snapshot, with the scripts of 0.26.0 or later. (Optional:
   an older updater migrates too.)
2. In `Package.swift`, replace `.package(path: "Vendor/BobukKit")` with the line above; products
   and `package: "BobukKit"` stay. Remove `Vendor/BobukKit/Scripts/check-vendor.sh` from
   `EXTRA_TESTS` in `release.env` and from any other script.
3. `Scripts/check.sh`. It pins `main`, copies the release kit and removes `Vendor/BobukKit`, but only the
   marked snapshot: it refuses a symbolic link, an unmarked folder and a snapshot with files or
   changes of the app.
4. `Scripts/release/test_spm_consumer.sh` and `Scripts/release/verify_spm_build.sh`, then commit
   `Package.swift`, `Package.resolved`, `release.env`, `Scripts/` and the removed snapshot together.

Apps migrate one after another. Until then `Vendor/BobukKit` works as before:
`Scripts/update_bobukkit.sh [--check] [ref]` copies or compares the snapshot, listed in
`MANIFEST.sha256` and marked by `.bobukkit-vendor`; `Vendor/BobukKit/Scripts/check-vendor.sh`
verifies it and runs the kit tests. `consumers.txt` names the six apps of the kit, each once, by paths relative
to this checkout; `Scripts/test_sync.sh consumer` fails when the list changes without its test.

When something fails, see "Recovery" in `ReleaseKit/release/README.md`.

## Release kit

`ReleaseKit/release` and `ReleaseKit/entry` are the canonical release scripts of every app
(see `ReleaseKit/release/README.md`). `Scripts/sync.sh` copies them into `<app>/Scripts/release`
(marked by `.bobukkit-release`) and the entry points into `<app>/Scripts`, for apps with a
`release.env`. `ReleaseKit/release/ENTRIES` lists the entry points: a new one needs a `managed` line,
a retired one moves to `obsolete` and is then removed from the apps. Every other file in
`<app>/Scripts` belongs to the app. App facts (`release.env`,
`version.env`, `Info.extra.plist`, `App.entitlements`, `homebrew_cask.rb`, `check_bundle.swift`) stay in
the app. `doctor.sh` checks a pinned app against its locked revision, and an app with
`Vendor/BobukKit` against `../BobukKit` or the kit's `main`.

## Changing the kit

A kit change is a Ticket here: edit the kit, add or update tests, run `swift test`, the gallery
(`swift run BobukUIGallery <dir>`, look at the PNGs), `Scripts/test_sync.sh`,
`ReleaseKit/release/test_kit.sh` for release changes, and raise `VERSION`. The Ticket ends there;
it does not touch the apps. Once it has landed, each app takes the kit in a Ticket of its own:
`Scripts/check.sh` (a new cycle and the app's tests) and a look at its actual windows, then a commit
of `Package.resolved` and `Scripts/` with that app. Never edit the checkout of the kit, `Vendor/BobukKit`
or `Scripts/release` in an app. No hosted CI is required.

## License

0BSD, see LICENSE. No external runtime dependencies. The adapted release scripts in `ReleaseKit` keep their MIT license; see THIRD_PARTY_NOTICES.md.

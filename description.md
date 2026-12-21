Merge BobukKit PR #6 and respect Reduce Motion in FullRowDisclosureStyle

First run `git merge gh/pr-6` in the Ticket branch. Preserve @Guria's commits and resolve conflicts keeping both sides. Read the PR discussion in the Handoff. Verify that gh/pr-6 is an ancestor of HEAD.
Keep the public `.disclosureGroupStyle(.fullRow)` API and its use in ThemeSettingsFormRows and ThemeSettingsSection. Preserve the 8 pt gap before Surface and the Form label alignment with color wells for Panel, Accent, Text and advanced colors. Inspect the layout, off-screen Form renders and the PNGs from `swift run BobukUIGallery "$(mktemp -d)"`.
Read `@Environment(\.accessibilityReduceMotion)` in FullRowDisclosureStyle. Pass nil to withAnimation when enabled and retain `.easeInOut(duration: 0.15)` otherwise. Use a private View if needed for live environment updates. Extend FullRowDisclosureStyleTests to verify both animation choices on expansion and collapse, including an environment change in the mounted view. Keep the off-screen click tests for the chevron, title, empty header end and content. Never activate the app or show test windows on screen.
Keep VERSION 0.22.0 and the README and COOKBOOK entries. Credit @Guria and PR #6 in CONTRIBUTORS.md and English docs/releases/v0.22.0.md.
Run swift build, the focused tests and Scripts/test_sync.sh. Run full `swift test` with Xcode including PickerSearchFieldTests and report results. If Xcode is unavailable, explicitly report the missing coverage for completion before merge. Only the identical swiftUISurfaceMatchesTheAppKitSurface failure reproduced on unchanged main is exempt. Do not fix or suppress it. No app vendor updates, landing changes, publishing or deployment.

## Files

- `Sources/BobukUI/FullRowDisclosureStyle.swift`
- `Sources/BobukUI/ThemeSettingsView.swift`
- `Tests/BobukUITests/FullRowDisclosureStyleTests.swift`
- `README.md`
- `COOKBOOK.md`
- `VERSION`
- `CONTRIBUTORS.md`
- `docs/releases/v0.22.0.md`
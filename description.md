Open More colors from its whole row and even out its spacing

In the theme settings, only the chevron of "More colors" was clickable. A click on the title or the rest of the row did nothing, because the automatic macOS `DisclosureGroup` style reacts only to the chevron. The open group also looked uneven: the title sat right on top of "Surface", and each color name was about 3 pt higher than its color well.

Now the whole row opens and closes the group, in both `ThemeSettingsFormRows` and `ThemeSettingsSection`. In the Form rows, the title has a gap below it and the names line up with their wells, also for Panel, Accent and Text.

The click behavior is a small public style, `.disclosureGroupStyle(.fullRow)`, so apps can use it for their own groups. `VERSION` is 0.22.0; README and COOKBOOK mention the style.

## Verification

- New `FullRowDisclosureStyleTests`: clicks on the chevron, the title and the empty end of the row toggle the group; a click on the content does not.
- Clicked the empty end of the real "More colors" row in both settings views, off screen, and looked at the renders. The same click on a group with the automatic style did nothing.
- `Scripts/test_sync.sh` passes and `BobukUIGallery` renders.
- Built with Command Line Tools and the macOS 26.5 SDK, without Xcode. The Swift Testing files ran from a scratch package, and all pass except `swiftUISurfaceMatchesTheAppKitSurface`, which fails the same way on unchanged `main` on this Mac. `PickerSearchFieldTests` did not run, because it needs XCTest.

Created with Claude Opus 5.6 in T3 Code (Claude Code harness).
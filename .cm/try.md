# How to try BobukKit

BobukKit is a Swift library with no app of its own. What a person can see is the gallery: pictures of
the panels, windows and controls, drawn offline from made-up data. What has no window is seen through tests.

## 1. Start and clean up

Needs macOS 14 or later and Swift 6.2. Run everything in the root of the repository.

- `swift run BobukUIGallery "$(mktemp -d "$TMPDIR/gallery.XXXXXX")"` (ran): builds, writes PNG files and
  `control-panel-comparison.txt` into that new folder and ends by itself. It opens no window and reads no settings.
- `swift build --build-tests`, then `.build/debug/BobukUIGallery <folder>` (ran): the same without a second build.
- Clean up: remove the folder that you made. There is no process to stop.

## 2. What to see and do

- Open the PNG files: the picker, the windows with their strip, the control panel in light and dark, at 100% and
  200% text, with Reduce Transparency, Reduce Motion and in gray.
- Homebrew owner of an app and the files of an app (no window):
  `swift test --filter HomebrewDetectionTests` (ran). It works on temporary folders and never runs `brew`.
- The scripts that bring the kit into an app: `bash Scripts/test_sync.sh` (ran), offline, with temporary apps;
  it ends with `SYNC_TESTS_PASSED`.

## 3. What to expect, and limits

- The gallery fails when a picture is missing. On macOS 14 and 15 it has only the standard control panel.
- The material pictures only approximate the material: its live blur exists only on a screen.
- Hotkeys, Keychain items, login items and real Homebrew updates are not tried: tests replace them. They can be
  tried only in an app that uses the kit.
- Never run `release_next.sh`, `release.sh` or `publish.sh` to try something: they publish.

#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/bobukkit-sync-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
# Git never reads the user's config (no signing, no hooks, no credential helpers).
export HOME="$TMP/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$TMP/gitconfig"
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid
unset $(git rev-parse --local-env-vars) GIT_CONFIG_SYSTEM
mkdir -p "$HOME"
printf '[init]\n\tdefaultBranch = main\n[commit]\n\tgpgsign = false\n' > "$GIT_CONFIG_GLOBAL"
APP="$TMP/demo app"
mkdir -p "$APP"
printf '// fixture\n' > "$APP/Package.swift"
"$ROOT/Scripts/sync.sh" "$APP"
"$ROOT/Scripts/sync.sh" --check "$APP"
(cd "$APP/Vendor/BobukKit" && shasum -a 256 -c MANIFEST.sha256 >/dev/null)
mkdir -p "$APP/Vendor/BobukKit/.build"
printf cache > "$APP/Vendor/BobukKit/.build/sentinel"
printf drift >> "$APP/Vendor/BobukKit/Sources/BobukUI/PickerStyle.swift"
if "$ROOT/Scripts/sync.sh" --check "$APP" >/dev/null 2>&1; then echo 'Missed drift' >&2; exit 1; fi
"$ROOT/Scripts/sync.sh" "$APP"
[[ -f "$APP/Vendor/BobukKit/.build/sentinel" ]]
"$ROOT/Scripts/sync.sh" --check "$APP"
rm "$APP/Vendor/BobukKit/.bobukkit-vendor"
if "$ROOT/Scripts/sync.sh" "$APP" >/dev/null 2>&1; then echo 'Overwrote unmarked directory' >&2; exit 1; fi
rm -rf "$APP/Vendor/BobukKit"
ln -s "$TMP" "$APP/Vendor/BobukKit"
if "$ROOT/Scripts/sync.sh" "$APP" >/dev/null 2>&1; then echo 'Followed symlink' >&2; exit 1; fi
# The release kit: copied with a marker, drift and stray files are found, app files are kept.
REL="$TMP/release app"
mkdir -p "$REL/Scripts/release"
printf '// fixture\n' > "$REL/Package.swift"
printf 'APP_NAME=Demo\nBUNDLE_ID=io.bobuk.demo\n' > "$REL/release.env"
printf 'app owned\n' > "$REL/Scripts/check_bundle.swift"
printf 'stale\n' > "$REL/Scripts/release/sync_kit.sh"
printf 'old landing step\n' > "$REL/Scripts/release/landing.sh"
"$ROOT/Scripts/sync.sh" "$REL" >/dev/null
[[ -f "$REL/Scripts/release/.bobukkit-release" && -x "$REL/Scripts/release_next.sh" && -f "$REL/Scripts/release/next.sh" ]]
[[ ! -e "$REL/Scripts/release/sync_kit.sh" ]] || { echo 'Kept a file the kit no longer has' >&2; exit 1; }
[[ ! -e "$REL/Scripts/release/landing.sh" ]] || { echo 'Kept landing.sh' >&2; exit 1; }
[[ -x "$REL/Scripts/release/prepare.sh" ]] || { echo 'prepare.sh is not executable in the app copy' >&2; exit 1; }
[[ "$(cat "$REL/Scripts/check_bundle.swift")" == 'app owned' && -x "$REL/Scripts/package_app.sh" ]] || { echo 'Touched an app file' >&2; exit 1; }
"$ROOT/Scripts/sync.sh" --check "$REL" >/dev/null
printf '# drift\n' >> "$REL/Scripts/release/common.sh"
if "$ROOT/Scripts/sync.sh" --check "$REL" >/dev/null 2>&1; then echo 'Missed release kit drift' >&2; exit 1; fi
"$ROOT/Scripts/sync.sh" "$REL" >/dev/null
printf 'x\n' >> "$REL/Scripts/release.sh"
if "$ROOT/Scripts/sync.sh" --check "$REL" >/dev/null 2>&1; then echo 'Missed entry point drift' >&2; exit 1; fi
# An app copies the kit by itself from a clone (no sibling checkout): Scripts/update_bobukkit.sh.
FRESH="$TMP/fresh app"
mkdir -p "$FRESH"
cp "$REL/Package.swift" "$REL/release.env" "$FRESH/"
"$ROOT/Scripts/sync.sh" "$FRESH" >/dev/null
[[ -x "$FRESH/Scripts/update_bobukkit.sh" ]] || { echo 'No update_bobukkit.sh entry point' >&2; exit 1; }
KIT_COPY="$TMP/kit"
mkdir -p "$KIT_COPY"
(cd "$ROOT" && git ls-files -z --cached --others --exclude-standard | xargs -0 -I{} rsync -aR {} "$KIT_COPY/")
git -C "$KIT_COPY" init --quiet -b main
git -C "$KIT_COPY" add -A
git -C "$KIT_COPY" -c commit.gpgsign=false commit --quiet -m kit
[[ "$(git -C "$KIT_COPY" log -1 --format=%G?)" == N ]] || { echo "Signed the test commit" >&2; exit 1; }
BOBUKKIT_REPO="$KIT_COPY" bash "$FRESH/Scripts/update_bobukkit.sh" --check >/dev/null
printf '# drift\n' >> "$FRESH/Scripts/release/common.sh"
if BOBUKKIT_REPO="$KIT_COPY" bash "$FRESH/Scripts/update_bobukkit.sh" --check >/dev/null 2>&1; then
    echo 'update_bobukkit.sh --check missed drift' >&2; exit 1
fi
BOBUKKIT_REPO="$KIT_COPY" bash "$FRESH/Scripts/update_bobukkit.sh" >/dev/null
# The clone keeps git's file modes: prepare.sh stays executable.
[[ -x "$FRESH/Scripts/release/prepare.sh" ]] || { echo 'prepare.sh lost its mode through update_bobukkit.sh' >&2; exit 1; }
printf 'SYNC_TESTS_PASSED\n'

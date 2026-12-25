#!/usr/bin/env bash
# Copy the canonical kit into consumer apps, or check their copies. The app decides how:
#   - a pinned app takes the Swift package with SwiftPM from https://github.com/bobuk-io/BobukKit.git:
#     its Package.resolved is set to the revision of this clone, the release kit is copied from the
#     same revision, and a marked Vendor/BobukKit of the time before is removed. This clone must be
#     unchanged and at public main (Scripts/update_bobukkit.sh of the app makes a fresh one).
#     --check compares with the app's locked revision, never with this checkout;
#   - a vendor app gets the Swift package as a marked, self-contained snapshot at
#     <app>/Vendor/BobukKit, from this checkout.
# Both get the release kit (ReleaseKit/release and the entry points of ReleaseKit/entry, listed in
# ReleaseKit/release/ENTRIES) in <app>/Scripts/release and <app>/Scripts, for apps with a release.env.
# App facts (release.env, version.env, Info.extra.plist, App.entitlements, homebrew_cask.rb, check_bundle.swift) are
# never touched.
#   Scripts/sync.sh                  sync every consumer in consumers.txt
#   Scripts/sync.sh --check [app...] fail on missing or drifted copies; never write
#   Scripts/sync.sh /path/to/app     an explicit consumer, including a fresh checkout
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
CHECK=false
if [[ ${1:-} == --check ]]; then CHECK=true; shift; fi
KIT="$ROOT/ReleaseKit"
# kit_mode, preflight_release, sync_release and compare_release.
# shellcheck source=../ReleaseKit/release/dependency.sh
source "$KIT/release/dependency.sh"

SNAPSHOT=$(mktemp -d "${TMPDIR:-/tmp}/bobukkit-sync.XXXXXX")
trap 'rm -rf "$SNAPSHOT"' EXIT
make_snapshot() {
    [[ ! -f "$SNAPSHOT/MANIFEST.sha256" ]] || return 0
    for file in Package.swift LICENSE README.md AGENTS.md COOKBOOK.md VERSION; do cp "$ROOT/$file" "$SNAPSHOT/"; done
    for folder in Sources Tests Examples; do cp -R "$ROOT/$folder" "$SNAPSHOT/"; done
    mkdir "$SNAPSHOT/Scripts"
    cp "$ROOT/Scripts/check-vendor.sh" "$SNAPSHOT/Scripts/"
    printf 'Managed snapshot of https://github.com/bobuk-io/BobukKit; edit upstream, then sync.\n' > "$SNAPSHOT/.bobukkit-vendor"
    (cd "$SNAPSHOT" && find . -type f ! -name MANIFEST.sha256 | LC_ALL=C sort | while IFS= read -r file; do shasum -a 256 "$file"; done) > "$SNAPSHOT/MANIFEST.sha256"
}

TARGETS=("$@")
if [[ ${#TARGETS[@]} -eq 0 ]]; then
    while IFS= read -r relative || [[ -n "$relative" ]]; do
        [[ -z "$relative" || "$relative" == \#* ]] && continue
        TARGETS+=("$ROOT/$relative")
    done < "$ROOT/consumers.txt"
fi

status=0
for app in "${TARGETS[@]}"; do
    [[ -d "$app" && -f "$app/Package.swift" ]] || { echo "Not an app package: $app" >&2; exit 1; }
    app=$(cd "$app" && pwd -P)
    mode=$(kit_mode "$app")
    if [[ "$mode" == pinned ]]; then
        if $CHECK; then bash "$KIT/release/dependency.sh" check "$app" || status=1
        else bash "$KIT/release/dependency.sh" sync "$app"; fi
        continue
    fi
    [[ ! -L "$app/Vendor" && ! -L "$app/Vendor/BobukKit" ]] || { echo 'Refusing symlinked vendor directory.' >&2; exit 1; }
    target="$app/Vendor/BobukKit"
    [[ "$target" != "$ROOT" && "$ROOT" != "$target/"* ]] || { echo 'Refusing to overwrite the canonical kit.' >&2; exit 1; }
    make_snapshot
    if $CHECK; then
        diff -qr -x .build -x .swiftpm "$SNAPSHOT" "$target" || { echo "BobukKit drift: $app" >&2; status=1; }
        compare_release "$app" "$KIT" || status=1
    else
        if [[ -d "$target" && ! -f "$target/.bobukkit-vendor" && -n "$(ls -A "$target")" ]]; then
            echo "Refusing unmarked directory: $target" >&2; exit 1
        fi
        preflight_release "$app" "$KIT"
        mkdir -p "$target"
        rsync -a --delete --exclude=.build --exclude=.swiftpm "$SNAPSHOT/" "$target/"
        sync_release "$app" "$KIT"
    fi
    echo "BobukKit $(cat "$ROOT/VERSION"): $app ($($CHECK && echo checked || echo synced))"
done
exit $status

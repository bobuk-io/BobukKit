#!/usr/bin/env bash
# Offline tests of Scripts/sync.sh, Scripts/update_bobukkit.sh, Scripts/check.sh and
# test_spm_consumer.sh. Temporary apps and kit repositories; a git and a swift mock (spm_fixture.sh)
# stand for GitHub and SwiftPM. Every section has its own folder, and they run at the same time.
#   Scripts/test_sync.sh [section...]   vendor, cycle, failures, migration, consumer
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SECTIONS="vendor cycle failures migration consumer"
if [[ "${1:-}" != --section ]]; then
    LOGS=$(mktemp -d "${TMPDIR:-/tmp}/bobukkit-sync-logs.XXXXXX")
    trap 'rm -rf "$LOGS"' EXIT
    RUN=(${@:-$SECTIONS}) PIDS=() STATUS=0
    for section in "${RUN[@]}"; do
        bash "$0" --section "$section" >"$LOGS/$section" 2>&1 & PIDS+=($!)
    done
    for index in "${!RUN[@]}"; do
        if wait "${PIDS[$index]}"; then tail -1 "$LOGS/${RUN[$index]}"
        else echo "--- ${RUN[$index]} failed" >&2; tail -40 "$LOGS/${RUN[$index]}" >&2; STATUS=1; fi
    done
    [[ $STATUS -eq 0 ]] || exit 1
    printf 'SYNC_TESTS_PASSED\n'
    exit
fi
SECTION=$2
TMP=$(mktemp -d "${TMPDIR:-/tmp}/bobukkit-sync-test.XXXXXX")
TMP=$(cd "$TMP" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
CHECKS=0
fail() { echo "FAIL: $*" >&2; cat "$TMP/out" "$TMP/state/calls.log" >&2 2>/dev/null || true; exit 1; }
ok() { CHECKS=$((CHECKS + 1)); }
passes() { "$@" >"$TMP/out" 2>&1 || fail "refused: $*"; ok; }
# refuses <expected text> <command>
refuses() {
    local text=$1; shift
    if "$@" >"$TMP/out" 2>&1; then fail "accepted: $*"; fi
    grep -qE -- "$text" "$TMP/out" || fail "no \"$text\" from: $*"
    ok
}

# --- Pinned apps: public main is the fixture repository $KIT -----------------------------------
pinned_world() {
    # shellcheck source=../ReleaseKit/release/spm_fixture.sh
    source "$ROOT/ReleaseKit/release/spm_fixture.sh"
    STATE="$TMP/state"
    fixture_init "$TMP"
    KIT="$TMP/kit"
    fixture_kit "$KIT"
    A=$(git -C "$KIT" rev-parse HEAD)
    APP="$TMP/an app"
    fixture_app "$APP"
    cp "$ROOT/ReleaseKit/entry/update_bobukkit.sh" "$APP/Scripts/"
    git init -q "$APP"; git -C "$APP" add -A; git -C "$APP" commit -q -m app
}
update() { bash "$APP/Scripts/update_bobukkit.sh" "$@"; }
check() { bash "$APP/Scripts/check.sh" "$@"; }
revision() { bash "$APP/Scripts/release/dependency.sh" revision "$APP"; }
commit() { git -C "$APP" add -A; git -C "$APP" commit -q --allow-empty -m "$1"; }
clean() { [[ -z "$(git -C "$APP" status --porcelain)" ]]; }
others() { jq -c '.pins[] | select(.identity != "bobukkit")' "$APP/Package.resolved"; }
# A commit on the branch old-kit of $KIT like the kits before 0.26.0: no dependency.sh, and a sync.sh
# that vendors every app. Prints the revision; main stays where it is.
kit_without_pins() {
    local work="$TMP/old-kit"
    git clone -q "$KIT" "$work"
    git -C "$work" checkout -q -b old-kit
    git -C "$work" rm -q ReleaseKit/release/dependency.sh
    echo 0.0.0-old > "$work/VERSION"
    cat > "$work/Scripts/sync.sh" <<'OLD'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$STATE/old_sync"
[[ "$1" != --check ]] || exit 0
rm -f "$1/Scripts/release/dependency.sh"
mkdir -p "$1/Vendor/BobukKit"
cp "$(dirname "$0")/../VERSION" "$1/Vendor/BobukKit/"
OLD
    git -C "$work" commit -q -a -m 'old kit'
    git -C "$work" push -q origin old-kit
    git -C "$work" rev-parse HEAD
}
fetches() { grep -c '^fetch git clone --quiet --no-checkout' "$STATE/calls.log" || true; }
# The Swift package, Scripts/release and the entry points are all of the same revision.
all_of() {
    local kit="$TMP/expected"
    rm -rf "$kit"; mkdir "$kit"; git -C "$KIT" archive "$1" ReleaseKit | tar -xf - -C "$kit"
    [[ "$(revision)" == "$1" && "$(git -C "$APP/.build/checkouts/BobukKit" rev-parse HEAD)" == "$1" ]] || fail "the package is not at $1"
    diff -r -x .bobukkit-release -x .bobukkit-files "$kit/ReleaseKit/release" "$APP/Scripts/release" >&2 || fail "Scripts/release is not of $1"
    for entry in "$kit"/ReleaseKit/entry/*; do cmp "$entry" "$APP/Scripts/$(basename "$entry")" || fail "an entry point is not of $1"; done
    ok
}

section_cycle() {
    pinned_world
    local pins B C before
    pins=$(others)
    # Update to A: one fetch of main, without the person's Git configuration.
    passes update
    all_of "$A"
    [[ "$(fetches)" == 1 ]] || fail 'main was not fetched exactly once'
    ! grep '^fetch' "$STATE/calls.log" | grep -v 'config=/dev/null home=/var/empty prompt=0$' || fail 'a fetch read the Git configuration'
    [[ "$(others)" == "$pins" ]] || fail 'the Sparkle pin changed'
    [[ "$(cat "$APP/Scripts/run.sh")" == *'the app runs'* ]] || fail 'touched a script of the app'
    commit 'kit A'
    # Again: no diff.
    passes check
    clean || fail 'a repeated cycle made a diff'
    # main moves to B: the locked checks and --check stay at A, with or without a sibling checkout.
    B=$(fixture_advance "$KIT" B)
    git clone -q "$KIT" "$TMP/BobukKit"
    : > "$STATE/calls.log"
    passes update --check
    ! grep -q '^fetch' "$STATE/calls.log" || fail '--check used the network'
    passes bash "$KIT/Scripts/sync.sh" --check "$APP"
    passes check --locked
    ! grep -q '^fetch' "$STATE/calls.log" || fail 'a locked check of a resolved app used the network'
    grep -q "^test uses $A locked=true" "$STATE/calls.log" || fail 'the locked tests did not use A'
    rm -rf "$APP/.build"
    refuses 'No SwiftPM checkout' update --check
    passes check --locked
    all_of "$A"; clean || fail 'the locked rebuild made a diff'
    # The next cycle takes B; main moves to C while SwiftPM resolves, and nothing of C comes in.
    printf 'source "%s"; [[ -e "%s/moved" ]] || { touch "%s/moved"; fixture_advance "%s" C; }\n' \
        "$ROOT/ReleaseKit/release/spm_fixture.sh" "$TMP" "$TMP" "$KIT" > "$STATE/on_resolve"
    : > "$STATE/calls.log"
    passes check
    [[ -e "$TMP/moved" ]] || fail 'main did not move during the cycle'
    [[ "$(fetches)" == 1 ]] || fail 'the cycle fetched main again'
    rm "$STATE/on_resolve"
    all_of "$B"
    [[ "$(others)" == "$pins" ]] || fail 'the Sparkle pin changed with B'
    [[ "$(git -C "$APP" status --porcelain | cut -c4- | tr '\n' ' ')" == 'Package.resolved Scripts/install.sh Scripts/release/.bobukkit-files Scripts/release/FIXTURE ' ]] \
        || fail "the update to B changed other files: $(git -C "$APP" status --porcelain)"
    commit 'kit B'
    C=$(git -C "$KIT" rev-parse HEAD)
    passes update
    all_of "$C"
    # The first cycle of an app without any lock, while main moves.
    commit 'kit C'
    git -C "$APP" rm -q --cached Package.resolved; rm -rf "$APP/Package.resolved" "$APP/.build"
    printf 'source "%s"; [[ -e "%s/moved2" ]] || { touch "%s/moved2"; fixture_advance "%s" D; }\n' \
        "$ROOT/ReleaseKit/release/spm_fixture.sh" "$TMP" "$TMP" "$KIT" > "$STATE/on_resolve"
    passes update
    [[ -e "$TMP/moved2" ]] || fail 'main did not move during the first cycle'
    all_of "$C"
    [[ ! -e "$STATE/credential_used" ]] || fail 'a credential helper was used'
}

# A failed cycle: no older kit is accepted, and the lock is as it was.
section_failures() {
    pinned_world
    local lock scripts old B
    passes update; commit 'kit A'
    lock=$(shasum "$APP/Package.resolved")
    B=$(fixture_advance "$KIT" B)
    kept() { [[ "$(shasum "$APP/Package.resolved")" == "$lock" ]] && clean || fail "a failed cycle changed the app: $1"; ok; }
    touch "$STATE/network_fail"
    refuses 'Cannot fetch' check; kept fetch
    ! grep -Eq '^swift (build|test)' "$STATE/calls.log" || fail 'checks ran after a failed fetch'
    rm "$STATE/network_fail"; touch "$STATE/resolve_fail"
    refuses 'cannot resolve' check; kept resolve
    ! grep -Eq '^swift (build|test)' "$STATE/calls.log" || fail 'checks ran after a failed resolve'
    rm "$STATE/resolve_fail"; touch "$STATE/resolve_edits_pins"
    refuses 'changed Package.resolved' update; kept 'a changed lock'
    rm "$STATE/resolve_edits_pins"
    # The copy of the release kit fails: the cycle fails, --check says so, and a new cycle repairs it.
    printf '#!/bin/sh\nexit 23\n' > "$FIXTURE_BIN/rsync"; chmod +x "$FIXTURE_BIN/rsync"
    refuses 'Cannot copy the release kit' check
    ! grep -Eq '^swift (build|test)' "$STATE/calls.log" || fail 'checks ran after a failed sync'
    rm "$FIXTURE_BIN/rsync"
    refuses 'differ from the locked' update --check
    touch "$STATE/build_fail"; refuses 'build failed' check; rm "$STATE/build_fail"
    touch "$STATE/test_fail"; refuses 'test failed' check; rm "$STATE/test_fail"
    passes check; all_of "$B"; commit 'kit B'
    # The first pin moves another package: refused, and the old lock is back.
    lock_edit() { jq "$1" "$APP/Package.resolved" > "$TMP/lock" && cp "$TMP/lock" "$APP/Package.resolved"; }
    lock_edit 'del(.pins[] | select(.identity == "bobukkit"))'; commit 'no pin'
    lock=$(shasum "$APP/Package.resolved")
    touch "$STATE/resolve_edits_pins"
    refuses 'would change other pins|changed Package.resolved' update; kept 'another pin'
    rm "$STATE/resolve_edits_pins"; passes update; commit 'pinned again'
    # Public main went back to A, or was rewritten.
    git -C "$KIT" reset -q --hard "$A"
    lock=$(shasum "$APP/Package.resolved")
    refuses 'refusing an older or rewritten kit' update; kept 'an older main'
    git -C "$KIT" reset -q --hard "$B"
    # Another repository or ref, a dirty or old checkout of the kit.
    # They are refused before any fetch, so no sync.sh of an older kit runs.
    local before_sync old_kit
    before_sync=$(git -C "$KIT" rev-parse HEAD) old_kit=$(kit_without_pins)
    : > "$STATE/calls.log"
    for ref in "$old_kit" old-kit "$A" main; do
        refuses 'pinned app follows only public main' update "$ref"; kept "the ref $ref"
    done
    for repo in "$KIT" "$FIXTURE_URL"; do
        BOBUKKIT_REPO="$repo" refuses 'takes the kit only from https://github.com/bobuk-io/BobukKit.git; nothing' update; kept "BOBUKKIT_REPO=$repo"
        BOBUKKIT_REPO="$repo" refuses 'takes the kit only from' check; kept "a cycle with BOBUKKIT_REPO=$repo"
    done
    refuses 'compared with Package.resolved' update --check main
    [[ ! -s "$STATE/calls.log" ]] || fail 'a refused update used git or swift'
    # Without a working dependency.sh the mode is unknown: still no older kit, and a plain update repairs it.
    local dependency="$APP/Scripts/release/dependency.sh" damage
    for damage in 'rm "$dependency"' 'echo "<<<<<<< ours" > "$dependency"' ': > "$dependency"'; do
        damaged() { git -C "$APP" checkout -q Scripts/release/dependency.sh; kept "$1 after: $damage"; eval "$damage"; }
        eval "$damage"
        refuses 'is an older kit' update "$old_kit"; damaged 'an old ref'
        BOBUKKIT_REPO="$KIT" refuses 'is an older kit' update old-kit; damaged 'an old ref of another repository'
        BOBUKKIT_REPO="$KIT" refuses 'takes the kit only from' update; damaged 'another repository'
        refuses 'follows only main' update "$A"; damaged 'another ref'
        git -C "$KIT" reset -q --hard "$old_kit"
        refuses 'main of .* is an older kit' check; damaged 'an old main'
        git -C "$KIT" reset -q --hard "$before_sync"
        passes update; kept "the repair after: $damage"
    done
    [[ ! -e "$STATE/old_sync" ]] || fail 'ran sync.sh of an older kit'
    git -C "$KIT" reset -q --hard "$old_kit"
    refuses 'main of .* is an older kit' check; kept 'public main without the pinned mode'
    git -C "$KIT" reset -q --hard "$before_sync"
    git clone -q "$FIXTURE_URL" "$TMP/sibling"
    passes bash "$TMP/sibling/Scripts/sync.sh" "$APP"; kept 'a sibling at main'
    echo x > "$TMP/sibling/new.txt"
    refuses 'clone of the kit has local changes' bash "$TMP/sibling/Scripts/sync.sh" "$APP"; rm "$TMP/sibling/new.txt"
    fixture_advance "$KIT" C >/dev/null
    refuses 'public main at' bash "$TMP/sibling/Scripts/sync.sh" "$APP"; kept 'an old sibling'
    # The effective checkout: edit mode, another revision, another origin, a link, a hidden change.
    local checkout="$APP/.build/checkouts/BobukKit" state="$APP/.build/workspace-state.json"
    chmod -R u+w "$checkout"
    broken_checkout() { # expected text, commands; put back afterwards
        rm -rf "$TMP/build"; cp -R "$APP/.build" "$TMP/build"
        (cd "$APP" && eval "$2"); refuses "$1" update --check
        rm -rf "$APP/.build" "$APP/Packages" "$APP/.swiftpm"; mv "$TMP/build" "$APP/.build"
    }
    broken_checkout 'edit mode' "jq '.object.dependencies[0].state = {name:\"edited\",path:null}' '$state' > '$TMP/s' && cp '$TMP/s' '$state'"
    broken_checkout 'swift package edit' 'mkdir -p Packages/BobukKit'
    broken_checkout 'not at the locked' "git -C '$checkout' checkout -q --detach '$A'"
    broken_checkout 'came from https://example.invalid' "git -C .build/repositories/BobukKit-fixture remote set-url origin https://example.invalid/x.git"
    broken_checkout 'symbolic link' "mv '$checkout' '$TMP/moved-checkout'; ln -s '$TMP/moved-checkout' '$checkout'"
    broken_checkout 'local changes' "echo x >> '$checkout/VERSION'; git -C '$checkout' update-index --assume-unchanged VERSION"
    broken_checkout 'local changes' "echo x > '$checkout/note.log'; echo note.log >> '$checkout/.git/info/exclude'"
    broken_checkout 'not on branch main' "git -C .build/repositories/BobukKit-fixture update-ref refs/heads/main '$A'"
    broken_checkout 'mirror replaces' "mkdir -p .swiftpm/configuration; echo '{\"object\":[{\"mirror\":\"https://example.invalid/BobukKit.git\",\"original\":\"$FIXTURE_URL\"}],\"version\":1}' > .swiftpm/configuration/mirrors.json"
    echo '{"object":[{"mirror":"https://example.invalid/BobukKit.git","original":"'"$FIXTURE_URL"'"}],"version":1}' > "$TMP/mirrors.json"
    SWIFTPM_MIRROR_CONFIG="$TMP/mirrors.json" refuses 'mirror replaces' update --locked
    passes update --check; kept 'the read-only checks'
}

section_migration() {
    pinned_world
    # An app that still has the snapshot, made by the updater of kit 0.25.0; the updater runs while
    # the new kit replaces it.
    sed -i.bak 's@\.package(url: "https://github.com/bobuk-io/BobukKit.git", branch: "main")@.package(path: "Vendor/BobukKit")@' "$APP/Package.swift"
    rm "$APP/Package.swift.bak"
    old_updater > "$APP/Scripts/update_bobukkit.sh"
    mkdir "$APP/Scripts/release"
    printf 'Managed copy of BobukKit/ReleaseKit/release; edit upstream, then run BobukKit/Scripts/sync.sh.\n' > "$APP/Scripts/release/.bobukkit-release"
    commit 'vendor app'
    passes update
    [[ -f "$APP/Vendor/BobukKit/.bobukkit-vendor" && "$(cat "$APP/Vendor/BobukKit/VERSION")" == 0.0.0-A ]] || fail 'no snapshot'
    cmp "$APP/Scripts/update_bobukkit.sh" "$ROOT/ReleaseKit/entry/update_bobukkit.sh" || fail 'the old updater was not replaced'
    [[ "$(jq '.pins | length' "$APP/Package.resolved")" == 1 ]] || fail 'the lock of a vendor app changed'
    commit 'vendor app, kit A'
    # The new scripts still serve the vendor app.
    passes update --check
    passes update --locked
    passes check --locked
    grep -q '^swift test --no-parallel$' "$STATE/calls.log" || fail 'a vendor app was tested with the locked flag'
    fixture_advance "$KIT" B >/dev/null
    refuses 'BobukKit drift' update --check
    passes update; [[ "$(cat "$APP/Vendor/BobukKit/VERSION")" == 0.0.0-B ]] || fail 'the vendor app did not get B'
    passes update "$A"; [[ "$(cat "$APP/Vendor/BobukKit/VERSION")" == 0.0.0-A ]] || fail 'the vendor app did not get the ref A'
    BOBUKKIT_REPO="$KIT" passes update
    commit 'vendor app, kit B'
    # A vendor app may still go back to a kit without pinned mode, but only by its ref and only when
    # dependency.sh says that it is a vendor app.
    local old_kit; old_kit=$(kit_without_pins)
    passes update "$old_kit"
    [[ "$(cat "$APP/Vendor/BobukKit/VERSION")" == 0.0.0-old ]] || fail 'the vendor app did not get the older ref'
    git -C "$APP" reset -q --hard; rm "$STATE/old_sync" "$APP/Scripts/release/dependency.sh"
    refuses 'is an older kit' update "$old_kit"
    [[ ! -e "$STATE/old_sync" ]] || fail 'ran sync.sh of an older kit for an unknown app'
    git -C "$APP" reset -q --hard; clean || fail 'the older ref left files'
    # The manifest changes to the public package: the snapshot goes, but only the kit's snapshot.
    sed -i.bak 's@\.package(path: "Vendor/BobukKit")@.package(url: "https://github.com/bobuk-io/BobukKit.git", branch: "main")@' "$APP/Package.swift"
    rm "$APP/Package.swift.bak"; commit 'pinned manifest'
    kept() { clean && [[ -f "$APP/Vendor/BobukKit/VERSION" ]] || fail "a refused migration changed the app: $1"; ok; }
    echo mine > "$APP/Vendor/BobukKit/mine.txt"
    refuses 'not of the kit.s snapshot' update; rm "$APP/Vendor/BobukKit/mine.txt"; kept 'a file of the app'
    echo '// mine' >> "$APP/Vendor/BobukKit/Package.swift"
    refuses 'Package.swift: FAILED' update; git -C "$APP" checkout -q Vendor; kept 'a changed file'
    mv "$APP/Vendor/BobukKit/.bobukkit-vendor" "$TMP/marker"
    refuses 'Refusing unmarked directory' update; mv "$TMP/marker" "$APP/Vendor/BobukKit/.bobukkit-vendor"; kept 'no marker'
    mv "$APP/Vendor/BobukKit" "$TMP/elsewhere"; ln -s "$TMP/elsewhere" "$APP/Vendor/BobukKit"
    refuses 'Refusing symlinked vendor' update
    [[ -f "$TMP/elsewhere/VERSION" ]] || fail 'followed the link'
    rm "$APP/Vendor/BobukKit"; mv "$TMP/elsewhere" "$APP/Vendor/BobukKit"; kept 'a link'
    refuses 'missing|Package.resolved' update --check
    echo own > "$APP/Vendor/notes.txt"
    mkdir "$APP/Vendor/BobukKit/.build"; echo cache > "$APP/Vendor/BobukKit/.build/x"
    passes update
    [[ ! -e "$APP/Vendor/BobukKit" && "$(cat "$APP/Vendor/notes.txt")" == own ]] || fail 'the migration did not remove exactly the snapshot'
    all_of "$(git -C "$KIT" rev-parse HEAD)"
    rm "$APP/Vendor/notes.txt"; commit 'migrated'
    mkdir -p "$APP/Vendor/BobukKit"
    refuses 'Vendor/BobukKit is left over' update --check
    passes update; [[ ! -e "$APP/Vendor" ]] || fail 'left an empty Vendor'
    # A pinned app never goes back to a snapshot by accident.
    sed -i.bak 's@\.package(url: "https://github.com/bobuk-io/BobukKit.git", branch: "main")@.package(path: "Vendor/BobukKit")@' "$APP/Package.swift"
    rm "$APP/Package.swift.bak"
    refuses 'local path|cannot read' update
    [[ ! -e "$APP/Vendor" ]] || fail 'vendored a pinned app'
    git -C "$APP" checkout -q Package.swift
    # The manifest was changed first and the updater of 0.25.0 is still there: it migrates too.
    old_updater > "$APP/Scripts/update_bobukkit.sh"
    passes update
    cmp "$APP/Scripts/update_bobukkit.sh" "$ROOT/ReleaseKit/entry/update_bobukkit.sh" || fail 'the old updater stayed'

    # The inventory: an entry point leaves the kit, another one is new.
    commit 'before the inventory'
    sed -i.bak -e 's/^managed publish.sh/obsolete publish.sh/' -e 's/^managed install.sh/managed install.sh\nmanaged run2.sh/' "$KIT/ReleaseKit/release/ENTRIES"
    rm "$KIT/ReleaseKit/release/ENTRIES.bak" "$KIT/ReleaseKit/entry/publish.sh"
    printf '#!/bin/sh\necho kit\n' > "$KIT/ReleaseKit/entry/run2.sh"; chmod +x "$KIT/ReleaseKit/entry/run2.sh"
    fixture_advance "$KIT" E >/dev/null
    echo mine > "$APP/Scripts/run2.sh"
    refuses 'Scripts/run2.sh of an app belongs|belongs to the app' update
    [[ "$(cat "$APP/Scripts/run2.sh")" == mine ]] || fail 'overwrote a script of the app'
    rm "$APP/Scripts/run2.sh"; echo '# mine' >> "$APP/Scripts/publish.sh"
    refuses 'no longer an entry point of the kit but has local changes' update
    git -C "$APP" checkout -q Scripts/publish.sh; clean || fail 'a refused inventory changed the app'
    passes update
    [[ ! -e "$APP/Scripts/publish.sh" && -x "$APP/Scripts/run2.sh" && -f "$APP/Scripts/run.sh" ]] || fail 'the inventory was not applied'
    echo old > "$APP/Scripts/publish.sh"
    refuses 'publish.sh is an obsolete entry point' update --check; rm "$APP/Scripts/publish.sh"
    chmod -x "$APP/Scripts/check.sh"
    refuses 'Scripts/check.sh differs' update --check; chmod +x "$APP/Scripts/check.sh"
    mv "$APP/Scripts/check.sh" "$TMP/check"; ln -s "$TMP/check" "$APP/Scripts/check.sh"
    refuses 'Scripts/check.sh differs' update --check
    refuses 'Refusing symlinked Scripts/check.sh' update
    rm "$APP/Scripts/check.sh"; passes update
    printf 'managed ghost.sh\n' >> "$KIT/ReleaseKit/release/ENTRIES"; fixture_advance "$KIT" F >/dev/null
    refuses 'ENTRIES does not list the files' update
}

# The updater of kit 0.25.0, as every app has it before its migration.
old_updater() {
    cat <<'OLD'
#!/usr/bin/env bash
# Copy BobukKit into this app from a fresh clone of the kit, so no sibling checkout is needed:
# Vendor/BobukKit and, for an app with release.env, Scripts/release and the entry points.
#   Scripts/update_bobukkit.sh [ref]          copy the kit at ref (default main), then check
#   Scripts/update_bobukkit.sh --check [ref]  only check the copies against the kit at ref
# BOBUKKIT_REPO is the kit to clone (default https://github.com/bobuk-io/BobukKit.git); a
# local checkout works too.
set -euo pipefail
APP=$(cd "$(dirname "$0")/.." && pwd -P)
CHECK=false
if [[ ${1:-} == --check ]]; then CHECK=true; shift; fi
[[ $# -le 1 ]] || { echo 'Usage: Scripts/update_bobukkit.sh [--check] [ref]' >&2; exit 2; }
REF=${1:-main}
REPO=${BOBUKKIT_REPO:-https://github.com/bobuk-io/BobukKit.git}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/bobukkit-update.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
git clone --quiet --no-checkout "$REPO" "$TMP/BobukKit"
git -C "$TMP/BobukKit" -c advice.detachedHead=false checkout --quiet "$REF" 2>/dev/null \
    || git -C "$TMP/BobukKit" -c advice.detachedHead=false checkout --quiet "origin/$REF"
$CHECK || bash "$TMP/BobukKit/Scripts/sync.sh" "$APP"
bash "$TMP/BobukKit/Scripts/sync.sh" --check "$APP"
OLD
}

# test_spm_consumer.sh: a good app passes; each broken contract fails with its reason.
section_consumer() {
    # consumers.txt names the six apps that take this kit, each once. Only the list is read, no app.
    local apps=(../ting ../lowkey ../splash-fihish ../HAScS ../groundwork ../Ahti) list="$TMP/consumers.txt" app
    six_consumers() { # list file
        diff <(printf '%s\n' "${apps[@]}" | sort) <(sed -E 's/^[[:space:]]+|[[:space:]]+$//g; /^(#|$)/d' "$1" | sort) ||
            { echo "$1 is not the list of the six apps"; return 1; }
    }
    passes six_consumers "$ROOT/consumers.txt"
    for app in "${apps[@]}"; do
        grep -vxF -- "$app" "$ROOT/consumers.txt" > "$list" || true
        refuses "^< $app\$" six_consumers "$list"
        { cat "$ROOT/consumers.txt"; echo "$app"; } > "$list"
        refuses "^> $app\$" six_consumers "$list"
    done
    { cat "$ROOT/consumers.txt"; echo ../another; } > "$list"
    refuses '^> \.\./another$' six_consumers "$list"
    pinned_world
    echo license > "$APP/LICENSE"; echo notices > "$APP/THIRD_PARTY_NOTICES.md"
    passes update; commit 'kit A'
    local good="$APP" pids=() pid
    consumer() { bash "$ROOT/ReleaseKit/release/test_spm_consumer.sh" "$1"; }
    passes consumer "$good"
    grep -q '^BobukKit .*checked)$' "$TMP/out" || fail 'did not compare with the checkout'
    clean || fail 'the contract test changed the app'
    # Without the checkout it still finds a changed copy, and says what it did not compare.
    broken_app() { # name, expected text, commands
        (
            TMP="$TMP/broken-$1"; mkdir "$TMP"
            cp -R "$good" "$TMP/app"; rm -rf "$TMP/app/.build"
            (cd "$TMP/app" && eval "$3")
            refuses "$2" consumer "$TMP/app"
        ) & pids+=($!)
    }
    list='source Scripts/release/dependency.sh; managed_hashes "$PWD/Scripts/release" "$PWD/Scripts" > "$TMP/list"; cp "$TMP/list" Scripts/release/.bobukkit-files'
    broken_app vendor 'still takes Vendor|local path|cannot read' 'sed -i.bak "s@url: \"[^\"]*BobukKit.git\", branch: \"main\"@path: \"Vendor/BobukKit\"@" Package.swift'
    broken_app lock 'malformed' 'echo "\"identity\": \"bobukkit\"" > Package.resolved'
    broken_app script 'managed files were changed.*doctor\.sh' 'echo "# x" >> Scripts/release/doctor.sh'
    broken_app entry 'Scripts/check.sh is missing' 'rm Scripts/check.sh'
    broken_app reference 'release.env still uses' 'echo "EXTRA_TESTS=\"bash Vendor/BobukKit/Scripts/check-vendor.sh\"" >> release.env'
    # Changed commands with a matching list of files: only the run with the mocks finds them.
    broken_app unlocked 'did not build and test the locked' "sed -i.bak 's/flags=(--force-resolved-versions)/flags=()/' Scripts/check.sh; rm Scripts/check.sh.bak; $list"
    broken_app newcycle 'fetched main|changed a file|did not build' "sed -i.bak 's@bash Scripts/update_bobukkit.sh --locked@bash Scripts/update_bobukkit.sh@' Scripts/check.sh; rm Scripts/check.sh.bak; $list"
    broken_app nocycle 'fetched main 0 times' "sed -i.bak '/bash Scripts\/update_bobukkit.sh\$/d' Scripts/check.sh; rm Scripts/check.sh.bak; $list"
    for pid in "${pids[@]}"; do wait "$pid" || fail 'test_spm_consumer.sh accepted a broken app'; ok; done
}

section_vendor() {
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
    CHECKS=all
}
"section_$SECTION"
printf '%s: %s checks passed\n' "$SECTION" "$CHECKS"

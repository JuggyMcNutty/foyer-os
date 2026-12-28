#!/bin/sh
# Regression test for scripts/newest-apk.sh, with which make-image.sh (in its
# sandbox) and provision.sh (on the target) choose the package files to
# install:
#   1. of several builds of a package the newest is taken, in apk's order of
#      versions: by version, then by release number (r24 after r9, 3.0.10
#      after 3.0.9), and a release after its pre-releases (2.1.0 after
#      2.1.0_rc1 after 2.1.0_pre2)
#   2. a package's files are not taken for a package whose name they start
#      with (foyer-session for foyer, foyer-sdl3_image-dev for foyer-sdl3_image)
#   3. a package without a file is an error; one named after --optional is
#      left out, and the others are still named
#   4. two builds that apk cannot put in order are an error, not a guess
#   5. with one build of each package, as in a fresh checkout, the files and
#      their order are those the file patterns of the two scripts gave before
#      (less Red's, which left the set on 2026-12-27: a build of it that is
#      still in the directory is not taken)
#   6. the text of make-image.sh and provision.sh: apk gets the files that
#      newest-apk.sh names, and no file pattern
# Needs apk, as newest-apk.sh does (scripts/test.sh runs the tests where it
# is). No device and no network needed.
#   sh tests/newest-apks.sh
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT

fail=0
ok() { echo "ok    $1"; }
bad() { echo "FAIL  $1"; fail=1; }
is() {       # NAME GOT EXPECTED
    if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: got '$2', expected '$3'"; fi
}

N=$ROOT/scripts/newest-apk.sh
# shellcheck disable=SC2034  # read by lib-profile.sh
REPO=$ROOT
# shellcheck disable=SC1090,SC1091
. "$ROOT/scripts/lib-profile.sh"

files() {    # DIR NAME... -> empty files DIR/NAME.apk, and an index as abuild leaves one
    d=$1; shift
    mkdir -p "$d"
    for f in "$@"; do : > "$d/$f.apk"; done
    : > "$d/APKINDEX.tar.gz"
}
# the names newest-apk.sh gives (without the directory) on one line, then its
# exit status; what it wrote to stderr is in $T/err
newest() {   # DIR ARG...
    out=$(sh "$N" "$@" 2> "$T/err"); rc=$?
    [ -z "$out" ] || printf '%s\n' "$out" | sed 's|.*/||' | tr '\n' ' '
    echo "rc=$rc"
}

if ! command -v apk >/dev/null 2>&1; then
    echo "skip  newest-apk.sh: no apk here to put versions in order (scripts/test.sh runs the tests where it is)"
else
    files "$T/apks" foyer-3.0.0-r9 foyer-3.0.0-r10 foyer-3.0.0-r16 foyer-2.9.9-r40 \
        foyer-session-3.0.0-r0 foyer-session-3.0.0-r9 foyer-session-3.0.0-r23 foyer-session-3.0.0-r24 \
        foyer-sdl3_image-3.2.4-r0 foyer-sdl3_image-dev-3.2.4-r1 \
        foyer-update-3.0.9-r30 foyer-update-3.0.10-r2 \
        foyer-jellyfin-desktop-2.1.0_pre1-r9 foyer-jellyfin-desktop-2.1.0_pre2-r3 \
        foyer-jellyfin-desktop-2.1.0_rc1-r0 foyer-jellyfin-desktop-2.1.0-r0

    is "the newest release of a package (r24 after r9)" \
        "$(newest "$T/apks" foyer-session)" "foyer-session-3.0.0-r24.apk rc=0"
    is "the version counts before the release (3.0.0-r16 after 2.9.9-r40)" \
        "$(newest "$T/apks" foyer)" "foyer-3.0.0-r16.apk rc=0"
    is "version parts are numbers (3.0.10 after 3.0.9)" \
        "$(newest "$T/apks" foyer-update)" "foyer-update-3.0.10-r2.apk rc=0"
    is "a release comes after its pre-releases (2.1.0-r0 after 2.1.0_rc1-r0 and 2.1.0_pre2-r3)" \
        "$(newest "$T/apks" foyer-jellyfin-desktop)" "foyer-jellyfin-desktop-2.1.0-r0.apk rc=0"
    files "$T/pre" foyer-jellyfin-desktop-2.1.0_pre1-r9 foyer-jellyfin-desktop-2.1.0_pre2-r3 foyer-jellyfin-desktop-2.1.0_rc1-r0
    is "of the pre-releases the last one (_rc1 after _pre2 after _pre1)" \
        "$(newest "$T/pre" foyer-jellyfin-desktop)" "foyer-jellyfin-desktop-2.1.0_rc1-r0.apk rc=0"
    is "foyer-sdl3_image-dev is not taken for foyer-sdl3_image" \
        "$(newest "$T/apks" foyer-sdl3_image)" "foyer-sdl3_image-3.2.4-r0.apk rc=0"
    is "the path of the file in the directory is given, as apk takes it" \
        "$(sh "$N" "$T/apks" foyer-session 2>&1)" "$T/apks/foyer-session-3.0.0-r24.apk"

    # FOYER_PKGS is what the two scripts ask for. Its last part, after
    # --optional, names packages that are taken only where they were built:
    # foyer-absent, put behind it here, has no file
    # shellcheck disable=SC2086,SC2154  # FOYER_PKGS comes from lib-profile.sh
    is "one file per package, in the order asked; an optional package without a file is left out" \
        "$(newest "$T/apks" $FOYER_PKGS foyer-absent)" \
        "foyer-sdl3_image-3.2.4-r0.apk foyer-3.0.0-r16.apk foyer-session-3.0.0-r24.apk foyer-update-3.0.10-r2.apk foyer-jellyfin-desktop-2.1.0-r0.apk rc=0"
    got=$(newest "$T/apks" foyer foyer-absent foyer-session)
    is "a package without a file is an error that names it" \
        "${got##* } $(grep -c "no foyer-absent APK in $T/apks" "$T/err")" "rc=1 1"
    # Red (foyer-red) was the YouTube client until 2026-12-27: no image and no
    # provisioned box gets it any more
    is "the packages asked for do not include Red" "$(echo " $FOYER_PKGS " | grep -c ' foyer-red ')" "0"
    mkdir "$T/empty"
    is "an empty directory: nothing for optional packages" "$(newest "$T/empty" --optional foyer foyer-session)" "rc=0"
    is "an empty directory: an error for a package that is needed" \
        "$(newest "$T/empty" foyer) $(grep -c "no foyer APK in $T/empty" "$T/err")" "rc=1 1"
    # a call that names no package is a mistake, not a request for nothing
    is "no package named: a usage error" "$(newest "$T/empty") $(grep -c '^usage: ' "$T/err")" "rc=2 1"
    is "--optional with no package after it: a usage error" "$(newest "$T/empty" --optional) $(grep -c '^usage: ' "$T/err")" "rc=2 1"

    # a file whose name gives no version that apk knows: next to a real build
    # of the package nothing says which is newer
    files "$T/odd" foyer-3.0.0-r1 foyer-3rd-party-1.0-r0
    is "two builds that apk cannot put in order are an error, not a guess" \
        "$(newest "$T/odd" foyer) $(grep -c "apk cannot tell which build of foyer is newer" "$T/err")" "rc=1 1"

    # One build of each package, as a fresh checkout has them after
    # build-apks.sh (CI): the scripts named the files by these patterns before.
    for d in one four; do
        files "$T/$d" foyer-sdl3_image-3.4.8-r0 foyer-sdl3_image-dev-3.4.8-r0 foyer-3.0.0-r16 \
            foyer-session-3.0.0-r24 foyer-update-3.0.0-r1 foyer-vacuumtube-2.1.1-r1
    done
    # foyer-red: out/apks keeps what was built while Red was in the set. That
    # file is no longer asked for, so it is not among the ones to install.
    files "$T/one" foyer-red-10.4.0-r0 foyer-jellyfin-desktop-2.1.0_pre2-r3
    for d in one four; do
        S=$T/$d
        # shellcheck disable=SC2046,SC2012,SC2086
        before=$(echo "$S"/foyer-sdl3_image-[0-9]*.apk "$S"/foyer-[0-9]*.apk "$S"/foyer-session-*.apk "$S"/foyer-update-*.apk \
            $(ls "$S"/foyer-jellyfin-desktop-*.apk 2>/dev/null))
        # shellcheck disable=SC2086
        is "one build of each package ($(echo $before | wc -w) files): the same files, in the same order, as the patterns gave" \
            "$(sh "$N" "$S" $FOYER_PKGS 2>&1 | tr '\n' ' ')" "$before "
    done
    # shellcheck disable=SC2086
    is "a Red package left in the directory by an earlier build is not taken" \
        "$(sh "$N" "$T/one" $FOYER_PKGS 2>&1 | grep -c 'foyer-red')" "0"
fi

# The two users, by their text: the package files go to apk as newest-apk.sh
# names them, and no pattern that takes every build of a package (PKG-*.apk,
# *.apk) is handed to apk. A statement can run over several lines, each but
# the last ending in a backslash (make-image.sh had its patterns on the lines
# after `apk_root add ... \`): these are joined before the search.
M=$ROOT/scripts/make-image.sh
P=$ROOT/scripts/provision.sh
joined() { sed -e ':a' -e '/\\$/{' -e 'N' -e 's/\\\n//' -e 'ba' -e '}' "$@"; }
# shellcheck disable=SC2016  # the patterns are the scripts' text, not to be expanded
{
    is "make-image.sh: its sandbox gets the package list and hands apk the files newest-apk.sh names" \
        "$(grep -c 'FOYER_PKGS="$FOYER_PKGS"' "$M") $(grep -c '^FILES=$(sh /work/scripts/newest-apk.sh "$APKS" $FOYER_PKGS)$' "$M") $(grep -c '^apk_root add --allow-untrusted --force-non-repository $FILES$' "$M")" \
        "1 1 1"
    is "provision.sh: newest-apk.sh and the package list go to the target, which hands apk the files it names" \
        "$(grep -c '"$HERE/newest-apk.sh" "$HOST:$STAGE/"$' "$P") $(grep -c 'for v in STAGE PKGS FOYER_PKGS ' "$P") $(grep -c '^    FILES=$(sh "$STAGE/newest-apk.sh" "$STAGE" $FOYER_PKGS)$' "$P") $(grep -c '^    apk add -q --allow-untrusted --upgrade $FILES$' "$P")" \
        "1 1 1 1"
    is "neither script hands apk a file pattern" \
        "$(joined "$M" "$P" | grep 'apk.* add .*\*' | grep -c '\.apk')" "0"
}

[ $fail = 0 ] && echo "PASS" || echo "FAILED"
exit $fail

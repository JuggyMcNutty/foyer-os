#!/bin/sh
# Regression test for stage_dir in scripts/provision.sh: the staging
# directory on the target. Its name comes back from the target over ssh and
# goes into the commands that copy the packages there and remove it at the
# end, as root.
#   1. the command it sends, run here: it makes a new directory with
#      mktemp -d, readable for all (755: apt reads the .debs as _apt), and
#      stage_dir takes its name; another /tmp/foyer-provision.* entry stays
#      as it was (no cleanup by pattern: anyone can make such entries)
#   2. an answer is taken only in mktemp's own shape, /tmp/foyer-provision.
#      and six letters or digits. Anything else stops the run with "no
#      staging directory": a second line (a shell startup file on the target
#      that prints), a line before the name, another path, "..", a blank, a
#      slash or a semicolon among the six, five or seven characters, no answer
# Runs stage_dir from its text in provision.sh with a stand-in ssh: nothing
# is sent anywhere.
#   sh tests/provision-stage.sh
# shellcheck disable=SC2015  # `test && ok || bad`: ok cannot fail, so this is if-else
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OTHER=""; MADE=""
# at the end: only the two directories this test made or saw made, by name
# shellcheck disable=SC2329  # run by the trap
cleanup() { for d in "$OTHER" "$MADE"; do if [ -n "$d" ]; then rm -rf "$d"; fi; done; }
trap cleanup EXIT

fail=0
ok() { echo "ok    $1"; }
bad() { echo "FAIL  $1"; fail=1; }

FN=$(sed -n '/^stage_dir() {/,/^}/p' "$ROOT/scripts/provision.sh")
case "$FN" in
*mktemp*) eval "$FN" ;;
*) echo "FAIL  setup: no stage_dir() with mktemp in scripts/provision.sh"; exit 1 ;;
esac
# shellcheck disable=SC2034  # read by stage_dir, from provision.sh
HOST=box

# The stand-in ssh: runs the command (its last argument) here when RUN=1,
# prints $ANSWER otherwise
RUN=0; ANSWER=""
# shellcheck disable=SC2329  # called by stage_dir
ssh() {
    for a in "$@"; do cmd=$a; done
    if [ "$RUN" = 1 ]; then sh -c "$cmd"; else printf '%s' "$ANSWER"; fi
}
stage() {    # -> $out (STAGE=... or the error), $rc
    out=$( (stage_dir && echo "STAGE=$STAGE") 2>&1 ); rc=$?
}

# 1. The command, run here, next to an entry of the same name pattern (a
# leftover of an earlier run, or one that another user made)
OTHER=$(mktemp -d /tmp/foyer-provision.XXXXXX) || exit 1
: > "$OTHER/keep"
RUN=1; stage; RUN=0
case "$out" in
STAGE=/tmp/foyer-provision.[A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9]) MADE=${out#STAGE=} ;;
esac
[ "$rc" = 0 ] && [ -n "$MADE" ] && [ -d "$MADE" ] && [ "$MADE" != "$OTHER" ] \
    && ok "stage_dir: the command makes a new directory on the target, and its name is taken" \
    || bad "stage_dir with the command run here: exit $rc, printed '$out'"
mode=$(stat -c %a "${MADE:-/nonexistent}" 2>/dev/null)
[ "$mode" = 755 ] && ok "stage_dir: the directory is readable for all (755)" \
    || bad "stage_dir: the directory's mode is '$mode', not 755"
[ -e "$OTHER/keep" ] && ok "stage_dir: another /tmp/foyer-provision.* entry stays as it was" \
    || bad "stage_dir removed another /tmp/foyer-provision.* entry"

# 2. Answers the target could give: only mktemp's own shape is taken
nl='
'
ANSWER="/tmp/foyer-provision.AbC123$nl"; stage
[ "$rc $out" = "0 STAGE=/tmp/foyer-provision.AbC123" ] && ok "stage_dir takes an answer in mktemp's shape" \
    || bad "stage_dir with an answer in mktemp's shape: exit $rc, printed '$out'"
refused() {    # LABEL ANSWER
    ANSWER=$2; stage
    case "$rc $out" in
    "1 no staging directory on box: "*) ok "stage_dir refuses $1" ;;
    *) bad "stage_dir takes $1: exit $rc, printed '$out'" ;;
    esac
}
refused "a second line" "/tmp/foyer-provision.AbC123${nl}Welcome to the box$nl"
refused "a line before the name" "Welcome to the box$nl/tmp/foyer-provision.AbC123$nl"
refused "another path" "/etc$nl"
refused "a path with .." "/tmp/foyer-provision./../../etc$nl"
refused "a blank among the six" "/tmp/foyer-provision.AbC 12$nl"
refused "a slash among the six" "/tmp/foyer-provision.AbC12/$nl"
refused "a semicolon among the six" "/tmp/foyer-provision.AbC12;$nl"
refused "five characters" "/tmp/foyer-provision.AbC12$nl"
refused "seven characters" "/tmp/foyer-provision.AbC1234$nl"
refused "no answer" ""
exit "$fail"

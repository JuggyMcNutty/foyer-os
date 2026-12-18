#!/bin/sh
# test.sh — run the regression tests (tests/*.sh) in the target userland: the
# pinned Alpine sandbox of alpine-env.sh with busybox ash, mpv and LuaJIT, as on
# the box. The host's bash, Lua and missing mpv prove little.
#
#   scripts/test.sh
#
# The sandbox root is .cache/alpine-test, apart from the build root; packages
# the tests need are added when missing. Prints each test's output and ends with
# "ALL PASS" (exit 0) or "FAILED: <test names>" (exit 1). In this sandbox no
# test has a reason to skip a case: a test that passes but printed a line
# starting with "skip" counts as failed and is named "<test name>(skipped)".
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
# the caller's temp directory does not exist inside the sandbox
unset TMPDIR

# Inside: exit 0 after "ALL PASS", 10 after "FAILED: ...". Any other status
# means the sandbox itself did not get that far.
sh "$HERE/alpine-env.sh" --root "$REPO/.cache/alpine-test" -- sh -c '
    missing=""
    for p in busybox mpv luajit util-linux-misc; do
        apk info -e "$p" >/dev/null 2>&1 || missing="$missing $p"
    done
    if [ -n "$missing" ]; then
        echo "test.sh: adding packages:$missing"
        apk update -q && apk add -q --no-progress $missing ||
            { echo "FAILED: sandbox setup (apk add$missing)"; exit 10; }
    fi
    failed=""
    for t in tests/*.sh; do
        echo "== $t"
        name=$(basename "$t" .sh)
        # the output is shown as it comes, and kept to look for "skip" lines
        rm -f /tmp/test.status
        { sh "$t"; echo $? > /tmp/test.status; } | tee /tmp/test.out
        if [ "$(cat /tmp/test.status 2>/dev/null)" != 0 ]; then
            failed="$failed $name"
        elif grep -q "^skip" /tmp/test.out; then
            failed="$failed $name(skipped)"
        fi
    done
    if [ -n "$failed" ]; then
        echo "FAILED:$failed"
        exit 10
    fi
    echo "ALL PASS"
'
rc=$?
case $rc in
    0) exit 0 ;;
    10) exit 1 ;;
    *) echo "FAILED: sandbox (scripts/alpine-env.sh, exit status $rc)"; exit 1 ;;
esac

#!/bin/sh
# Regression test for foyer-app's app wrapper (run_app): what Foyer sees when an
# app is closed. Foyer closes an app with SIGTERM to its process group and takes
# exit status 143 as "closed on request"; any other non-zero status gets an
# error toast ("crashed", "exited with error").
#   1. an app that dies badly on SIGTERM (electron: 133, mpv: 4) still reports 143
#   2. an app's own exit status is passed through unchanged
#   3. on an HDR session the HDR output is switched off before the app starts
#      and back on after it has ended, also when a second close request arrives
#      during the switch back; with SDR_APPS=no the output is left alone
#   4. a close request that arrives while the HDR output is being switched off
#      does not start the app, and the output is still switched back
#   5. the Jellyfin wrapper: the same, with its own reset after the player has
#      ended
#   6. a gamescopectl that hangs in the cleanup (HDR back on, the refresh-rate
#      reset) is given up after 5 s: the wrapper ends with the app's status
#      and says in the app's log what could not be done
# Runs a copy of foyer-app with stand-in programs: no device needed.
#   sh tests/app-close.sh
# shellcheck disable=SC2015  # `test && ok || bad`: ok cannot fail, so this is if-else
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
setsid -w true 2>/dev/null || { echo "skip  no setsid -w here"; exit 0; }
if command -v electron >/dev/null 2>&1 || command -v gamescopectl >/dev/null 2>&1; then
    echo "skip  a real electron or gamescopectl is installed here"; exit 0
fi
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/conf" "$T/bin" "$T/out" "$T/vt" "$T/xdg"
# `foyer-app youtube` starts electron with VacuumTube's app.asar: the package
# directory /usr/lib/vacuumtube is $T/vt for this copy of foyer-app
sed "s|/usr/lib/vacuumtube|$T/vt|g" "$ROOT/session/bin/foyer-app" > "$T/bin/foyer-app"
grep -q "$T/vt" "$T/bin/foyer-app" || { echo "FAIL  setup: no VacuumTube path found in foyer-app"; exit 1; }
: > "$T/vt/app.asar"
# The stand-in electron. Exits with $STUB_EXIT, or runs until
# SIGTERM and then dies with 133 (what electron does). It gives up by itself
# after 15 s (exit 99), so a wrapper that never closes it cannot hang the test.
# Its process group goes to a file, for the test to send the close request to
# (from /proc: busybox ps has no -p). When it ends, in whichever of these ways,
# it first writes "app-end" into the log of gamescopectl's calls: the order of
# the lines then tells what was called before the app ended and what after it.
cat > "$T/bin/electron" <<'EOF'
#!/bin/sh
end() { echo app-end >> "$STUB_DIR/gamescopectl.log"; exit "$1"; }
trap 'end 133' TERM
sed 's/.*) //' "/proc/$$/stat" | cut -d' ' -f3 > "$STUB_DIR/pgid"
[ -n "${STUB_EXIT:-}" ] && end "$STUB_EXIT"
i=0; while [ $i -lt 150 ]; do sleep 0.1; i=$((i + 1)); done
end 99
EOF
# the player `foyer-app jellyfin` starts: the same stand-in
cp "$T/bin/electron" "$T/bin/jellyfin-desktop"
# gamescope's control tool: logs the call when it is done. Switching HDR back on
# and resetting the refresh rate take a moment, as they do on the TV; with
# $STUB_SLOW_OFF so does switching HDR off, and the test is told when it began.
# The call named in $STUB_HANG never ends by itself (a gamescope that hangs).
cat > "$T/bin/gamescopectl" <<'EOF'
#!/bin/sh
if [ "$1 $2" = "hdr_enabled 0" ] && [ -n "${STUB_SLOW_OFF:-}" ]; then
    sed 's/.*) //' "/proc/$$/stat" | cut -d' ' -f3 > "$STUB_DIR/switching"
    sleep 1
fi
[ "$1 $2" = "${STUB_HANG:-}" ] && exec sleep 30
case "$1 $2" in "hdr_enabled 1"|"debug_set_fps_limit 0") sleep 1 ;; esac
echo "$*" >> "$STUB_DIR/gamescopectl.log"
EOF
chmod +x "$T/bin/electron" "$T/bin/jellyfin-desktop" "$T/bin/gamescopectl"

fail=0
ok() { echo "ok    $1"; }
bad() { echo "FAIL  $1"; fail=1; }

# prints file $1 once it has content (waits 5 s at most)
await() {
    i=0; while [ ! -s "$1" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
    cat "$1" 2>/dev/null
}

APP=youtube
SDR_APPS=yes     # SDR_APPS of session.conf, as session.sh hands it to the apps
HANG=            # a gamescopectl call that hangs ("hdr_enabled 1", ...)
run() {      # HDR(0|1) CLOSE(none|once|twice|early) [STUB_EXIT] -> $status, $T/out/gamescopectl.log, $T/out/err
    rm -f "$T"/out/*
    status=none
    slow=; [ "$2" = early ] && slow=1
    STUB_DIR="$T/out" STUB_EXIT="${3:-}" STUB_SLOW_OFF="$slow" STUB_HANG="$HANG" PATH="$T/bin:$PATH" FOYER_CONF="$T/conf" \
        XDG_CONFIG_HOME="$T/xdg" \
        FOYER_HDR="$1" FOYER_SDR_APPS="$SDR_APPS" FOYER_REFRESH_SWITCH=yes FOYER_GPU_PERF=session \
        FOYER_RENDER_WIDTH=1920 setsid -w sh "$T/bin/foyer-app" "$APP" >/dev/null 2>"$T/out/err" &
    pid=$!
    case "$2" in
    none) ;;
    early)
        # the close request arrives while the HDR output is being switched off
        pg=$(await "$T/out/switching")
        [ -n "$pg" ] || { bad "setup: gamescopectl hdr_enabled 0 was not called"; kill "$pid" 2>/dev/null; return; }
        sleep 0.2
        kill -TERM "-$pg" 2>/dev/null
        ;;
    *)
        pg=$(await "$T/out/pgid")
        [ -n "$pg" ] || { bad "setup: the stand-in app did not start"; kill "$pid" 2>/dev/null; return; }
        sleep 0.2
        kill -TERM "-$pg" 2>/dev/null
        if [ "$2" = twice ]; then sleep 0.5; kill -TERM "-$pg" 2>/dev/null; fi
        ;;
    esac
    wait "$pid"; status=$?
}
# gamescopectl's calls and the end of the app ("app-end"), in the order they came
hdr_log() { [ -e "$T/out/gamescopectl.log" ] && tr '\n' ',' < "$T/out/gamescopectl.log"; }

run 0 once
[ "$status" = 143 ] && ok "SDR session: closed app reports 143" || bad "SDR session: closed app reports $status, expected 143"
[ "$(hdr_log)" = "app-end," ] && ok "SDR session: HDR output not touched" || bad "SDR session: gamescopectl calls and the app's end were '$(hdr_log)'"

run 1 once
[ "$status" = 143 ] && ok "HDR session: closed app reports 143" || bad "HDR session: closed app reports $status, expected 143"
[ "$(hdr_log)" = "hdr_enabled 0,app-end,hdr_enabled 1," ] && ok "HDR session: HDR off before the app, on after it has ended" || bad "HDR session: gamescopectl calls and the app's end were '$(hdr_log)'"

run 1 twice
[ "$status" = 143 ] && ok "HDR session, closed twice: reports 143" || bad "HDR session, closed twice: reports $status, expected 143"
[ "$(hdr_log)" = "hdr_enabled 0,app-end,hdr_enabled 1," ] && ok "HDR session, closed twice: HDR is back on" || bad "HDR session, closed twice: HDR not restored, gamescopectl calls and the app's end were '$(hdr_log)'"

run 1 none 0
[ "$status" = 0 ] && ok "app exits by itself: 0 passed through" || bad "app exits by itself: got $status, expected 0"
[ "$(hdr_log)" = "hdr_enabled 0,app-end,hdr_enabled 1," ] && ok "app exits by itself: HDR is back on after it" || bad "app exits by itself: gamescopectl calls and the app's end were '$(hdr_log)'"

run 1 none 3
[ "$status" = 3 ] && ok "app fails by itself: 3 passed through" || bad "app fails by itself: got $status, expected 3"

run 0 none 3
[ "$status" = 3 ] && ok "SDR session, app fails by itself: 3 passed through" || bad "SDR session, app fails by itself: got $status, expected 3"

# SDR_APPS=no in session.conf: the app keeps the HDR output
SDR_APPS=no
run 1 once
SDR_APPS=yes
[ "$status" = 143 ] && ok "HDR session, SDR_APPS=no: closed app reports 143" || bad "HDR session, SDR_APPS=no: closed app reports $status, expected 143"
[ "$(hdr_log)" = "app-end," ] && ok "HDR session, SDR_APPS=no: the app runs, HDR output not touched" || bad "HDR session, SDR_APPS=no: gamescopectl calls and the app's end were '$(hdr_log)'"

# The switch to SDR is cut short by the close request (gamescopectl gets the
# signal too), so only the switch back is logged, and no end of the app.
run 1 early
[ "$status" = 143 ] && ok "HDR session, closed before the app is up: reports 143" || bad "HDR session, closed before the app is up: reports $status, expected 143"
[ ! -e "$T/out/pgid" ] && ok "HDR session, closed before the app is up: the app is not started" || bad "HDR session, closed before the app is up: the app was started anyway"
[ "$(hdr_log)" = "hdr_enabled 1," ] && ok "HDR session, closed before the app is up: HDR is back on" || bad "HDR session, closed before the app is up: gamescopectl calls were '$(hdr_log)'"

# A gamescope that hangs: switching HDR back on never returns. The wrapper gives
# it up after 5 s, ends with the app's own status and says so in the app's log
# (Foyer keeps its stderr there). The call it gave up is not logged: it never
# ended.
HANG="hdr_enabled 1"
began=$(date +%s); run 1 none 0; took=$(( $(date +%s) - began )); HANG=
[ "$status $(hdr_log)" = "0 hdr_enabled 0,app-end," ] && [ "$took" -ge 4 ] && [ "$took" -le 9 ] \
    && ok "HDR session, gamescopectl hangs when HDR goes back on: given up after 5 s, the app's status is passed on" \
    || bad "HDR session, gamescopectl hangs when HDR goes back on: status $status after ${took}s, gamescopectl calls and the app's end were '$(hdr_log)'"
[ "$(grep -c 'could not switch the HDR output back on' "$T/out/err")" = 1 ] \
    && ok "HDR session, gamescopectl hangs when HDR goes back on: the app's log says so" \
    || bad "HDR session, gamescopectl hangs when HDR goes back on: the app's log has '$(cat "$T/out/err")'"

# ---- foyer-app jellyfin ------------------------------------------------------
if command -v jellyfin-desktop >/dev/null 2>&1; then
    echo "skip  jellyfin wrapper: a real jellyfin-desktop is installed here"
else
    APP=jellyfin
    run 0 once
    [ "$status" = 143 ] && ok "jellyfin: closed player reports 143" || bad "jellyfin: closed player reports $status, expected 143"
    [ "$(hdr_log)" = "app-end,debug_set_fps_limit 0," ] && ok "jellyfin: refresh rate reset after the player has ended" || bad "jellyfin: gamescopectl calls and the player's end were '$(hdr_log)'"

    run 0 twice
    [ "$status" = 143 ] && ok "jellyfin, closed twice: reports 143" || bad "jellyfin, closed twice: reports $status, expected 143"
    [ "$(hdr_log)" = "app-end,debug_set_fps_limit 0," ] && ok "jellyfin, closed twice: refresh rate reset" || bad "jellyfin, closed twice: reset cut short, gamescopectl calls and the player's end were '$(hdr_log)'"

    # on an HDR session too: Jellyfin is an HDR app, the output is left alone
    run 1 none 3
    [ "$status" = 3 ] && ok "jellyfin, player fails by itself: 3 passed through" || bad "jellyfin, player fails by itself: got $status, expected 3"
    [ "$(hdr_log)" = "app-end,debug_set_fps_limit 0," ] && ok "jellyfin, player fails by itself: refresh rate reset after it, HDR untouched" || bad "jellyfin, player fails by itself: gamescopectl calls and the player's end were '$(hdr_log)'"

    # the refresh-rate reset hangs: given up after 5 s, as above
    HANG="debug_set_fps_limit 0"
    began=$(date +%s); run 0 none 0; took=$(( $(date +%s) - began )); HANG=
    [ "$status $(hdr_log)" = "0 app-end," ] && [ "$took" -ge 4 ] && [ "$took" -le 9 ] \
        && ok "jellyfin, gamescopectl hangs on the refresh-rate reset: given up after 5 s, the player's status is passed on" \
        || bad "jellyfin, gamescopectl hangs on the refresh-rate reset: status $status after ${took}s, gamescopectl calls and the player's end were '$(hdr_log)'"
    [ "$(grep -c 'could not reset the refresh rate' "$T/out/err")" = 1 ] \
        && ok "jellyfin, gamescopectl hangs on the refresh-rate reset: the app's log says so" \
        || bad "jellyfin, gamescopectl hangs on the refresh-rate reset: the app's log has '$(cat "$T/out/err")'"
fi

[ $fail = 0 ] && echo "PASS" || echo "FAILED"
exit $fail

#!/bin/sh
# Regression test for `foyer-ctl display render/set` (the internal render size
# of Settings → Display): what it writes into session.conf, which session.sh
# reads as shell code.
#   1. WxH sets RENDER_WIDTH and RENDER_HEIGHT; "native" and "" clear both;
#      an existing line is changed in place, a missing one is added
#   2. anything else is refused with "FAIL bad size" and session.conf is left
#      as it was: no shell code, no blanks, no third number, no zero, no
#      number of more than 5 digits
#   3. a refused size does not restart the session
# Runs a copy of foyer-ctl with a stand-in init backend: no device needed.
#   sh tests/render-size.sh
# shellcheck disable=SC2015  # `test && ok || bad`: ok cannot fail, so this is if-else
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/conf" "$T/bin"
# The copy never reaches the machine's own init system: its backend is a
# stand-in that notes a session restart.
sed -e "s|/usr/lib/foyer/backend_|$T/backend_|g" "$ROOT/session/bin/foyer-ctl" > "$T/bin/foyer-ctl"
grep -q "$T/backend_" "$T/bin/foyer-ctl" || { echo "FAIL  setup: no backend path found in foyer-ctl"; exit 1; }
for b in openrc systemd; do
    cat > "$T/backend_$b.sh" <<EOF
be_poweroff() { :; }; be_reboot() { :; }; be_suspend() { :; }
be_ntp_sync() { return 1; }; be_upgrade() { return 1; }; be_wifi_kind() { echo wpa; }
be_restart_session() { echo restart >> "$T/restarts"; }
EOF
done

fail=0
ok() { echo "ok    $1"; }
bad() { echo "FAIL  $1"; fail=1; }

BEFORE='WIDTH=native
RENDER_WIDTH=1280
RENDER_HEIGHT=720
HDR=auto'
set_size() {     # SIZE -> $out, $rc, $T/conf/session.conf
    printf '%s\n' "$BEFORE" > "$T/conf/session.conf"
    rm -f "$T/restarts"
    out=$(FOYER_CONF="$T/conf" sh "$T/bin/foyer-ctl" display render/set "$1" 2>&1); rc=$?
    restarted
}
# The restart runs 1 s after the answer, in the background: wait for it, 10 s
# at most (a slow machine must not turn a late restart into a missing one,
# or let it arrive during the next case)
restarted() {
    i=0; while [ ! -e "$T/restarts" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
}
conf() { tr '\n' ';' < "$T/conf/session.conf"; }

for case in "1920x1080|WIDTH=native;RENDER_WIDTH=1920;RENDER_HEIGHT=1080;HDR=auto;" \
            "native|WIDTH=native;RENDER_WIDTH=;RENDER_HEIGHT=;HDR=auto;" \
            "|WIDTH=native;RENDER_WIDTH=;RENDER_HEIGHT=;HDR=auto;" \
            "10000x10000|WIDTH=native;RENDER_WIDTH=10000;RENDER_HEIGHT=10000;HDR=auto;"; do
    size=${case%%|*}; want=${case#*|}
    set_size "$size"
    [ "$out $rc" = "OK 0" ] && [ "$(conf)" = "$want" ] && [ -e "$T/restarts" ] \
        && ok "render/set '$size': session.conf has '$want', the session restarts" \
        || bad "render/set '$size': printed '$out' (exit $rc), session.conf '$(conf)', restart $([ -e "$T/restarts" ] && echo yes || echo no)"
done

# a session.conf without the two lines: they are added
printf 'WIDTH=native\n' > "$T/conf/session.conf"
rm -f "$T/restarts"
out=$(FOYER_CONF="$T/conf" sh "$T/bin/foyer-ctl" display render/set 2560x1440 2>&1); rc=$?
restarted
[ "$out $rc $(conf)" = "OK 0 WIDTH=native;RENDER_WIDTH=2560;RENDER_HEIGHT=1440;" ] \
    && ok "render/set on a session.conf without the lines: they are added" \
    || bad "render/set on a session.conf without the lines: printed '$out' (exit $rc), session.conf '$(conf)'"

# Refused sizes, among them numbers of more than 5 digits. Nothing may be
# restarted: one wait after them all shows that (a restart would run 1 s
# after the answer; every restart above has arrived before this).
rm -f "$T/restarts"
# shellcheck disable=SC2016  # the $( ) and ` ` are the point: they must not run
for size in '1920x1080;reboot' '$(reboot)x1080' '1920x$(id)' '`id`x1' '1920 x1080' '1920x1080 ' \
            '1920x1080x720' '1920x' 'x1080' '0x1080' '1920x0' '1920X1080' 'auto' '-1x5' \
            '123456x720' '1920x123456' '99999999999999999999x1'; do
    printf '%s\n' "$BEFORE" > "$T/conf/session.conf"
    out=$(FOYER_CONF="$T/conf" sh "$T/bin/foyer-ctl" display render/set "$size" 2>&1); rc=$?
    [ "$out $rc" = "FAIL bad size '$size' 1" ] && [ "$(conf)" = "$(printf '%s' "$BEFORE" | tr '\n' ';');" ] \
        && ok "render/set '$size' is refused, session.conf as it was" \
        || bad "render/set '$size': printed '$out' (exit $rc), session.conf '$(conf)'"
done
sleep 2
[ ! -e "$T/restarts" ] && ok "a refused size restarts nothing" || bad "a refused size restarted the session"

[ $fail = 0 ] && echo "PASS" || echo "FAILED"
exit $fail

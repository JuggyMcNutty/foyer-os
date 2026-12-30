#!/bin/sh
# Regression test for Settings -> Display -> TV mode switching.
#   1. foyer-ctl display switch/get and switch/set: the four values, the lines
#      they write into session.conf, everything else in that file unchanged, a
#      bad value refused.
#   2. foyer-app goes by session.conf at the moment it starts an app, not by
#      what session.sh exported when the session began: with "off" there is no
#      gamescopectl call and Jellyfin gets no refresh-switch.lua, and "all" in
#      a session that began with "off" switches again.
# Stand-in programs only: no gamescope, no display.
#   sh tests/mode-switch.sh
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
fail=0
is() {       # NAME GOT EXPECTED
    if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: got '$2', expected '$3'"; fail=1; fi
}
mkdir -p "$T/bin" "$T/conf" "$T/mpv"
C="$T/conf/session.conf"
ctl() { FOYER_CONF="$T/conf" sh "$ROOT/session/bin/foyer-ctl" display "$@" 2>/dev/null; }

printf '# a comment\nWIDTH=native\nHDR=yes\n' > "$C"
is "without the lines: all" "$(ctl switch/get)" "switch=all"
for v in all refresh hdr off; do
    case $v in all) w="yes yes" ;; refresh) w="yes no" ;; hdr) w="no yes" ;; off) w="no no" ;; esac
    is "set $v" "$(ctl switch/set $v) $(ctl switch/get)" "OK switch=$v"
    is "set $v: session.conf" "$(tr '\n' ';' < "$C")" \
        "# a comment;WIDTH=native;HDR=yes;REFRESH_SWITCH=${w% *};SDR_APPS=${w#* };"
done
before=$(cat "$C")
out=$(ctl switch/set 'x;reboot'); rc=$?
is "a bad value is refused" "$rc ${out%% *} $(cat "$C")" "1 FAIL $before"

# foyer-app looks for the mpv scripts under /usr/lib/foyer/mpv: a copy of it
# looks in the test's directory.
sed "s|/usr/lib/foyer/mpv|$T/mpv|g" "$ROOT/session/bin/foyer-app" > "$T/foyer-app"
: > "$T/mpv/refresh-switch.lua"
printf 'http://127.0.0.1:9/\n' > "$T/conf/twitch.url"
printf '#!/bin/sh\necho "gamescopectl $*" >> "%s/calls"\n' "$T" > "$T/bin/gamescopectl"
printf '#!/bin/sh\necho "chromium" >> "%s/calls"\n' "$T" > "$T/bin/chromium"
printf '#!/bin/sh\necho "jellyfin scripts=${FOYER_MPV_SCRIPTS##*/}" >> "%s/calls"\n' "$T" > "$T/bin/jellyfin-desktop"
chmod +x "$T/bin/"*
app() {      # APP ENV(yes|no: what session.sh exported) -> the calls, in order
    rm -f "$T/calls"
    PATH="$T/bin:$PATH" FOYER_CONF="$T/conf" FOYER_HDR=1 FOYER_RENDER_WIDTH=1920 FOYER_MPV_SCRIPTS= \
        FOYER_REFRESH_SWITCH="$2" FOYER_SDR_APPS="$2" sh "$T/foyer-app" "$1" >/dev/null 2>&1
    tr '\n' ';' < "$T/calls"
}
SDR="gamescopectl hdr_enabled 0;chromium;gamescopectl hdr_enabled 1;"
FPS="jellyfin scripts=refresh-switch.lua;gamescopectl debug_set_fps_limit 0;"
ctl switch/set off >/dev/null
is "off: a web app leaves the output alone" "$(app twitch yes)" "chromium;"
is "off: Jellyfin does not switch the refresh rate" "$(app jellyfin yes)" "jellyfin scripts=;"
ctl switch/set all >/dev/null
is "all, in a session begun with off: HDR is switched" "$(app twitch no)" "$SDR"
is "all, in a session begun with off: the refresh rate is switched" "$(app jellyfin no)" "$FPS"
ctl switch/set refresh >/dev/null
is "refresh only" "$(app twitch yes)$(app jellyfin yes)" "chromium;$FPS"
ctl switch/set hdr >/dev/null
is "HDR only" "$(app twitch yes)$(app jellyfin yes)" "${SDR}jellyfin scripts=;"
rm -f "$C"
is "no session.conf: what session.sh exported counts" "$(app twitch no)$(app twitch yes)" "chromium;$SDR"
exit $fail

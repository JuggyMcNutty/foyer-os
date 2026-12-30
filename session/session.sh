#!/bin/sh
# foyer-os session — runs PipeWire + gamescope + the Foyer launcher on tty1.
# Started by init: OpenRC via /etc/inittab respawn (Alpine) or systemd via
# foyer-session.service (Debian). The same script works for both.

FOYER_CONF=/etc/foyer
[ -d "$FOYER_CONF" ] || FOYER_CONF=/etc/htpc
export FOYER_CONF

if [ -d /run/systemd/system ]; then FOYER_INIT=systemd; else FOYER_INIT=openrc; fi
export FOYER_INIT
# init gives us a minimal env: no /usr/local/bin, HOME=/
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games
export HOME=/root
export XDG_CONFIG_HOME=/root/.config
export XDG_STATE_HOME=/var/lib/foyer/state
export XDG_DATA_HOME=/var/lib/foyer/share
export XDG_RUNTIME_DIR=/run/foyer
mkdir -p "$XDG_CONFIG_HOME" "$XDG_STATE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

# Display-mode trial: `foyer-ctl display mode/set` leaves session.conf.pending.
# If the new mode isn't confirmed in the UI (keep/revert dialog) within 25 s,
# or the session already died once in it, restore session.conf.prev.
SC="$FOYER_CONF/session.conf"
if [ -f "$SC.pending" ] && [ -f "$SC.prev" ]; then
    now=$(date +%s); since=$(date -r "$SC.pending" +%s 2>/dev/null || echo "$now")
    if [ $((now - since)) -gt 40 ]; then
        mv "$SC.prev" "$SC"; rm -f "$SC.pending"            # crashed in trial mode
    else
        ( sleep 25; if [ -f "$SC.pending" ] && [ -f "$SC.prev" ]; then
              mv "$SC.prev" "$SC"; rm -f "$SC.pending"
              pkill -9 -f gamescope-wl 2>/dev/null || pkill -9 -x gamescope 2>/dev/null
          fi ) >/dev/null 2>&1 &
    fi
fi

# Display mode. Empty WIDTH/HEIGHT = let gamescope use the monitor's preferred
# mode. WIDTH=native = the monitor's own (native) resolution, resolved here
# from its EDID so gamescope always gets concrete numbers.
WIDTH=""; HEIGHT=""; RATE=""; RENDER_WIDTH=""; RENDER_HEIGHT=""
[ -r "$FOYER_CONF/session.conf" ] && . "$FOYER_CONF/session.conf"
if [ "$WIDTH" = native ]; then
    NAT=$(foyer-ctl display native 2>/dev/null)
    if [ -n "$NAT" ]; then
        WIDTH=${NAT%x*}; HEIGHT=${NAT#*x}; HEIGHT=${HEIGHT%@*}; RATE=${NAT#*@}
        [ "$RATE" = "$NAT" ] && RATE=""
    else
        WIDTH=""; HEIGHT=""; RATE=""   # no EDID: fall back to the preferred mode
    fi
fi

GS_ARGS=""
[ -n "$WIDTH" ] && GS_ARGS="$GS_ARGS -W $WIDTH"
[ -n "$HEIGHT" ] && GS_ARGS="$GS_ARGS -H $HEIGHT"
[ -n "$RATE" ] && GS_ARGS="$GS_ARGS -r $RATE"
# HDR: enable when the connected display advertises it in the EDID
# (HDR=auto, default), forced with HDR=yes, off with HDR=no.
HDR=${HDR:-auto}
if [ "$HDR" != no ] && { [ "$HDR" = yes ] || foyer-ctl display modes 2>/dev/null | grep -q '^hdr='; }; then
    GS_ARGS="$GS_ARGS --hdr-enabled"
    export FOYER_HDR=1   # the launcher shows the live SDR-on-HDR sliders
    # Our UI is SDR. Steam-style SDR-on-HDR tuning (also adjustable live in
    # Settings > Display): HDR_SDR_NITS = SDR white in nits (gamescope default
    # 203), HDR_SDR_GAMUT = SDR gamut wideness 0-100 % (0 = accurate BT.709,
    # 100 = stretched to the panel's native gamut; empty = gamescope default).
    [ -n "$HDR_SDR_NITS" ] && GS_ARGS="$GS_ARGS --hdr-sdr-content-nits $HDR_SDR_NITS"
    [ -n "$HDR_SDR_GAMUT" ] && GS_ARGS="$GS_ARGS --sdr-gamut-wideness $(awk -v g="$HDR_SDR_GAMUT" 'BEGIN { printf "%.2f", g / 100 }')"
    # BT.2446a inverse tone map. Off by default: gamescope 3.16.23 never
    # compiles it into its composite pipelines (the flag only forces a full
    # composite), so it has no visible effect there.
    [ "${HDR_ITM:-no}" = yes ] && GS_ARGS="$GS_ARGS --hdr-itm-enabled"
    [ -n "$HDR_ITM_TARGET_NITS" ] && GS_ARGS="$GS_ARGS --hdr-itm-target-nits $HDR_ITM_TARGET_NITS"
fi
# Internal (UI/app render) resolution; defaults to the output size.
RW=${RENDER_WIDTH:-$WIDTH}; RH=${RENDER_HEIGHT:-$HEIGHT}
[ -n "$RW" ] && GS_ARGS="$GS_ARGS -w $RW"
[ -n "$RH" ] && GS_ARGS="$GS_ARGS -h $RH"
# Apps read the UI size (foyer-app: Jellyfin's scale factor).
export FOYER_RENDER_WIDTH="$RW" FOYER_RENDER_HEIGHT="$RH"
# Refresh-rate switching for video (24p films at 24 Hz). REFRESH_SWITCH=no in
# session.conf disables it. foyer-app reads session.conf again for every app
# it starts (this one and SDR_APPS below): no restart after a change.
[ "${REFRESH_SWITCH:-yes}" = no ] && FOYER_REFRESH_SWITCH=no || FOYER_REFRESH_SWITCH=yes
export FOYER_REFRESH_SWITCH
# GPU clock. amdgpu's automatic DPM leaves the Renoir APU at ~200 MHz under
# the per-vblank load of a 4K session: with HDR on (gamescope composites
# every frame) the launcher animates at 20 fps and video apps reach the TV
# at 15 fps. GPU_PERF in session.conf:
#   yes (default)  profile_standard (700 MHz) for the whole session
#   high           full clock (1300 MHz) for the whole session
#   playback       auto, 700 MHz only while an mpv video plays (gpu-perf.lua)
#   no             leave the driver alone
# Set once here by foyer-ctl and never lowered while the box runs (a forced
# high -> auto switch on an idle screen hard-reset the 705 G5).
foyer-ctl sys gpu/clock >/dev/null 2>&1
case "${GPU_PERF:-yes}" in no|playback) FOYER_GPU_PERF=$GPU_PERF ;; *) FOYER_GPU_PERF=session ;; esac
export FOYER_GPU_PERF
# SDR-only apps (browser-based: YouTube, Amazon, Twitch; and Live TV) on an
# HDR session: foyer-app turns gamescope's HDR output off while they run.
# SDR_APPS=no keeps HDR on for them.
[ "${SDR_APPS:-yes}" = no ] && FOYER_SDR_APPS=no || FOYER_SDR_APPS=yes
export FOYER_SDR_APPS

# Audio: PipeWire + pulse compat + WirePlumber. The previous session's
# daemons survive a gamescope crash/respawn (a half-dead set, e.g. no
# wireplumber, makes PipeWire clients hang), so always start a fresh trio.
for d in wireplumber pipewire-pulse pipewire; do pkill -x "$d" 2>/dev/null; done
sleep 0.3
pipewire >/dev/null 2>&1 &
pipewire-pulse >/dev/null 2>&1 &
wireplumber >/dev/null 2>&1 &
# Route audio to the TV (HDMI) unless the user picked another output.
( sleep 3; foyer-ctl audio output/restore ) >/dev/null 2>&1 &

# Launcher: packaged (/usr/bin/foyer + /usr/share/foyer) or the interim
# /opt/htpc/launcher tree.
if [ -x /opt/htpc/launcher/foyer ]; then
    cd /opt/htpc/launcher
    LAUNCHER=./foyer
else
    cd /usr/share/foyer 2>/dev/null || cd /
    LAUNCHER=foyer
fi
ARGS="-c $FOYER_CONF"
[ -f "$FOYER_CONF/layout.xml" ] && [ ! -f "$FOYER_CONF/layout.toml" ] && ARGS="$ARGS -l $FOYER_CONF/layout.xml"

# gamescope needs a Vulkan driver with DRM support. If it dies right away
# (unsupported/virtual GPU), run Foyer straight on KMS so the box still shows
# a UI (apps then need their own fullscreen KMS/Wayland support).
FAILS=/run/foyer/gamescope-fails
if [ "$(cat "$FAILS" 2>/dev/null || echo 0)" -lt 2 ]; then
    start=$(date +%s)
    # shellcheck disable=SC2086
    gamescope $GS_ARGS -- $LAUNCHER $ARGS
    rc=$?
    if [ $rc -ne 0 ] && [ $(( $(date +%s) - start )) -lt 10 ]; then
        echo $(( $(cat "$FAILS" 2>/dev/null || echo 0) + 1 )) > "$FAILS"
    else
        rm -f "$FAILS"
    fi
    exit $rc
fi
echo "foyer-session: gamescope unavailable; running Foyer on KMS" >&2
export SDL_VIDEO_DRIVER=kmsdrm
# shellcheck disable=SC2086
exec $LAUNCHER $ARGS

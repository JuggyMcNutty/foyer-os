# foyer-os — agent notes

Reproducible living-room appliance: **Alpine (musl) or Debian (glibc) +
gamescope + PipeWire + the [Foyer](https://github.com/JuggyMcNutty/foyer)
big-picture launcher**, built per device from a **profile**. Rootless builds
(bubblewrap, no podman/docker/root), APKs (or .debs) as GitHub release assets,
flashable GPT disk images, QEMU boot-tested. See `README.md` for the full
picture and `PLAN.md` (historical) for the original design.

## Current box (primary)

**HP EliteDesk 705 G5 (AMD)** — Ryzen 5 PRO 3400GE (Renoir, Vega 7), 16 GB,
256 GB NVMe, 4× DP 1.4. `192.168.1.184`, hostname `renoir`,
`ssh root@192.168.1.184`. Profile: `profiles/elitedesk-705-g5.sh`.
First foyer-os box with working HDR (DP 1.4 → HDMI via a real DP 1.4
adapter, installed 2026-12-05).

Full hardware facts: `hardwarefacts-elitedesk-705-g5.md`.

### Hardware search history

There is **one box, not a fleet** — each earlier board was an iteration in a
hardware search: we kept upgrading until a board met the display requirements
(4K first, then HDR). The old boards are just leftovers of that search, kept
as spares (profiles stay in the repo for reference):
- **ideapad 120S** (N3350) — first attempt; HDMI-only, no HDR —
  `hardwarefacts-ideapad-120s.md`.
- **Geobook 240** (N5030/UHD 605, HDMI 1.4, no HDR) — still short of the
  requirements — `hardwarefacts.md`, profile `geobook-240.sh`, was
  `192.168.1.123` (`htpc`/`streamyboi`).
- **EliteDesk 705 G5** — 4× DP 1.4, the first board that met them. Even then
  the display requirements weren't fully met until the DP→HDMI **adapter** was
  swapped for a real DP 1.4 one (see the resolved HDR section below).

## Build flow

```sh
scripts/build-apks.sh [PKG...]              # -> out/apks/x86_64/*.apk
scripts/make-image.sh PROFILE --ssh-key ~/.ssh/id_ed25519.pub
                                            # -> out/foyer-os-<profile>-<ver>.img(.zst)
scripts/provision.sh PROFILE root@BOX       # turn a stock Alpine/Debian box into foyer-os
```

- A new board = copy `profiles/generic-x86_64.sh`, set the fields, build an
  image, flash it. `GPU=gpu-amd` for AMD, `gpu-intel` for Intel.
- `foyer-session` APKBUILD ships `session.sh` + `foyer-ctl` + defaults. Bump
  `pkgrel` when you change it; rebuild with `scripts/build-apks.sh foyer-session`.
- Release on a `v*` tag: CI builds APKs + images per profile, QEMU boot test,
  GitHub release assets. `foyer-update` pulls from releases.

## Session / display / HDR

`session/session.sh` (on tty1) resolves the display mode from the profile's
`session.conf` (`WIDTH=native` = the EDID's native resolution) and launches
`gamescope ... -- foyer`.

**HDR is auto-detected.** session.sh passes `--hdr-enabled` when the connected
display's EDID advertises HDR (`HDR=auto` in session.conf; `yes`/`no` to
override) and exports `FOYER_HDR=1` to the launcher.

**Steam-style SDR-on-HDR sliders** (Settings → Display → HDR, shown only in an
HDR session): *SDR content brightness* (nits, gamescope default 203) and *SDR
colour vibrancy* (gamut wideness 0–100 %, 0 = accurate BT.709, 100 = panel
native). Foyer applies them **live** like Steam does, by setting gamescope's
X root properties `GAMESCOPE_SDR_ON_HDR_CONTENT_BRIGHTNESS` /
`GAMESCOPE_COLOR_SDR_GAMUT_WIDENESS` (float bit patterns, `App::set_sdr_on_hdr`),
and persists them via `foyer-ctl display hdr/set NITS [GAMUT%]` →
`HDR_SDR_NITS` / `HDR_SDR_GAMUT` in session.conf (session.sh passes them as
`--hdr-sdr-content-nits` / `--sdr-gamut-wideness` at start). The HDR row
(Auto/On/Off → `foyer-ctl display hdr/mode`, writes `HDR=`) restarts the session.

**ITM is dead code in gamescope 3.16.23:** `--hdr-itm-enabled` /
`GAMESCOPE_HDR_ITM_*` only force a full composite; no `pipeline()` call passes
`itm_enable`, so the BT.2446a shader never runs (also true on gamescope
master as of 2026-11). `HDR_ITM` now defaults to `no`; no ITM slider until a
gamescope build actually wires it up.

`foyer-ctl display modes` reports the EDID's HDR capability (`hdr=HDR10 ...`).

### RESOLVED (2026-12-05): HDR washed out + banding — was the DP 1.2 adapter

Fixed by swapping in a DP 1.4 → HDMI adapter: HDR looks correct on the TV.
Measured after the swap: link verified/reported HBR3 (`0x1e`), currently
trained at HBR2 (`0x14`), `amdgpu_current_bpc` = 8, colorspace
`BT2020_RGB`, `force_yuv420_output` = 0. So it's 8-bit PQ, correctly
labelled, and it looks fine. 10-bit would need YCbCr 4:2:0 (see below).
The history below is kept for reference.

With `--hdr-enabled`, the picture is **pastel / washed out with banding in
gradients** on the TV. SDR mode looks correct. **Not a Foyer or gamescope bug:
do not change software for this.** Full findings: `plans/hdr-ui.md`.

**Root cause (measured 2026-12-02, with the new "active 4K60 HDR" adapter):**

- The adapter is a **Parade PS176** (DPCD branch OUI `00-1C-F8`, device ID
  `176GB0`): **DP 1.2** → HDMI 2.0. DPCD rev `0x12`, max link 4 lanes × HBR2
  (17.28 Gbit/s), no extended receiver capability field.
- amdgpu prunes 4K60 RGB 10-bit
  (`Pruned mode 3840x2160 (clk 594000) RGB 10-bpc -- Exceed dongle capability`)
  and falls back to **8 bpc**: `amdgpu_current_bpc` = `Current: 8` while the
  colorspace is `BT2020_RGB` and the HDR10 infoframe is still sent.
  PQ in 8 bits = the **banding**.
- **Two limits** block 4K60 RGB 10-bit, and only one is the adapter's:
  (a) HDMI side: it needs a 742.5 MHz TMDS clock; the adapter (DPCD `0x81` =
  `f0`) **and the TV's HDR port** (HF-VSDB) both stop at **600 MHz** (HDMI
  2.0; the kernel reports "HDMI 2.1 support: no" for this EDID). This is
  what the "Exceed dongle capability" line is about. (b) DP side: 17.82
  Gbit/s vs 17.28 for HBR2.
  So 10-bit 4K60 to this TV is only possible as **YCbCr 4:2:0 / 4:2:2** (the
  EDID allows 4K60 4:2:0 at 10/12-bit), whatever the adapter.
- BT.2020 RGB over DP is signalled with VSC SDP colorimetry, a **DP 1.4**
  feature; the driver never even reads that capability on this adapter. The
  TV most likely gets BT.2020 pixels labelled as default/BT.709 = the
  **pastel** look (inferred from the DPCD facts, not measured on the HDMI side).
- The first adapter gave the same picture; the scRGB test row did not help
  either, which fits: the fault is after gamescope.

**Fix: hardware first, then one software step.** A real **DP 1.4** → HDMI
2.0b/2.1 adapter (VSC SDP colorimetry; HBR3 or DSC): chips like Parade PS196,
Synaptics VMM7100, Realtek RTD2173. "4K60 HDR" on the listing proves nothing.
That should cure the pastel look. For 10-bit at 4K60 the output must also be
YCbCr 4:2:0 (TMDS limit above): amdgpu picks 8-bit RGB by itself, so expect
to need `echo 1 > $D/DP-4/force_yuv420_output` + a modeset (untested here),
or an adapter that converts to 4:2:0/4:2:2 itself. 8-bit PQ on a correctly
labelled link may already be acceptable. Check any new adapter with the
commands below before trusting it. Until then run `HDR=no` (4K60 8-bit SDR
is correct). The box runs `HDR=yes` (TV's HDR port).

```sh
D=/sys/kernel/debug/dri/0000:0a:00.0
cat $D/crtc-0/amdgpu_current_bpc $D/crtc-0/amdgpu_current_colorspace  # want 10 + BT2020_RGB
cat $D/DP-4/link_settings              # 0x14 = HBR2 (too slow), 0x1e = HBR3
# adapter identity + prune reasons (re-detects DP-4, the screen blinks):
dmesg -c >/dev/null; echo 0x106 > /sys/module/drm/parameters/debug
echo 1 > $D/DP-4/trigger_hotplug; sleep 3; echo 0 > /sys/module/drm/parameters/debug
dmesg | grep -E "0x00000 AUX|0x00500 AUX|Pruned mode|color_depth"
```
(`0x00000` byte 0 = DPCD rev, want `14`; `0x00500` = branch OUI + device ID.)

**Untested with this adapter:** 4K30 HDR (RGB 10-bit = 371 MHz, fits both
limits; should cure the banding, probably not the pastel look) and whether
the TV shows its HDR badge.

Software facts that stay valid (for a later true-HDR UI, only if the UI is
still wrong on a good link):

- Foyer runs as an **X11/XWayland + OpenGL** client (SDL3 falls back to
  XWayland: gamescope 3.16.23 lacks the fifo-v1 protocol). X11 = sRGB8888,
  no HDR.
- gamescope's output is always BT.2020/PQ 10-bit with `--hdr-enabled`; the
  client's colorspace comes from the gamescope_swapchain protocol, which
  gamescope's **WSI layer** (`VkLayer_FROG_gamescope_wsi`) fills in for the
  client — no protocol code needed in Foyer.
- HDR swapchain formats (incl. `R16G16B16A16_SFLOAT` +
  `VK_COLOR_SPACE_EXTENDED_SRGB_LINEAR_EXT`) are exposed to **X11 clients**
  (via the `GAMESCOPE_HDR_OUTPUT_FEEDBACK` X11 property) but **never to
  native Wayland clients** (hardcoded `hdrOutput = false // FIXME` in the
  WSI layer, gamescope 3.16.23).
- The X11 + **Vulkan** renderer + `SDL_COLORSPACE_SRGB_LINEAR` path is
  confirmed in gamescope's log (hdrtest: `out/hdrtest/`, binary at
  `/root/hdrtest` on the box). Not implemented in Foyer.
- **Tried, no fix (all explained by the adapter):** `--hdr-itm-enabled`,
  `wayland_hdr10_saturation_scale`, scRGB hdrtest.

## Weather widget (foyer r12)

Non-focusable panel parked in the top-right corner of the home tab (hero
area) — never in the focus order; configured in Settings →
Weather): current conditions + 3-day strip, plus an NWS alert strip for US
locations. Data sources, both free and key-less:

- **Open-Meteo** — forecast (`api.open-meteo.com/v1/forecast`, variables are
  `temperature_2m` etc.) and the GUI location search
  (`geocoding-api.open-meteo.com/v1/search`). Units come from `[weather]
  units` (celsius default; wind follows km/h ↔ mph).
- **NWS alerts** — `api.weather.gov/alerts/active?point=lat,lon`; requires an
  identifying `User-Agent` header. Non-US points return HTTP 400 "out of
  bounds", which is treated as "no alerts"; the fetch only runs when the
  geocoded `country_code` is US (manual coordinates: tried, 400 tolerated).
  Alerts sort severity-desc (Extreme…Minor), top two shown, danger-tinted for
  Severe/Extreme.

Fetched with curl through Foyer's JobQueue (curl/ca-certificates already ship
in foyer-session — no new deps). Last good snapshot cached at
`/var/lib/foyer/state/foyer/weather.cache` (flat text): the card paints on
cold boot and survives offline; data older than 3 h shows "Updated Xh ago".
Refresh: startup, every 30 min while no app runs, and "Refresh now" in the
GUI. Config: `[weather]` in settings.toml (enabled, place, latitude,
longitude, country, units, forecast_days) + Settings → Weather page.
Condition icons `data/icons/ui/weather-*.svg`: cloud/moon/bolt line shapes
derived from Feather (MIT) — attribution in foyer `data/icons/README.md`.
Tests: `tests/test_weather.cpp` (JSON reader, parsers, cache, settings).

## Jellyfin playback (jellyfin-desktop, libmpv)

- **Hardware decoding must be `enabled` (zero-copy VAAPI), not upstream's
  default `copy`.** In copy mode each decoded frame goes GPU → RAM → GPU: on
  the Renoir box 4K HEVC Main10 HDR (72 Mbit/s) decoded at ~1.5× realtime
  vs ~3.8× zero-copy (ffmpeg benchmark), and playback dropped frames / hit
  A/V desync in action scenes. The `foyer-jellyfin-desktop` APKBUILD patches
  the default (pkgrel 2). Existing profiles keep their stored value: check
  `/var/lib/foyer/share/jellyfin-desktop/profiles/*/jellyfin-desktop.conf`
  (`"hardwareDecoding"`) or Settings → Video → Hardware Decoding.
- Verify in `.../profiles/*/logs/jellyfin-desktop.log`:
  `Using hardware decoding (vaapi)` (no `-copy`), no `desynchronisation`.
- The `VK_KHR_video_decode_queue` errors are harmless: RADV has no Vulkan
  video on Renoir, so mpv falls back to VAAPI.
- **Refresh-rate switching (24p judder fix, 2026-12-05).** The TV plays films
  at 24 Hz instead of 3:2 pulldown at 60 Hz. Pieces:
  - `session/gamescope/90-foyer/refresh-switch.lua` →
    `/usr/share/gamescope/scripts/90-foyer/`: a gamescope startup script that
    sets convar `drm_allow_dynamic_modes_for_external_display` (off by
    default for external displays; it must be set **before** the connector
    is probed, so `gamescopectl` at runtime is too late). Then
    `gamescopectl` lists `ValidRefreshRates: 24, 25, 30, 50, 60`.
  - `session/mpv/refresh-switch.lua` → `/usr/lib/foyer/mpv/`: an mpv script
    that runs `gamescopectl debug_set_fps_limit N` for the video's fps
    (gamescope picks the highest valid rate that is a multiple of N, and
    caps the app at N fps), `0` 3 s after playback ends or on shutdown. It
    skips rates the top rate already divides (30/60 fps stay at 60 Hz). It
    also sets `display-fps-override` to the real rate.
  - jellyfin-desktop patch `foyer-mpv-scripts.patch`: loads the scripts
    listed in `$FOYER_MPV_SCRIPTS` (`load-script`; libmpv reads no
    config-dir scripts, and the `scripts` option can't be changed after
    init).
  - `foyer-app jellyfin` exports `FOYER_MPV_SCRIPTS` and stays as a wrapper
    (ignores SIGTERM) so it can run `debug_set_fps_limit 0` after
    jellyfin-desktop exits, even after a SIGKILL. Without that, the TV would
    stay at 24 Hz and Foyer capped at 24 fps.
  - `REFRESH_SWITCH=no` in session.conf turns it off (session.sh →
    `FOYER_REFRESH_SWITCH`).
  - Each switch is a modeset: the TV blanks for ~1–2 s when playback
    starts and stops. Measured: 4K24 = 297 MHz pixel clock, and amdgpu then
    runs **12 bpc** (vs 8 at 4K60).
  - Check: `XDG_RUNTIME_DIR=/run/foyer GAMESCOPE_WAYLAND_DISPLAY=gamescope-0
    gamescopectl` (rates), `grep -m1 mode: $D/state` (current mode), mpv
    log lines `[refresh_switch]` in the jellyfin-desktop log.
- **GPU clock + scaling (2026-12-06; session-wide since 2026-12-17).**
  amdgpu's auto DPM keeps the Renoir GPU at ~200 MHz under a per-vblank
  load (the SMU never ramps): mpv dropped ~half the frames at 4K (24 Hz and
  60 Hz alike), and so did everything else (next section). `GPU_PERF` in
  session.conf: `yes` (default) = `profile_standard` (700/933 MHz) pinned by
  session.sh for the whole session (`foyer-ctl sys gpu/clock`, applied again
  after resume); `high` = 1300/1333 MHz for the whole session; `playback` =
  the pre-r20 behaviour (auto, 700 MHz only while mpv plays: `gpu-perf.lua`,
  `foyer-app` resets to `auto` after the player); `no` = untouched.
  `foyer-ctl` only ever raises the level: a setting that lowers it applies
  at the next boot. `session/mpv/gpu-perf.lua` (→ `/usr/lib/foyer/mpv/`)
  always sets the cheap scaler (mpv `scale=catmull_rom`, no
  sigmoid/linear/correct downscaling: 1 drop/60 s at 700 MHz; lanczos
  defaults ~80 drops/20 s). Idle cost of the pin, launcher on screen: about
  +2 W package (4.5-6.0 W auto, 6.6-8.7 W pinned). Measured with RAPL
  (`/sys/class/powercap/intel-rapl:0/energy_uj`) + mpv `frame-drop-count`.
  Untested: the 3832x1600 HDR10/DV HEVC films at 700 MHz (use `high` if
  they drop).

## Frame pacing: GPU clock, HDR composite, SDR apps (2026-12-17)

Symptom: YouTube (Red) "really juddery", and it was not before. Measured on
the box with `scripts/debug/frame-pacing.py` (page flips from the kernel's
`drm_vblank_event_delivered` tracepoint, GPU time per process from DRM
fdinfo) and `scripts/debug/cdp.py` (decoder, dropped frames). 4K TV, HDR
session; "700 MHz" = `profile_standard`:

| Case | On screen | Dropped | Package |
|---|---|---|---|
| Red, 4K24 VP9, auto DPM (the complaint) | 15.0 fps, every frame held 4 refreshes | 38 % | 21 W |
| same, 700 MHz | 24 fps (3:2) | 0 % | 21 W |
| same, auto DPM, HDR output off | 24 fps (3:2) | not read | 20 W |
| Red, 4K60 VP9, 700 MHz, HDR on | 27 fps | 50 % | 40 W |
| Red, 4K60 VP9, 700 MHz, HDR output off | 54-58 fps | 3-9 % | 40 W |
| chromium + VA-API, local 4K60 VP9 clip, 700 MHz, HDR on / off | 47 / 57 fps | 22 / 5 % | 21 / 16 W |
| Foyer focus animation, auto / 700 MHz | 20 fps / 30 fps and up | | |

Two causes, both since HDR went on (12-05):

- **GPU clock** (previous section). At ~200 MHz one 4K frame costs Red
  ~40 ms and gamescope's composite ~36 ms of GPU time while both run (Red
  alone: 16 ms), so the pipeline locks to every 4th vblank.
- **HDR composite.** With `--hdr-enabled` gamescope composites every frame
  of an SDR client (compute shader: ~10 ms per 4K frame at 700 MHz, ~6 ms
  at 1300). With HDR output off it scans the client's buffer out directly:
  no GPU time at all. 60 fps at 4K does not fit next to the composite at
  700 MHz, in any client.

Fixes (foyer-session r20):

- Session-wide GPU clock (previous section).
- **SDR apps.** `foyer-app` runs the browser-based apps (Red; chromium for
  YouTube fallback, Amazon, Twitch) through `run_sdr`: `gamescopectl
  hdr_enabled 0` before, `1` after (the wrapper stays and ignores SIGTERM,
  like the jellyfin one). The TV re-syncs for a second or two each way and
  gets plain 8-bit SDR instead of SDR re-encoded as 8-bit PQ.
  `SDR_APPS=no` in session.conf keeps HDR on (60 fps video is then ~27 fps).
  Jellyfin and the launcher stay HDR. Not checked from here (no eyes on the
  TV): how the TV's SDR picture compares with the 303-nit SDR-in-HDR look,
  and that the launcher keeps `HDR_SDR_NITS` after the switch back
  (gamescope's code does not reset it).

Still open: 24/25 fps YouTube at 60 Hz is 3:2 pulldown plus ~5 % of frames
one refresh late (no refresh switching for browser clients); 4K60 in Red is
at the CPU limit (below); with `SDR_APPS=no`, or for an HDR app at 60 fps,
only `GPU_PERF=high` leaves room for the composite.

Client facts measured here:

- **Red cannot hardware-decode on Alpine.** qt6-qtwebengine 6.11.1 is built
  without VA-API (no `VaapiVideoDecoder` string in the library; Chromium
  reports `video_decode: disabled_software`). Red's "hardware video
  decoding" setting only changes flags. Software VP9: 4K24 ~1.6 cores,
  4K60 ~4.5 cores.
- **Alpine's chromium 158 can** (`VaapiVideoDecoder` for VP9 under
  XWayland, ANGLE on GL), started with `--ignore-gpu-blocklist
  --enable-features=VaapiVideoDecodeLinuxGL,VaapiVideoDecoder,AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,VaapiIgnoreDriverChecks`
  (set not minimised). Its window is 32-bit ARGB; its log has
  `GetVSyncParametersIfAvailable() failed`.
- Mesa names the iGPU "Radeon Vega 11 Graphics (radeonsi raven)". VP9 and
  HEVC decode in hardware (seen); AV1 not checked, and not expected on this
  GPU generation.
- Red tells Leanback the X screen size (`tv/h5vcc.js`), so on the 4K session
  YouTube serves up to 2160p VP9. "Evaluation period ended" in Red's log:
  the free tier only limits downloads (`license_service.h`).
- chromium kiosk + the Smart-TV UA on `youtube.com/tv`, not signed in:
  "Sign in to confirm you're not a bot". Guest playback works in Red.

### Hard reset on a forced DPM switch (2026-12-17)

`echo auto > power_dpm_force_performance_level` right after `high`, on the
idle launcher, reset the box. Next boot: `x86/amd: Previous system reset
reason [0x08000800]: an uncorrected error caused a data fabric sync flood
event`. The same switch during playback was fine twice;
`profile_standard` → `auto` (gpu-perf.lua, 10 times since 12-10) never
coincided with a reset. Rule: **never force `high` → `auto`**, and do not
lower the level at runtime without need (the session pin never does).
`/var/log/messages` has four earlier boots without a shutdown sequence
(12-06 02:22 and 04:28, 12-14 23:18, 12-15 01:09 UTC), cause unknown: the
reset reason is only in the next boot's dmesg and `/var/log/dmesg` keeps
one boot.

### Driving the box from here (`scripts/debug/`, as root on the box)

Copy the scripts to `/tmp` (tmpfs: a reboot wipes it) or stream one:
`ssh root@BOX 'python3 - 20 label' < scripts/debug/frame-pacing.py`.
`gamescopectl` needs `XDG_RUNTIME_DIR=/run/foyer
GAMESCOPE_WAYLAND_DISPLAY=gamescope-0`.

- `frame-pacing.py SECONDS [LABEL]`: flips/s, `dseq` (refresh periods per
  flip: 60 fps = all 1, 30 fps = all 2, 24 fps = 3/2 alternating), GPU
  clock and load, GPU ms per process, scanout planes, package power, CPU
  per process/thread.
- `gamescopectl screenshot /tmp/x.png`: what is on the TV.
- `inject-keys.py enter sleep=1 right ...`: a temporary uinput keyboard;
  keys go to whatever is in front. In Foyer, `home home` = Home tab, first
  tile (a first key may only wake the screensaver), then `right` = YouTube;
  `esc` moves focus to the tab bar. Confirm with `Launched '...'` in
  `foyer.log`.
- `cdp.py info|media|frames N|gpuinfo|eval JS|nav URL`: DevTools for the
  QtWebEngine apps (Red, jellyfin-desktop) after
  `echo 'export QTWEBENGINE_REMOTE_DEBUGGING=127.0.0.1:9222' > /etc/foyer/env.d/90-debug`
  and a relaunch from Foyer (delete the file afterwards); chromium/Electron
  take `--remote-debugging-port=N` (`CDP_PORT=N cdp.py ...`).
- `xwins.py`: the session's X windows (size, depth, mapped, class).
- Open a video in the running Red: `red --tv URL` with the environment of
  the running `red` (`/proc/PID/environ`). YouTube may show its account
  chooser first. "Watch as guest" keeps test clips out of the watch
  history, but Red then starts as guest until a profile is picked again.
- Close an app the way Foyer does: `kill -TERM -PGID`, PGID = the pid in
  `Launched '...' (pid N` (busybox `kill` takes no `--`).
- `wpctl set-mute @DEFAULT_SINK@ 1` for quiet tests: it survives a reboot,
  set it back.
- `scripts/build-apks.sh` fails at signing (`mktemp`) when `TMPDIR` points
  outside the sandbox: `env -u TMPDIR scripts/build-apks.sh PKG`.

## Air mouse (XING WEI 2.4G, USB 4842:0001)

Foyer reads the remote itself (`foyer/src/input/airmouse.cpp`). Every
button arrives as an MSC_SCAN HID usage followed by the kernel's EV_KEY;
the remap (Settings → Air mouse, `[input.airmouse]` in settings.toml) is
keyed by the usage. Defaults: D-pad `0x0C0042..45` Up/Down/Left/Right,
OK `0x090001` + Select `0x0C0041` Accept, Back `0x0C0224` + Backspace
`0x07002A` Back, Home `0x0C0223`, Menu `0x070065`, Mute `0x0C00E2`, Vol
`0x0C00E9`/`EA`, Mic `0x0C00CF` (unassigned), Power `0x010081` → power menu.
While Foyer is in front, the button nodes are EVIOCGRAB'd. They are
released while an app runs. The System Control node (Power) stays grabbed,
so the remote never reaches acpid's `poweroff`.

## On the device

| | |
|---|---|
| Config | `/etc/foyer/` — `settings.toml`, `layout.toml`, `apps.d/*.toml`, `themes/`, `session.conf` |
| Session | `/usr/lib/foyer/session.sh` on tty1 (OpenRC `inittab`) |
| Logs | `/var/lib/foyer/state/foyer/foyer.log`, per-app in `.../apps/` |
| Control | `foyer-ctl {audio,display,net,wifi,bt,sys,power} ...` |
| Update | `foyer-update [--check] [TAG]` |
| Restart UI | `kill -9 $(pidof gamescope-wl)` (init respawns the session) |

## Conventions

- **One branch (`main`)**; short-lived topic branches merged same day. Releases
  = git tags + GitHub release assets.
- `foyer` is a git submodule (pinned tag); `foyer-os` is the build framework.
- Never exec on the host (outside the distrobox) without approval; all build
  tooling runs in the bwrap sandbox.
- When the user corrects a fact or framing in conversation, update the
  relevant docs (this file, `README.md`, `hardwarefacts*.md`, `plans/`) in
  the same change.
- Keep `foyer-ctl` busybox-awk clean (POSIX sh + awk).

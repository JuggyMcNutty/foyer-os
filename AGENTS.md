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
First foyer-os box with a real HDR link.

Full hardware facts: `hardwarefacts-elitedesk-705-g5.md`.

The previous boxes are spare:
- **Geobook 240** (N5030/UHD 605, HDMI 1.4, no HDR) — `hardwarefacts.md`,
  profile `geobook-240.sh`, was `192.168.1.123` (`htpc`/`streamyboi`).
- **ideapad 120S** (N3350) — `hardwarefacts-ideapad-120s.md`.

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

### KNOWN ISSUE: SDR UI washed out in HDR mode — fix in progress

With `--hdr-enabled`, the Foyer UI (SDR/BT.709) looks **washed out /
desaturated** on the TV. SDR mode looks correct.

**Current cabling (2026-11-29):** the box is on the TV's 2nd **HDMI 1.4** port
(4K30, `tmds=300 MHz`, no HDR in the EDID, `HDR=no`) until the active adapter
arrives. The TV's **HDMI 2.1** port has HDR. Expect 4K30 and no HDR until then.

**Status: blocked on hardware.** The X11+Vulkan+scRGB path is confirmed working
in gamescope's log (R16G16B16A16_SFLOAT + EXTENDED_SRGB_LINEAR swapchain), but
the TV still looks pastel, while the Steam Deck in HDR looks right on the same TV
port. Suspect: the current DP→HDMI adapter. An **active 4K60 HDR adapter is on the
way**, so test it before you change anything in Foyer. The box is stock (Foyer). Full
findings, box state and next steps: `plans/hdr-ui.md`. Summary:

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
- **The path that works:** keep Foyer on X11/XWayland, force the **Vulkan**
  renderer with `SDL_COLORSPACE_SRGB_LINEAR` output (SDL3 3.4.10 is on the
  box), and linearize Foyer's 8-bit colors in `Canvas` (SDL hardware-decodes
  sRGB textures; no texture changes). Gated on a `FOYER_HDR=1` env from
  session.sh.
- **Next:** with the new adapter, check the stock UI first, then run the X11 hdrtest
  (`out/hdrtest/`, binary at `/root/hdrtest` on the box). Implement in Foyer
  (pkgrel 7→8) only if the stock UI is still pastel and the scRGB row looks right.
- **Tried, no fix:** `--hdr-itm-enabled`, `wayland_hdr10_saturation_scale`.
- Fallback if the X11 path fails: patch the WSI layer's Wayland FIXME and
  build gamescope from source; or patch gamescope to drop the HDR metadata
  blob for SDR content (TV stays SDR for the UI).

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
- Keep `foyer-ctl` busybox-awk clean (POSIX sh + awk).

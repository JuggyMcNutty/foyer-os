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
override). It also enables `--hdr-itm-enabled` (SDR inverse tone map;
`HDR_ITM=no` to disable) and exposes `HDR_SDR_NITS` / `HDR_ITM_TARGET_NITS`
tuning knobs.

`foyer-ctl display modes` reports the EDID's HDR capability (`hdr=HDR10 ...`).

### KNOWN ISSUE: SDR UI washed out in HDR mode

With `--hdr-enabled`, the Foyer UI (SDR/BT.709) looks **washed out /
desaturated** on the TV. SDR mode looks correct.

- **Root cause:** gamescope outputs a 10-bit **BT.709** frame with an HDR
  static-metadata blob (all-zeros "SDR" metadata) for SDR content. The TV
  enters HDR mode (expects BT.2020) but receives BT.709 content → desaturated.
  gamescope only switches the output colorspace to **BT.2020** when the
  *content* is actually PQ (`frameInfo->outputEncodingEOTF == EOTF_PQ`); our
  SDR UI is `EOTF_Gamma22`, so it stays BT.709.
- **Tried, no fix:** `--hdr-itm-enabled`, `wayland_hdr10_saturation_scale=1.2`.
  The issue is the color *gamut* (BT.709 vs BT.2020), not luminance/saturation.
- **Chosen direction (pending):** make Foyer output true **HDR10_PQ** via a
  Vulkan HDR pipeline (sRGB → BT.2020 PQ conversion), so gamescope sets
  BT.2020 and the TV renders it correctly. Foyer currently uses SDL3
  `SDL_Renderer` (SDR 2D); this means a Vulkan HDR render path.
- **Alternative:** patch gamescope to not send the HDR metadata blob for SDR
  content (TV stays SDR for the UI, enters HDR only for real HDR video).
  gamescope is an Alpine package (3.16.23 on the box); patching means building
  it from source.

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

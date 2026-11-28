# HP EliteDesk 705 G5 (AMD) — Hardware Facts

> Source of truth for the box at `192.168.1.184` (ssh: `root@192.168.1.184`).
> Verified 2026-11-28 (fresh foyer-os image, first boot from internal NVMe).
>
> Replaces the GEOMARK Geobook 240 as the primary box (see
> [hardwarefacts.md](hardwarefacts.md) for the geobook, which moves to spare).

## TL;DR

**HP EliteDesk 705 G5 Desktop Mini** — AMD Ryzen 5 PRO 3400GE (Renoir, Zen 2 +
Radeon Vega 7 iGPU, RDNA), 16 GB RAM, 256 GB NVMe, 4× DisplayPort 1.4.
**First foyer-os box with a real HDR10 link** (DP 1.4: 4K60 4:4:4 + HDR metadata;
the geobook's HDMI 1.4 could not do HDR at all).

- **CPU:** Ryzen 5 PRO 3400GE — 4 cores / 8 threads, Zen 2, AVX2
- **GPU:** Radeon Vega 7 (Renoir, `1002:15d8`) — RDNA, amdgpu `radeonsi`
- **RAM:** 16 GB DDR4 (13.6 GiB visible)
- **Storage:** 256 GB NVMe (Micron `1c5c:1327`, 238.5 GB) — `nvme0n1`
- **Display:** 4× DP 1.4 (DP-1…DP-4); 4K60 + HDR10 (ST.2084) verified to the TOSHIBA TV over DP-4 → HDMI (adapter)
- **Audio:** HDA with HDMI/DP codec (Raven/Raven2/Fenghuang) + analog codec
- **Network:** Realtek RTL8168/8169 GbE (`r8169`) — `eth0`
- **Boot:** UEFI, systemd-boot, Alpine `linux-lts` 6.18.65
- **Hostname:** `renoir`

## Identity / DMI

| Field | Value |
|---|---|
| Product | HP EliteDesk 705 G5 Desktop Mini |
| Board | `8619` |
| Serial | `MXL01628J1` |

## CPU & RAM

- AMD Ryzen 5 PRO 3400GE w/ Radeon Vega Graphics — Renoir, 7 nm, 4C/8T, AVX2
- 16 GB DDR4 (~13.6 GiB visible), 2 GB swapfile
- Idle temp ~30 °C (thermal_zone0)

## Graphics

- Radeon Vega 7 (Renoir), PCI `0000:0a:00.0` (`1002:15d8`), amdgpu/radeonsi
- 4× DisplayPort connectors (DP-1…DP-4); no HDMI port on the rear I/O tested
- **HDR verified 2026-11-28:** 4K60 + HDR10 (ST.2084) to the TOSHIBA TV over
  DP-4 → HDMI (adapter) — kernel transmits HDR10 static metadata infoframes
  (`dmesg: HDR SB:01 1a 02 00 ...`), 10-bit (XR30) link at 594 MHz. Also verified
  with the AOC 28E850.HDR dummy plug.
- VAAPI: `radeonsi` (mesa-va-gallium) — the AMD default; no pin needed
- session.sh enables `--hdr-enabled` automatically when the connected display's
  EDID advertises HDR (`HDR=auto` in session.conf; `yes`/`no` to override), plus
  `--hdr-itm-enabled` (SDR inverse tone map; `HDR_ITM=no` to disable) and
  `HDR_SDR_NITS` / `HDR_ITM_TARGET_NITS` tuning knobs

## Display test results

| Link | Result |
|---|---|
| DP-4 → HDMI (new TV port), TOSHIBA 52" | 4K60 (594 MHz), **HDR10 + HLG + Dolby Vision + HDR10+** in EDID ✓ |
| DP-4 → HDMI (old TV port), TOSHIBA 52" | 4K30 only, **no HDR metadata** in EDID — use the new port |
| DP-4, AOC28E850.HDR dummy plug | 4K60 4:4:4, HDR10 (ST.2084) infoframes on the wire ✓ |

## TOSHIBA 52" TV (the "4K monitor")

- EDID: `TSB/48`, made 2022-w20, 115×65 cm (52")
- **Two different HDMI ports:** the **new** port is HDMI 2.0 (SCDC, 600 MHz char
  rate, 4K60 @ 594 MHz, HDR10/HLG/DV/HDR10+); the **old** port is HDMI 1.4-class
  (4K30, no HDR metadata). Plug into the new port for HDR.
- Preferred 3840x2160@30, native 3840x2160@60; 4:4:4 8-bit at 4K60, 4:2:0 for
  10-bit 4K60 (HDR)
- The user's Steam Deck reports/uses HDR on this TV, confirming real HDR support

## Known issue: SDR UI washed out in HDR mode

- **Symptom:** with `--hdr-enabled`, the Foyer UI (SDR/BT.709 content) looks
  washed out / desaturated on the TV. SDR mode (no HDR) looks correct.
- **Root cause:** gamescope outputs a 10-bit **BT.709** frame with an HDR static
  metadata blob (all-zeros "SDR" metadata) for SDR content. The TV enters HDR
  mode (expects BT.2020) but receives BT.709 content → desaturated. gamescope
  only switches the output colorspace to BT.2020 when the *content* is PQ.
- **Tried (no fix):** `--hdr-itm-enabled` (inverse tone map),
  `wayland_hdr10_saturation_scale=1.2` (gamut expansion). Both are tone/saturation
  tweaks; the issue is the color gamut (BT.709 vs BT.2020), not luminance.
- **Chosen direction:** make Foyer output true HDR10_PQ (Vulkan HDR pipeline +
  sRGB→BT.2020 PQ conversion) so gamescope sets BT.2020 and the TV renders it
  correctly. Alternative: patch gamescope to not send the HDR metadata blob for
  SDR content (TV stays SDR for the UI, HDR for real video). See AGENTS.md.

## Audio

- `Raven/Raven2/Fenghuang HDMI/DP Audio` — digital stereo to the DP sink (the TV/monitor)
- `Family 17h/19h HD Audio` — analog codec (front jack)
- PipeWire routes via `foyer-ctl audio output/restore` (DP digital by default)

## Network

- `eth0` = Realtek RTL8168/8169 GbE (`r8169`), PCIe, DHCP on 192.168.1.0/24
- Currently `192.168.1.184`
- The Realtek combo card (`05:00.x`) also exposes untested comms/USB functions;
  Wi-Fi/BT not used (profile `WIFI=no BT=no`)

## Storage

| Device | What | Layout / size |
|---|---|---|
| `/dev/nvme0n1` | Micron 256 GB NVMe (`1c5c:1327`) | p1: 256 MB FAT `/boot` (FOYER-ESP) · p2: 238.2 GB ext4 `/` |

## Constraints to design around

1. **DP-only box** — the TV is reached via a DP→HDMI adapter on DP-4; use the
   TV's **new** HDMI port (HDMI 2.0, HDR) not the old one (HDMI 1.4, no HDR)
2. **HDR is display-gated** — session.sh checks the EDID; an SDR display gets an
   SDR session automatically
3. **SDR UI washed out in HDR mode** — known gamescope SDR-on-HDR gamut issue;
   see the "Known issue" section above and AGENTS.md
4. **musl/Alpine** — glibc-only binaries (AppImages, Steam) need extra work

## Verification

```sh
ssh root@192.168.1.184 'grep -m1 "model name" /proc/cpuinfo; nproc; free -h'
ssh root@192.168.1.184 'foyer-ctl display modes | head -20'   # hdr= line
ssh root@192.168.1.184 'dmesg | grep "HDR SB" | tail -2'      # HDR10 infoframes
ssh root@192.168.1.184 'lsblk; df -h /; cat /sys/class/thermal/thermal_zone*/temp'
```

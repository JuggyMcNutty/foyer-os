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
- **Display:** 4× DP 1.4 (DP-1…DP-4); 4K60 4:4:4 + HDR10 (ST.2084) verified over DP-4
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
- **HDR verified 2026-11-28:** with the AOC 28E850.HDR dummy plug on DP-4,
  `gamescope --hdr-enabled` at 3840x2160@60 — kernel transmits HDR10 static
  metadata infoframes (`dmesg: HDR SB:01 1a 02 00 ...`), BT.2020 10-bit 4:4:4
- VAAPI: `radeonsi` (mesa-va-gallium) — the AMD default; no pin needed
- session.sh enables `--hdr-enabled` automatically when the connected display's
  EDID advertises HDR (`HDR=auto` in session.conf; `yes`/`no` to override)

## Display test results

| Link | Result |
|---|---|
| DP-4, AOC28E850.HDR dummy plug | 4K60 4:4:4, HDR10 (ST.2084) infoframes on the wire ✓ |
| DP-4, test monitor | (verify when connected — preferred 2560x1440@60, 4K60 available) |
| TOSHIBA 52" TV | **untested — its EDID advertises no HDR metadata; HDR likely limited there** |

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

1. **No HDMI port used** — DP only (or DP→HDMI adapter for the TV; the TOSHIBA
   TV may not do HDR regardless, see Display test results)
2. **HDR is display-gated** — session.sh checks the EDID; an SDR display gets an
   SDR session automatically
3. **musl/Alpine** — glibc-only binaries (AppImages, Steam) need extra work

## Verification

```sh
ssh root@192.168.1.184 'grep -m1 "model name" /proc/cpuinfo; nproc; free -h'
ssh root@192.168.1.184 'foyer-ctl display modes | head -20'   # hdr= line
ssh root@192.168.1.184 'dmesg | grep "HDR SB" | tail -2'      # HDR10 infoframes
ssh root@192.168.1.184 'lsblk; df -h /; cat /sys/class/thermal/thermal_zone*/temp'
```

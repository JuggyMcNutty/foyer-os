# Live TV / IPTV on foyer-os (EliteDesk 705 G5): research result, 2026-12-17

**Recommendation:** (1) Jellyfin Live TV on the existing server, watched in the existing jellyfin-desktop. (2) An mpv-native Live TV tile on the box, fed by the same channel list. Dedicated IPTV apps are not worth packaging for musl now.

Web research only. "Measured" means fetched or probed from the dev container on 2026-12-17. Nothing was run on the box.

## (a) Client options

| Option | Stack | Latest release | M3U / Xtream / XMLTV | Catch-up, DVR | Remote only (arrows, Enter, Back) | Alpine 3.24 (musl) | Fit |
|---|---|---|---|---|---|---|---|
| **Jellyfin Live TV in jellyfin-desktop** (installed) | Server .NET + jellyfin-ffmpeg; client Qt6 WebEngine + libmpv | Server v12.4, 2026-10-26, latest on GitHub.[19] Client on the box v2.1.0-pre2, 2026-11-20.[138] | M3U yes, XMLTV yes, Xtream not in core.[1][2] | DVR yes (Recordings, Schedule, Series tabs).[141] Catch-up only through a plugin.[6] | Yes: TV layout with Programs, Guide, Channels tabs.[141] Arrows, Enter, Esc/Backspace are mapped.[10] No channel up/down: `channelUp` is just `nextTrack` of the play queue.[8] | Nothing to install on the box. Server package is 10.11.11 in 3.24 and 12.3 in edge.[23][33] | **#1** |
| **mpv 0.41 with built-in `select.lua`** (uosc optional) | C + Lua | mpv 0.41.0-r2 in community.[30] uosc 5.13.0, 2026-08-03.[40] | M3U yes, but only the `#EXTINF` title is read; `tvg-*`, `group-title` and `#EXTVLCOPT` are ignored.[105] No XMLTV. | No (only `--stream-record`).[102] | Yes: `select-playlist` list with Up/Down/PgUp/PgDn/Enter.[127] uosc menus use up/down/enter/bs/esc.[39] `playlist-next` / `playlist-prev` give zapping.[129] | mpv packaged.[30] uosc is not packaged; vendor its release zip.[153][39] | **#2** |
| mpv add-on scripts | Lua | `jonniek/mpv-playlistmanager`: 713 stars, last push 2026-03-16, needs mpv 0.39.[160] `gthreepw00d/mpv-iptv`: last commit 2020-12-30.[41] `melody0709/MPV-IPTV-Player`: patched uosc 5.12, 1 star.[42] `chencl/mpv-epg-ui`: 0 stars, 2026-12.[43] | playlistmanager: playlist only.[160] External XMLTV in the last two.[42][43] | Catch-up in MPV-IPTV-Player.[42] | playlistmanager: Up/Down/PgUp/PgDn/Enter while its list is shown.[160] `iptv.lua`: Up/Down, type to search, Enter.[41] `epg_ui`: now/next overlay, Tab opens a guide, arrows and Enter.[43] | Single Lua files. Only playlistmanager is established; the three IPTV scripts are tiny, unproven projects. | playlistmanager optional; the rest as reference for own Lua |
| Fred TV (was Open TV) | Tauri 2 + Angular; plays through an external mpv.[49][44] | v1.9.1, 2026-01-19; last commit 2026-04-20.[45] | M3U yes, Xtream yes.[44] EPG added in v1.3.0; an external XMLTV URL (needed for plain M3U) is still an open request.[48][47] | Catch-up, record while watching.[45][44] | Yes, built for it: arrows/Tab, Backspace/Esc, "Control the UI from a TV remote".[44] | No Alpine package.[162] Flathub `dev.fredol.open-tv`.[50] Its Flatpak is reported crashing on Alpine 3.21 (open).[46] A source build was not attempted: webkit2gtk-4.1 is in community, tauri-cli only in edge/testing [unverified on musl].[26][29] | Best app UX, high packaging risk |
| IPTVnator | Electron; experimental embedded mpv (`--wid`, X11 only).[51][53] | v0.26.0, 2026-12-10.[52] | M3U, Xtream, Stalker; XMLTV and catch-up on desktop only.[51] | Catch-up yes.[51] | No: command palette and shortcuts, arrows seek and change volume. The D-pad layer exists only in its Android/TV shells.[54][51] | No Alpine package.[163] Electron is only in edge/testing.[22][154] Ships AppImage, deb, rpm, snap and a `.flatpak` bundle, not on Flathub.[52][152] | No |
| Megacubo | Electron.[80] | v17.8.2, 2026-12-09.[55] | M3U yes, XMLTV per list.[64] Xtream is not documented. | Recording is a paid add-on.[65] | Yes: arrows, Enter, Back/Esc documented.[63] | No Alpine package.[164] Only AppImage, Snap, `.flatpak` bundle, tar.gz; not found on Flathub.[55][152] "Community mode" shares unmoderated playlist URLs.[65] | No |
| Hypnotix | Python + GTK/xapp + libmpv.[36][21] | 5.13, 2026-12-14.[37] | M3U yes, Xtream yes.[36] No EPG; requests open since 2021.[38] | No | Desktop GTK UI; no remote mode documented [unverified]. | Only edge/testing, stale 3.5 built in 2023.[21] Not found on Flathub.[152] | No |
| yuki-iptv | Python + PyQt + libmpv.[61] | Upstream repo removed; the Flathub app is marked end-of-life at 0.0.19 (2025-06-16).[61][56] Community fork v261128.0, "early testing".[62][61] | M3U/XSPF, Xtream, XMLTV/JTV.[61] | Recording and catch-up.[61][56] | Desktop Qt UI [unverified]. | No Alpine package; runs from source.[165][61] The fork itself warns about malicious lookalike forks.[61] | No |
| TVHeadend (needs a client) | C server.[151] | 4.3 git snapshots; Alpine `4.3_git20260214`.[20] | IPTV, ATSC and HDHomeRun inputs; XMLTV grabbers.[69][70] Exports `playlist/channels.m3u` and `xmltv/channels`.[1] | Recorder built in.[69] | No 10-foot client without Kodi. TVHplayer is a desktop app.[82][57] Jellyfin plugin v15, 2026-09-09, built for server 12.0.[84][159] | Community package.[20] | Backend only |
| EngPlayer | Python + GTK4/libadwaita + GStreamer.[83] | 0.1.8, 2026-10-20.[58] | M3U, Xtream, XMLTV.[83] | Catch-up, scheduled recording.[83] | Desktop GTK UI; remote use not documented [unverified]. | No Alpine package.[166] Flathub `io.github.falldaemon.engplayer`; upstream strongly recommends the Flatpak.[58][83] | No |
| nodecast-tv in Chromium kiosk | Node.js web app.[81] | v2.2.8, 2026-11-02.[81] | M3U, Xtream, EPG grid.[81] | No | Not documented [unverified]. | In Chrome, HEVC and AC-3/E-AC-3 need server transcoding.[81] | No |

### Jellyfin Live TV: capabilities and known problems

- Tuners: HDHomeRun (auto-discovered) and M3U are built in; more only through plugins.[2] Guide: XMLTV or Schedules Direct, not both.[1]
- M3U tuner options: File or URL, User agent, Simultaneous stream limit (0 = unlimited), Auto-loop live streams.[1] Also Allow stream sharing, Allow fMP4 transcoding container, Ignore DTS, Read input at native frame rate, Fallback max stream bitrate.[11]
- The parser reads `tvg-id`/`channel-id`, `tvg-chno`, `tvg-name`, `tvg-logo`, `group-title`; it has no `#EXTVLCOPT` handling.[13] Guide matching order in source: channel id, then `tvg-id`, then channel number, then normalised name; a manual mapping overrides the first three.[157]
- **Slow channel start.** Open since 2023, still reported in 2026: the server waits, probes, then remuxes; 3 to 30 s reported.[5] A PR that relays opened HTTP live streams for direct play is open.[14]
- **Direct play vs remux.** 12.0: "HDHomeRun tuners will now direct play on clients that support it. M3U tuners will no longer direct play and will instead default to remuxing."[3] In source, an M3U channel may direct play only with stream limit 0 and looping off; 12.4 also excludes `.m3u8`/`.mpd` URLs, 10.11.11 does not.[140][139]
- **Interlaced MPEG-TS judders after the HLS remux.** Open; reported with Jellyfin Desktop; "Ignore DTS" does not fix it.[4]
- **jellyfin-desktop bugs with M3U tuners, all open:** direct play fails and asks to transcode (#331); 1 to 2 min load (#847).[134][135] 404 on every HLS segment on server 10.11.11 (#1221).[133] 12.4 stops handing manifests to the client because their relative segment URIs "do not resolve against the Jellyfin url"; one user still reported the failure on 2026-12-15 with desktop 2.1.0 and server 12.4, logs pending.[140][133] Bad frame rate with M3U; the reporter saw it better with the TVHeadend plugin (#751).[136]
- **Schedules Direct native provider gets accounts blocked.** The 12.0 notes say the EPG "now honors SchedulesDirect API error codes, preventing lockouts".[3] SD still says all Jellyfin versions "including 12.5" have bugs and "Your IP probably will be blocked" (the newest release found is 12.4).[94][19] A report of a new ban on 12.0 is open and confirmed.[146] SD's advice: disable the native grabber and import XMLTV instead.[99]
- **"Simultaneous stream limit" is not honoured** (open, confirmed, still in 12.1).[147]
- **HDHomeRun regressions on 12.x:** fatal player error after upgrade, also reported on 12.4.[148] With the default 1 GB probesize a transcode can sit probing for 20+ minutes (measured there on an ATSC 3.0 channel).[149]
- **Xtream.** The Kevinjil plugin targets ABI 10.11 (v0.8.1, 2025-12-07) and has an open "Project Dead" issue.[15][18][16] Jellyfin 12 requires plugins rebuilt for .NET 10, and that support is still an open PR upstream.[3][17] A 3-star fork targets 12.0.[150] The plugin README warns that provider credentials leak through published remote paths.[6]
- **TVHeadend as the backend.** Jellyfin's docs recommend the plugin over the M3U/XMLTV export, which "requires more CPU processing".[1]
- **Channel count.** No hard limit found [unverified]. The guide renders 500 channels per page.[125]
- **Transcoding.** Not expected with this client: libmpv decodes the usual broadcast codecs, so the server should only remux [unverified until a channel's playback info is checked].[120]
- **Deinterlacing in jellyfin-desktop is a yes/no setting** passed to mpv, with no `auto`.[123][124] A request for automatic or hotkey deinterlacing is open.[137]
- A key can be bound to the web client's `guide` or `livetv` command through an inputmap file in the profile data dir (read from source, untested).[9][142]

### Middleware

| Tool | What it solves | Status |
|---|---|---|
| Dispatcharr | Imports M3U and Xtream, filters and numbers channels, auto-matches EPG (XMLTV, Schedules Direct, dummy), failover; outputs M3U, XMLTV, Xtream API or an emulated HDHomeRun. Docker.[74][126] | v0.34.1, 2026-11-17, very active.[75] |
| iptv-proxy | One Go binary. Hides provider credentials, serves `get.php`, `player_api.php`, `xmltv.php`, `iptv.m3u`, regex filters, shares one provider connection between players, optional HDHomeRun emulation. No channel editor, no EPG mapping.[78] | v4.7.3, 2026-11-09.[79] |
| m3u-editor | Playlist and EPG editor (XMLTV, Schedules Direct), Xtream API output, proxy. Docker.[76] | v0.14.10, 2026-12-16.[77] |
| Threadfin | xTeVe fork: merge, filter, map M3U + XMLTV, tuner count.[71] | 1.2.37, 2025-09-11; stale since.[72] |
| xTeVe | The original. | Last release 2021-03-29.[73] |
| tuliprox | Rust playlist processor and proxy (M3U, Xtream, HDHomeRun).[88] | v3.3.0, 2026-04-02.[88] |
| TVHeadend | Full backend: IPTV and tuners, EPG, recorder; native Alpine package.[69][20] | Active.[151] |
| ErsatzTV, Tunarr | Not provider middleware: they build channels from your own library.[85][87] | ErsatzTV "legacy" v26.16.0, 2026-12-12; a separate `ErsatzTV/next` repo is in active development.[86][158] |

### Where channels and guide data come from

- **iptv-org.** Main list `index.m3u`, US list `countries/us.m3u`.[110][111] Their legal position: "user-submitted links to publicly available video stream URLs, which to the best of our knowledge have been intentionally made publicly by the copyright holders".[110] No VOD, no Xtream links.[112]
- Measured on the US list: 1,538 channels, 1,522 HLS; 130 labelled Geo-blocked, 87 Not 24/7; 210 are Pluto streams behind the `jmp2.uk` redirector.[109] 71 of 80 random channels returned a manifest, so about 11 % were dead.[109] One "Bloomberg TV" entry points at a bare `IP:8080` host, so not every link is a broadcaster CDN.[109]
- Seven US news channels probed with ffprobe: six answered, all HLS with H.264 and AAC stereo, top variants 720p to 1080p at 29.97 or 30 fps; the frames decoded from each first variant were progressive.[109]
- **Guide for iptv-org.** The playlists name `x-tvg-url="https://epg.kanya.io/us/guide.xml.gz"`.[109] Measured: 1,401 channels, about 3 days, and only 389 of the 1,538 US `tvg-id`s match (25 %).[116] Who runs that host is unverified. `iptv-org/epg` is a Node/Docker grabber toolkit, not a hosted guide.[113]
- **Pluto, Samsung TV Plus, Plex, Roku, Tubi.** The services are free and legal in their own apps; the playlists are unofficial. i.mjh.nz removed its playlists after a Warner Bros. Discovery DMCA notice in 2024 and now publishes only XMLTV.[89][108]
- Pluto made account login mandatory in early 2026, which broke the generators.[90][91] `maddox/pluto-for-channels` is archived.[132]
- `BuddyChewChew/app-m3u-generator` still rebuilds lists daily through `jmp2.uk`.[93] Measured: 4 of 4 sampled Pluto, Samsung, Plex and Roku manifests resolved; Tubi 1 of 4 (HTTP 403).[93]
- streamlink has a `pluto` plugin and is in Alpine community.[156][35] It broke and was fixed in March 2026.[92]
- **EPG.** Schedules Direct: US$35/year, 7-day trial, and a native XMLTV service announced 2026-12-13.[94] Alpine's `xmltv` ships `tv_grab_zz_sdjson`.[100]
- epg.pw hosts `epg_US.xml.gz` (23 MB, last modified 2026-12-18).[117] The site says its data is processed "without any manual participation".[97]
- `jef/zap2xml` scrapes `tvlistings.gracenote.com/api/grid`, up to 15 days.[114][115]
- **Antenna.** HDHomeRun is native in Jellyfin; in Docker it needs host networking.[2] The device also serves `lineup.m3u` and `http://IP:5004/auto/v<channel>` for mpv.[96] Its XMLTV API gives 2 days free, 14 with a DVR subscription; the DeviceAuth token is valid 16 to 24 h and must be re-read from the tuner for each download, so it needs a small fetch script rather than a fixed URL.[95]
- ATSC 3.0 audio is AC-4. Stock FFmpeg has no AC-4 decoder, so mpv on the box most likely cannot decode it; jellyfin-ffmpeg carries a decoder patch.[120][131] Encrypted 3.0 channels do not play in Jellyfin.[130]
- **Paid providers, formats only.** Either an M3U URL (`tvg-id`, `tvg-name`, `tvg-logo`, `group-title`, guide in `url-tvg`/`x-tvg-url`) or Xtream Codes: host, username, password.[78] Xtream endpoints: `player_api.php`, `get.php?username=…&password=…&type=m3u_plus&output=ts`, `xmltv.php`; streams are continuous `.ts` or HLS `.m3u8`.[78] Some providers disable `get.php`; iptv-proxy can rebuild the playlist from the API (`--xtream-api-get`).[78] "An IPTV account allows a few connections at a time, often a single one."[78]

### Playback on a TV

- **Deinterlacing.** mpv: `--deinterlace=<yes|no|auto>`, default `no`; `auto` acts only on frames flagged interlaced.[102] On VA-API surfaces mpv inserts `vavpp` with `deint=motion-adaptive`; on software frames it inserts `bwdif` in `send_field` mode.[104][103] Mesa's VA frontend implements bob, weave and motion-adaptive.[106]
- So try `hwdec=vaapi` with `deinterlace=auto` first, and fall back to `hwdec=vaapi-copy` (bwdif on the CPU).[102] Not tested on the Renoir box.
- **59.94 on 60 Hz.** `--video-sync=display-resample` removes the periodic repeated frame; its speed change is capped at 1 % by default.[102] In jellyfin-desktop the same switch is "AV Sync Mode: Resample" (default Audio).[124]
- **50 Hz content.** Switch the output to 50 Hz, or use `--interpolation`.[102] Local risk, read from `session/mpv/refresh-switch.lua`: it keys on `container-fps`, so a 25 fps interlaced stream asks gamescope for a 25 fps cap at 50 Hz, which would halve bob-deinterlaced output. US 29.97i is not affected (no switch at 60 Hz).
- **Reconnect.** mpv already sets `reconnect=1` and `reconnect_delay_max=7`.[119] Add `reconnect_streamed`, `reconnect_on_network_error`, and for endless TS `reconnect_at_eof`, through `--stream-lavf-o`.[118][102] For HLS, `seg_max_retry` (default 0) through `--demuxer-lavf-o`.[145][102]
- **Buffer.** `--cache=yes`, `--demuxer-max-bytes`, `--cache-pause-wait`, `--network-timeout` (default 60 s).[102] `--loop-playlist=force` keeps retrying failed entries; `--ytdl=no` skips the yt-dlp fallback on dead URLs.[102]
- **Audio.** FFmpeg decodes AC-3, E-AC-3, AAC-LATM and MP2, so libmpv plays them without transcoding.[120] Passthrough: `--audio-spdif=ac3,eac3`.[102] jellyfin-desktop has matching passthrough settings.[124]

## (b) Ranked recommendation

Decision rule: set up option 1 and run its acceptance test. If it fails, make the Live TV tile option 2 and keep Jellyfin for the guide and recordings only.

Inputs by source type, the same for both options:

| Source | Channel list | Guide (XMLTV) |
|---|---|---|
| HDHomeRun (antenna) | Jellyfin's native tuner.[1] For mpv, the tuner's `lineup.m3u`.[96] | HDHomeRun XMLTV API through a fetch script.[95] Or the Schedules Direct XMLTV service, or `zap2xml`.[94][114] |
| Paid provider | The provider's M3U URL; for Xtream, `get.php?username=…&password=…&type=m3u_plus&output=ts`.[78] Filter a large list through Dispatcharr or iptv-proxy first.[74][78] | The provider's XMLTV; for Xtream, `xmltv.php`.[78] |
| Free legal channels | A hand-picked subset of the iptv-org US list, or the unofficial FAST lists.[111][93] | iptv-org's `x-tvg-url` guide (25 % match measured).[116] The FAST lists name i.mjh.nz XMLTV files in their header; match rate not measured.[93][108] |

### 1. Jellyfin Live TV, existing server and existing client

Why first: it is the only option with a real guide grid and recordings that needs no new software on musl, and the remote already drives it. It is also the natural home for an HDHomeRun. Its open bugs are real, so the acceptance test below decides.

On the server:
1. Note the version, 10.11.x or 12.x. Direct play, plugin support and HDHomeRun behaviour differ.[3][139]
2. Dashboard, Live TV, Tuner Devices, "+".[1]
   - HDHomeRun: "Detect My Devices", or add the tuner manually.[1][2]
   - M3U (provider URL, Xtream `get.php` URL, or middleware output): set File or URL, a User agent if the provider needs one, leave Auto-loop off.[1] An Xtream login needs no plugin this way; its guide is the `xmltv.php` URL.[78]
   - On 10.11 with `.m3u8` channels, set Simultaneous stream limit to 1 or more. In source that turns direct play off, which is what 12.4 does by itself for manifests, and should avoid the #1221 failure (derived from source, untested).[139][140][133]
3. For a large list, put Dispatcharr (Docker, on the server host) or iptv-proxy in front, pick channels and match EPG there, then add its HDHR or M3U URL as the tuner.[126][78] Test both tuner types; each has open bugs.[4][148] Without Docker, TVHeadend is the packaged alternative.[20]
4. TV Guide Data Providers: add XMLTV by URL.[1] Do not use the native Schedules Direct provider.[94][146] Fix leftovers with "Map Channels", then refresh guide data.[1]
5. Keep the lineup to a few hundred channels at most.[125]

On the box:
6. No packages. In jellyfin-desktop turn "Deinterlace" on only if the source is interlaced.[124]
7. Point the Live TV tile at jellyfin-desktop. v2.1.0-pre2 has no option to start on the Live TV page.[143]
8. Optional: an inputmap file binding a spare remote key to `guide`.[142][9]
9. Acceptance test, about 30 minutes: start time, ten channel changes, one 1080i channel (judder, deinterlace), one HLS and one TS channel, guide by remote only, a 5-minute recording.

### 2. mpv-native Live TV tile

Why second: fastest zapping, robust playback, every piece checked against the mpv 0.41 manual, and nothing to package. It has no guide grid and no recordings unless you write them.

1. Channel list: one M3U of a few hundred entries at most. Use the provider URL, the middleware output, TVHeadend's `playlist/channels.m3u`, or the HDHomeRun `lineup.m3u`.[1][96] mpv shows only the `#EXTINF` title, so curate upstream.[105]
2. Packages: none, `select.lua` is built in.[127] Optional uosc 5.13.0: unpack `uosc.zip` into the mpv config dir and `uosc.conf` into `script-opts`.[39] Optional `playlistmanager.lua`: its README example `RIGHT playlist-next ; script-message playlistmanager show playlist` shows the list after each zap.[160]
3. A separate config dir passed with `--config-dir`.[102] In its `mpv.conf`: `hwdec=vaapi`, `deinterlace=auto`, `ytdl=no`, `loop-playlist=inf`, `stream-lavf-o=reconnect_streamed=1,reconnect_on_network_error=1`.[102][118]
4. Raise `font_size` (default 24) in `script-opts/console.conf` for TV distance.[128] The list shows each entry's `#EXTINF` title.[161]
5. `input.conf`, with key names from mpv's own file: `UP playlist-prev`, `DOWN playlist-next`, `ENTER script-binding select/select-playlist`, `ESC quit`, `BS quit`.[144][127] With uosc: `ENTER script-binding uosc/playlist`.[39]
6. Today's placeholder has the defaults: Enter is next, Up/Down seek 60 s, Esc only leaves fullscreen.[144]
7. Load the two existing foyer scripts with `--script`.[102] Check the 25i point above first. Keep `foyer-app` as a wrapper like the `jellyfin` case, not `exec mpv`, so the refresh rate and GPU clock are reset after a kill (project `session/bin/foyer-app`, AGENTS.md).
8. Guide: none. Either keep the guide in Jellyfin (option 1) and use mpv for zapping, or write a now/next overlay in Lua; `chencl/mpv-epg-ui` shows the shape.[43]

Neither option alone gives both a guide grid and channel up/down; together they do. Both can share one backend (Dispatcharr, iptv-proxy or TVHeadend), so the second is also the fallback if the first fails its test. If the source turns out to be a short list of free HLS channels and no guide is wanted, do option 2 alone. Revisit Fred TV only if the source is Xtream and catch-up or VOD on the TV matters; that needs a source-build spike on musl first.

## (c) Ask the user before setup

1. Source: paid provider, free channels, or antenna? For a provider: an M3U URL, or Xtream host/username/password?
2. Provider details: EPG URL, `ts` or `m3u8` output, allowed connections, required User-Agent, catch-up offered and wanted, VOD wanted on the TV?
3. Antenna: which HDHomeRun model, ATSC 1.0 or 3.0, and the ZIP code for the guide?
4. How many channels on the TV: a curated favourites list or the whole lineup? Any 50 Hz (non-US) channels?
5. Guide: full grid, or is now/next enough? Recordings or pause/timeshift needed?
6. Jellyfin server: version, OS, Docker available, transcoding hardware, other clients that should get Live TV?
7. Which matters more: fast channel changes or the guide?
8. Audio: TV speakers or an AVR (passthrough)?
9. Is US$35/year for Schedules Direct acceptable?
10. Which remote keys are free for Guide and channel list?

## (d) Open risks

- Jellyfin's Live TV path has open bugs on exactly this client; option 1 may fail its test.[133][134][4]
- A one-connection account: Jellyfin does not enforce its own limit.[147] Whether a probe plus playback opens two provider connections is unverified.
- Interlaced channels: VA-API motion-adaptive on this GPU is untested; the 25i cap in `refresh-switch.lua` is untested.
- 60 fields/s deinterlaced and scaled to 4K under the HDR composite may need more GPU clock than `profile_standard` (AGENTS.md measured only 24 fps film). Untested.
- Free sources rot (about 11 % dead in the sample) and guide coverage is thin (25 %).[109][116]
- FAST playlists are unofficial, have drawn a DMCA takedown, Pluto has already broken them once, and most depend on the third-party `jmp2.uk` redirector.[89][90][93]
- Schedules Direct can block the server's IP if the native provider is enabled.[94]
- ATSC 3.0: AC-4 audio and encryption.[120][130]
- mpv option: no channel groups, no guide, long lists unusable. `#EXTVLCOPT` user-agent lines are ignored by mpv and by Jellyfin.[105][13]
- Packaging an app later: flatpak and gcompat exist in Alpine, but Flatpak in a root gamescope session is untested, and Fred TV's Flatpak already fails on Alpine.[24][31][46]

## Not verified

- Anything on the box itself, beyond the short trial below.
- Automatic remote-key navigation quality of Jellyfin's guide beyond what the source shows (TV-layout focus code exists).[125]
- Whether the uosc helper binary runs on musl (not needed for the playlist menu, as far as the README shows).[39]
- That streamlink 8.4.0 in Alpine 3.24 contains the March 2026 Pluto fix.[35][92]
- Hypnotix, EngPlayer, yuki-iptv and nodecast-tv behaviour with a remote.
- How well the i.mjh.nz guides match the FAST playlists.

## Trial on the box, 2026-12-17

Server 10.11.5, jellyfin-desktop 2.1.0-pre2, 4K60 HDR session at 700 MHz. The user added the iptv-org US playlist as M3U tuner, `https://epg.kanya.io/us/guide.xml.gz` as XMLTV provider and a recordings folder. Channels were started with the server's "play on this device" command (`ApiClient.sendPlayCommand` from the app's own web session, through DevTools), not with the remote. The trial was cut short after 8 minutes: the user was at the TV and the commands reached their session.

- Imported: 1,538 channels (Jellyfin also takes the `[Geo-blocked]` and `[Not 24/7]` entries that the mpv tile leaves out), 437 with a programme on now; the latest programme in the guide starts 12-19 06:30 UTC.
- **NBC News NOW played.** 1920x1080 H.264 at 30 fps, VA-API decode, 29.97 fps on screen with every frame held 2 refreshes. Path as the server reports it: direct play failed (`DirectPlayError`), then its HLS remux with video and audio copied. GPU time per frame at 700 MHz: 20 ms in jellyfin-desktop plus 11.5 ms for gamescope's HDR composite (Jellyfin stays HDR). A 60 fps channel has 16.7 ms per frame, so it should not fit; none was played.
- **Channel start is slow:** 25 s from the command to the picture for NBC News NOW (9 s until the stream URL, 16 s more until the first frame), 19 s for At Home with Family Handyman (720p). The tuner's "Simultaneous stream limit" was not read.
- ABC News Live 1: no picture 32 s after the command, when the next command cancelled it. The mpv tile played this channel the same evening.
- Stadium: the server answered HTTP 500 for the stream.
- The web client logged `Uncaught Error: player cannot be null` twice: when Stadium failed while another channel was playing, and when a channel was stopped 4 s after it started.
- **User report: Jellyfin drew icons over other content in the Live TV tab.** Not reproduced and not captured: the one screenshot of that session (Programs tab, 4 s before a test command arrived) is clean. Whether it comes from the error above, from the test commands, from the guide data or from something else is open.
- **The box has no time zone (UTC).** The app's clock and every guide time are 6 h ahead of US Central. `foyer-ctl sys timezone/cycle` only knows UTC, New York, London and Berlin.
- **Guide feed** (the file itself, same evening): real listings for 432 of the 1,333 playlist channels the tile keeps (32 %), reaching 1.5 days ahead. 383 of the feed's 1,194 channels also carry one block of about three days named after the channel; Jellyfin shows those under "On Now" in place of the programme (all four cards on the screenshot).
- Not tested: the guide and channel changes by remote, a 60 fps or interlaced channel, a TS channel, recording. A timer for the programme then on CBS News 24/7 was created and could not be stopped or checked once the app was closed.

## The mpv tile as built (foyer-session r24)

Option 2 above was built as `foyer-app iptv` with `session/mpv/iptv.lua` and `session/mpv/iptv.conf`. Where it differs from the plan, and what the code reviews of 2026-12-18 changed:

- No separate config dir: mpv starts with `--no-config --include=iptv.conf`. The channel browser is our own script on mpv's `mp.input` select lists (groups, favourites, last channel), not `select.lua`'s playlist menu, and there is no `loop-playlist`.
- **Reconnect:** `reconnect_streamed=1` only. `reconnect_on_network_error` (point 3 above, and "Playback on a TV") is left out: it also repeats the first connection, each try with the whole `network-timeout`. A server that takes the connection and never answers then showed a black screen for 87 s before "No signal", against 15 s without the option (both measured in the sandbox, mpv 0.41.0). A stream that breaks off is still connected again (waits of 0, 1, 3 and 7 s).
- **The playlist is treated as untrusted.** Only protocols that mpv itself marks as safe network protocols are taken (http, https, rtmp, rtmps, rtsp, rtsps, rtp, srt, mms, mmsh). `udp://` is left out on purpose: mpv treats what arrives on a UDP port like a file the user opened, so whoever can send the box a datagram could make it read and write local files. Titles, group names, user agents and referrers lose their control characters and the bytes that never occur in UTF-8 (0xC0, 0xC1, 0xF5 to 0xFF), each replaced by a blank: the OSD of mpv 0.41 takes U+0092 as an escape code and U+0091 as the mark of an OSD symbol, that of mpv 0.40 (the Debian images) the bytes 0xFD and 0xFE as escape codes and 0xFF as that mark. Valid UTF-8 stays as it is. A line of more than 4096 bytes is not read, and the fetch stops at 8 MiB.
- **Keys:** while a list is open, mpv's console owns the keys and the pointer, so iptv.lua puts a key section of its own on top 0.1 s after the list opens: Back closes the list (a channel list reached through the group list then gives way to the group list again), OK chooses the highlighted row wherever the pointer is, and pointer movement is taken and does nothing (in the console the highlight follows a pointer that moves over a row, and an air mouse's pointer moves with the hand). In the first 0.1 s after a list has opened a key and the pointer still have the console's meaning. `window-dragging=no`, or an OK press with a moving pointer is taken for a window drag and lost.
- Proven in the sandbox with mpv 0.41.0 (`tests/iptv.sh`), not with the air mouse on the box: on 2026-12-18 the box still ran r23.

## Sources

[1] https://jellyfin.org/docs/general/server/live-tv/setup-guide — Live TV Setup Guide | Jellyfin
[2] https://jellyfin.org/docs/general/server/live-tv — Live Broadcast | Jellyfin
[3] https://jellyfin.org/posts/jellyfin-release-12.0 — Jellyfin 12.0 | Jellyfin
[4] https://github.com/jellyfin/jellyfin/issues/17788 — Live TV MPEG-TS → HLS remux causes non-monotonic DTS and visible video judder with -copyts / -avoid_negative_ts disabled · Issue #17788 · jellyfin/jellyfin · GitHub
[5] https://github.com/jellyfin/jellyfin/issues/9813 — Jellyfin taking a long time to start live TV playback. · Issue #9813 · jellyfin/jellyfin · GitHub
[6] https://github.com/Kevinjil/Jellyfin.Xtream — GitHub - Kevinjil/Jellyfin.Xtream: The Jellyfin.Xtream plugin can be used to integrate the content provided by an Xtream-compatible API in your Jellyfin instance. · GitHub
[8] https://github.com/jellyfin/jellyfin-web/blob/master/src/components/playback/playbackmanager.js — jellyfin-web playbackmanager.js (channelUp = nextTrack)
[9] https://github.com/jellyfin/jellyfin-web/blob/master/src/scripts/inputManager.js — jellyfin-web inputManager.js (channelup/channeldown/guide/livetv commands)
[10] https://github.com/jellyfin/jellyfin-desktop/blob/v2.1.0-pre2/resources/inputmaps/keyboard.json — jellyfin-desktop v2.1.0-pre2 keyboard input map
[11] https://github.com/jellyfin/jellyfin-web/blob/master/src/strings/en-us.json — jellyfin-web en-us strings (tuner option names and help texts)
[13] https://github.com/jellyfin/jellyfin/blob/master/src/Jellyfin.LiveTv/TunerHosts/M3uParser.cs — Jellyfin server M3uParser.cs
[14] https://github.com/jellyfin/jellyfin/pull/18673 — Jellyfin PR #18673 Relay opened HTTP live streams through the server for direct play (open)
[15] https://github.com/Kevinjil/Jellyfin.Xtream/blob/master/build.yaml — Jellyfin.Xtream build.yaml (targetAbi 10.11.0.0)
[16] https://github.com/Kevinjil/Jellyfin.Xtream/issues/292 — Jellyfin.Xtream issue #292 Project Dead
[17] https://github.com/Kevinjil/Jellyfin.Xtream/issues/298 — Jellyfin.Xtream issue #298 Jellyfin 12 support
[18] https://github.com/Kevinjil/Jellyfin.Xtream/releases/tag/v0.8.1 — Jellyfin.Xtream v0.8.1 release (2025-12-07)
[19] https://github.com/jellyfin/jellyfin/releases/tag/v12.4 — Jellyfin server v12.4 release (2026-10-26)
[20] https://pkgs.alpinelinux.org/package/v3.24/community/x86_64/tvheadend — Alpine package tvheadend 4.3_git20260214-r1 (v3.24/community, x86_64)
[21] https://pkgs.alpinelinux.org/package/edge/testing/x86_64/hypnotix — Alpine package hypnotix 3.5-r0 (edge/testing, x86_64)
[22] https://pkgs.alpinelinux.org/package/edge/testing/x86_64/electron — Alpine package electron 43.9.1-r1 (edge/testing, x86_64)
[23] https://pkgs.alpinelinux.org/package/v3.24/community/x86_64/jellyfin — Alpine package jellyfin 10.11.11-r0 (v3.24/community, x86_64)
[24] https://pkgs.alpinelinux.org/package/v3.24/community/x86_64/flatpak — Alpine package flatpak 1.16.6_git20261120-r0 (v3.24/community, x86_64)
[26] https://pkgs.alpinelinux.org/package/v3.24/community/x86_64/webkit2gtk-4.1 — Alpine package webkit2gtk-4.1 2.48.7-r0 (v3.24/community, x86_64)
[29] https://pkgs.alpinelinux.org/package/edge/testing/x86_64/tauri-cli — Alpine package tauri-cli 2.12.4-r0 (edge/testing, x86_64)
[30] https://pkgs.alpinelinux.org/package/v3.24/community/x86_64/mpv — Alpine package mpv 0.41.0-r2 (v3.24/community, x86_64)
[31] https://pkgs.alpinelinux.org/package/v3.24/main/x86_64/gcompat — Alpine package gcompat 1.1.0-r4 (v3.24/main, x86_64)
[33] https://pkgs.alpinelinux.org/package/edge/community/x86_64/jellyfin — Alpine package jellyfin 12.3-r0 (edge/community, x86_64)
[35] https://pkgs.alpinelinux.org/package/v3.24/community/x86_64/streamlink — Alpine package streamlink 8.4.0-r0 (v3.24/community, x86_64)
[36] https://github.com/linuxmint/hypnotix — Hypnotix README (linuxmint/hypnotix)
[37] https://github.com/linuxmint/hypnotix/blob/master/debian/changelog — Hypnotix debian/changelog (5.13, 2026-12-14)
[38] https://github.com/linuxmint/hypnotix/issues/137 — Hypnotix issue #137 EPG (open since 2021)
[39] https://github.com/tomasklaen/uosc — uosc README
[40] https://github.com/tomasklaen/uosc/releases/tag/5.13.0 — uosc 5.13.0 release (2026-08-03)
[41] https://github.com/gthreepw00d/mpv-iptv — gthreepw00d/mpv-iptv README (iptv.lua; last commit 2020-12-30)
[42] https://github.com/melody0709/MPV-IPTV-Player — melody0709/MPV-IPTV-Player README (uosc 5.12 fork with EPG/catch-up)
[43] https://github.com/chencl/mpv-epg-ui — chencl/mpv-epg-ui README (epg_ui mpv script)
[44] https://github.com/Fredolx/open-tv — Fred TV (formerly Open TV) README
[45] https://github.com/Fredolx/open-tv/releases/tag/v1.9.1 — Fred TV v1.9.1 release (2026-01-19)
[46] https://github.com/Fredolx/open-tv/issues/225 — Open TV issue #225: Flatpak fails to launch on Alpine Linux 3.21.3 (open)
[47] https://github.com/Fredolx/open-tv/issues/220 — Open TV issue #220: scheduled recordings and external EPG-URL (open)
[48] https://github.com/Fredolx/open-tv/releases/tag/v1.3.0 — Open TV v1.3.0 release: Added EPG
[49] https://github.com/Fredolx/open-tv/blob/main/src-tauri/Cargo.toml — Open TV src-tauri/Cargo.toml (tauri 2.9.3)
[50] https://flathub.org/apps/dev.fredol.open-tv — Flathub: Fred TV (dev.fredol.open-tv) 1.9.1
[51] https://github.com/4gray/iptvnator — IPTVnator README
[52] https://github.com/4gray/iptvnator/releases/tag/v0.26.0 — IPTVnator v0.26.0 release (2026-12-10) with assets
[53] https://github.com/4gray/iptvnator/blob/master/docs/installation.md — IPTVnator docs/installation.md
[54] https://github.com/4gray/iptvnator/blob/master/docs/keyboard-shortcuts.md — IPTVnator docs/keyboard-shortcuts.md
[55] https://github.com/EdenwareApps/Megacubo/releases/tag/v17.8.2 — Megacubo v17.8.2 release (2026-12-09) with assets
[56] https://flathub.org/apps/io.github.yuki_iptv.yuki-iptv — Flathub: yuki-iptv 0.0.19 (2025-06-16)
[57] https://flathub.org/apps/io.github.mfat.tvhplayer — Flathub: TVHplayer 4.7.6 (2026-11-19)
[58] https://flathub.org/apps/io.github.falldaemon.engplayer — Flathub: EngPlayer 0.1.8 (2026-10-20)
[61] https://github.com/itachi-re/yuki-iptv — itachi-re/yuki-iptv README (community fork; upstream Codeberg repo removed)
[62] https://github.com/itachi-re/yuki-iptv/releases/tag/v261128.0 — itachi-re/yuki-iptv release v261128.0 (2026-11-28)
[63] https://edenwareapps.github.io/Megacubo/docs/ui-overview — ui-overview | Megacubo
[64] https://edenwareapps.github.io/Megacubo/docs/using-iptv-lists — using-iptv-lists | Megacubo
[65] https://edenwareapps.github.io/Megacubo/docs/faq — faq | Megacubo
[69] https://wiki.archlinux.org/title/Tvheadend — Tvheadend - ArchWiki
[70] https://docs.tvheadend.org/documentation/configuration/electronic-program-guide — Electronic Program Guide | Tvheadend Docs
[71] https://github.com/Threadfin/Threadfin — Threadfin README (M3U proxy based on xTeVe)
[72] https://github.com/Threadfin/Threadfin/releases/tag/1.2.37 — Threadfin 1.2.37 release (2025-09-11)
[73] https://github.com/xteve-project/xTeVe/releases/tag/2.2.0.200 — xTeVe 2.2.0.200 release (2021-03-29)
[74] https://github.com/Dispatcharr/Dispatcharr — Dispatcharr README
[75] https://github.com/Dispatcharr/Dispatcharr/releases/tag/v0.34.1 — Dispatcharr v0.34.1 release (2026-11-17)
[76] https://github.com/m3ue/m3u-editor — m3u-editor README (m3ue/m3u-editor, formerly sparkison/m3u-editor)
[77] https://github.com/m3ue/m3u-editor/releases/tag/v0.14.10 — m3u-editor v0.14.10 release (2026-12-16)
[78] https://github.com/pierre-emmanuelJ/iptv-proxy — iptv-proxy README
[79] https://github.com/pierre-emmanuelJ/iptv-proxy/releases/tag/v4.7.3 — iptv-proxy v4.7.3 release (2026-11-09)
[80] https://github.com/EdenwareApps/Megacubo — Megacubo README
[81] https://github.com/technomancer702/nodecast-tv — nodecast-tv README
[82] https://github.com/mfat/tvhplayer — TVHplayer README
[83] https://github.com/Falldaemon/EngPlayer — EngPlayer README
[84] https://github.com/jellyfin/jellyfin-plugin-tvheadend/releases/tag/v15 — jellyfin-plugin-tvheadend v15 release (2026-09-09)
[85] https://github.com/ErsatzTV/legacy — ErsatzTV (legacy) README
[86] https://github.com/ErsatzTV/legacy/releases/tag/v26.16.0 — ErsatzTV legacy v26.16.0 release (2026-12-12)
[87] https://github.com/chrisbenincasa/tunarr — Tunarr repo (v2026.12.1, 2026-12-17)
[88] https://github.com/euzu/tuliprox — tuliprox repo (v3.3.0, 2026-04-02)
[89] https://github.com/matthuisman/i.mjh.nz/issues/127 — Pluto / Samsung / Stirr / Plex / PBS / Roku - Playlists Removed [DMCA] · Issue #127 · matthuisman/i.mjh.nz · GitHub
[90] https://community.getchannels.com/t/pluto-for-channels-kineticman-docker/45872 — Pluto for Channels - KineticMan docker - Playground / Custom Channels - Channels Community
[91] https://github.com/iptv-org/iptv/issues/33647 — Report: Pluto TV Channels · Issue #33647 · iptv-org/iptv · GitHub
[92] https://github.com/streamlink/streamlink/issues/6844 — plugins.pluto: Pluto TV no longer works with streamlink · Issue #6844 · streamlink/streamlink · GitHub
[93] https://github.com/BuddyChewChew/app-m3u-generator — GitHub - BuddyChewChew/app-m3u-generator: ☑️ Pluto, Samsung, Plex, Roku, Tubi Channels ( With EPG ) · GitHub
[94] https://www.schedulesdirect.org — Schedules Direct
[95] https://github.com/Silicondust/documentation/wiki/XMLTV-Guide-Data — XMLTV Guide Data · Silicondust/documentation Wiki · GitHub
[96] https://info.hdhomerun.com/info/http_api — http_api [Everything HDHomeRun]
[97] https://epg.pw/index.html?lang=en — The best TV Guide/TV listings website, providing IPTV EPG and free streaming of channels | FREE EPG
[99] https://www.schedulesdirect.org/news/064/Jellyfin%2CSageTV-and-disabled-accounts-%28update%29 — Schedules Direct
[100] https://pkgs.alpinelinux.org/contents?file=tv_grab%2A&path=&name=xmltv&branch=v3.24&arch=x86_64&page=1 — Alpine v3.24 xmltv package contents (tv_grab_zz_sdjson etc.)
[102] https://github.com/mpv-player/mpv/blob/v0.41.0/DOCS/man/options.rst — mpv 0.41.0 manual: options.rst
[103] https://github.com/mpv-player/mpv/blob/v0.41.0/DOCS/man/vf.rst — mpv 0.41.0 manual: vf.rst (vavpp)
[104] https://github.com/mpv-player/mpv/blob/v0.41.0/filters/f_auto_filters.c — mpv 0.41.0 source: f_auto_filters.c (auto deinterlace filter selection)
[105] https://github.com/mpv-player/mpv/blob/master/demux/demux_playlist.c — mpv source: demux_playlist.c (M3U parsing: only #EXTINF title)
[106] https://github.com/chaotic-cx/mesa-mirror/blob/main/src/gallium/frontends/va/postproc.c — Mesa gallium VA frontend postproc.c (read-only mirror of gitlab.freedesktop.org/mesa/mesa)
[108] https://i.mjh.nz/PlutoTV — i.mjh.nz PlutoTV directory index (XML EPG files only; us.m3u8 returns 404)
[109] https://iptv-org.github.io/iptv/countries/us.m3u — iptv-org US playlist (fetched and measured 2026-12-17)
[110] https://github.com/iptv-org/iptv — iptv-org/iptv README
[111] https://github.com/iptv-org/iptv/blob/master/PLAYLISTS.md — iptv-org/iptv PLAYLISTS.md
[112] https://github.com/iptv-org/iptv/blob/master/FAQ.md — iptv-org/iptv FAQ.md
[113] https://github.com/iptv-org/epg — iptv-org/epg README (grabber utilities)
[114] https://github.com/jef/zap2xml — jef/zap2xml README
[115] https://github.com/jef/zap2xml/blob/main/src/config.ts — jef/zap2xml src/config.ts (baseUrl tvlistings.gracenote.com/api/grid)
[116] https://epg.kanya.io/us/guide.xml.gz — XMLTV guide referenced by iptv-org playlists via x-tvg-url (fetched and measured 2026-12-17)
[117] https://epg.pw/xmltv/epg_US.xml.gz — epg.pw US XMLTV file (HEAD 200, 22.99 MB, Last-Modified 2026-12-18)
[118] https://ffmpeg.org/ffmpeg-protocols.html — FFmpeg Protocols Documentation
[119] https://github.com/mpv-player/mpv/blob/v0.41.0/stream/stream_lavf.c — mpv 0.41.0 source: stream_lavf.c (sets reconnect=1, reconnect_delay_max=7)
[120] https://github.com/FFmpeg/FFmpeg/blob/master/libavcodec/allcodecs.c — FFmpeg libavcodec/allcodecs.c (decoder list: ac3, eac3, aac_latm, mp2; no ac4 decoder)
[123] https://github.com/jellyfin/jellyfin-desktop/blob/v2.1.0-pre2/src/player/PlayerComponent.cpp — jellyfin-desktop v2.1.0-pre2 PlayerComponent.cpp (deinterlace yes/no, ytdl off, hwdec)
[124] https://github.com/jellyfin/jellyfin-desktop/blob/v2.1.0-pre2/resources/settings/settings_description.json — jellyfin-desktop v2.1.0-pre2 settings_description.json (deinterlace setting)
[125] https://github.com/jellyfin/jellyfin-web/blob/master/src/components/guide/guide.js — jellyfin-web guide.js (channelLimit = 500, TV-layout focus handling)
[126] https://dispatcharr.github.io/Dispatcharr-Docs/getting-started — Getting Started - Dispatcharr Docs
[127] https://github.com/mpv-player/mpv/blob/v0.41.0/DOCS/man/select.rst — mpv 0.41.0 manual: select.rst (built-in select.lua, select-playlist)
[128] https://github.com/mpv-player/mpv/blob/v0.41.0/DOCS/man/console.rst — mpv 0.41.0 manual: console.rst (font_size option)
[129] https://github.com/mpv-player/mpv/blob/v0.41.0/DOCS/man/input.rst — mpv 0.41.0 manual: input.rst (playlist-next / playlist-prev commands)
[130] https://computingforgeeks.com/best-tv-tuner-plex-jellyfin — Best TV Tuner for Plex & Jellyfin DVR (2026) | ComputingForGeeks
[131] https://github.com/jellyfin/jellyfin-ffmpeg/blob/jellyfin/debian/patches/0054-add-ac4-decoder-for-atsc-3-0.patch — jellyfin-ffmpeg patch 0054: add AC-4 decoder for ATSC 3.0
[132] https://github.com/maddox/pluto-for-channels — maddox/pluto-for-channels (archived 2026-07-02)
[133] https://github.com/jellyfin/jellyfin-desktop/issues/1221 — jellyfin-desktop issue #1221: Live TV playback fails with 404 on every segment (open)
[134] https://github.com/jellyfin/jellyfin-desktop/issues/331 — jellyfin-desktop issue #331: fails to play Live TV M3U (open since 2022)
[135] https://github.com/jellyfin/jellyfin-desktop/issues/847 — jellyfin-desktop issue #847: Live TV takes very long to load stream (open)
[136] https://github.com/jellyfin/jellyfin-desktop/issues/751 — jellyfin-desktop issue #751: Framerate problem on live TV with M3U (open)
[137] https://github.com/jellyfin/jellyfin-desktop/issues/686 — jellyfin-desktop issue #686: request hotkey/auto deinterlacing (open)
[138] https://github.com/jellyfin/jellyfin-desktop/releases/tag/v2.1.0-pre2 — jellyfin-desktop v2.1.0-pre2 pre-release (2026-11-20)
[139] https://github.com/jellyfin/jellyfin/blob/v10.11.11/src/Jellyfin.LiveTv/TunerHosts/M3UTunerHost.cs — Jellyfin v10.11.11 M3UTunerHost.cs (no manifest check for direct play)
[140] https://github.com/jellyfin/jellyfin/blob/v12.4/src/Jellyfin.LiveTv/TunerHosts/M3UTunerHost.cs — Jellyfin v12.4 M3UTunerHost.cs (IsManifest disables direct play)
[141] https://github.com/jellyfin/jellyfin-web/blob/master/src/apps/legacy/controllers/livetv/livetvsuggested.js — jellyfin-web legacy Live TV page tabs (livetvsuggested.js)
[142] https://github.com/jellyfin/jellyfin-desktop/blob/v2.1.0-pre2/src/input/InputMapping.cpp — jellyfin-desktop v2.1.0-pre2 InputMapping.cpp (loads inputmaps from profile data dir)
[143] https://github.com/jellyfin/jellyfin-desktop/blob/v2.1.0-pre2/src/main.cpp — jellyfin-desktop v2.1.0-pre2 main.cpp (CLI options)
[144] https://github.com/mpv-player/mpv/blob/v0.41.0/etc/input.conf — mpv 0.41.0 default input.conf (key names and default bindings)
[145] https://ffmpeg.org/ffmpeg-formats.html — FFmpeg Formats Documentation
[146] https://github.com/jellyfin/jellyfin/issues/18045 — Jellyfin issue #18045: Jellyfin 12.0 Schedules Direct provider blocked (open, confirmed)
[147] https://github.com/jellyfin/jellyfin/issues/10996 — Jellyfin issue #10996: m3u live TV simultaneous stream limit not honored (open, confirmed)
[148] https://github.com/jellyfin/jellyfin/issues/18297 — Jellyfin issue #18297: HDHomeRun / TV Tuner not working after upgrade to 12.x (open)
[149] https://github.com/jellyfin/jellyfin/issues/18174 — Jellyfin issue #18174: HDHomeRun transcode never starts, 1G probesize (open)
[150] https://github.com/vandernorth/Jellyfin.Xtream — vandernorth/Jellyfin.Xtream fork (v0.9.2, targetAbi 12.0.0.0)
[151] https://github.com/tvheadend/tvheadend — tvheadend/tvheadend repo (last commit 2026-12-14; tag v4.3)
[152] https://flathub.org/apps/search?q=iptv — Flathub search for IPTV apps (queried via Flathub API 2026-12-17)
[153] https://pkgs.alpinelinux.org/packages?name=*uosc*&branch=v3.24&repo=&arch=x86_64 — Alpine package search: uosc on v3.24 (no results)
[154] https://pkgs.alpinelinux.org/packages?name=electron&branch=v3.24&repo=&arch=x86_64 — Alpine package search: electron on v3.24 (no results)
[156] https://streamlink.github.io/plugins.html — Plugins - Streamlink 8.6.3 documentation
[157] https://github.com/jellyfin/jellyfin/blob/master/src/Jellyfin.LiveTv/Listings/ListingsManager.cs — Jellyfin server ListingsManager.cs (guide channel matching order)
[158] https://github.com/ErsatzTV/next — ErsatzTV/next repo (rewrite; pushed 2026-12-17)
[159] https://github.com/jellyfin/jellyfin-plugin-tvheadend/blob/master/build.yaml — jellyfin-plugin-tvheadend build.yaml (version 15, targetAbi 12.0.0.0, net10.0)
[160] https://github.com/jonniek/mpv-playlistmanager — jonniek/mpv-playlistmanager README (playlistmanager.lua; last push 2026-03-16)
[161] https://github.com/mpv-player/mpv/blob/v0.41.0/player/lua/select.lua — mpv 0.41.0 source: player/lua/select.lua (select-playlist shows entry.title)
[162] https://pkgs.alpinelinux.org/packages?name=*open-tv*&branch=v3.24&repo=&arch=x86_64 — Alpine package search: *open-tv* on v3.24 (no results; edge also none, queried 2026-12-17)
[163] https://pkgs.alpinelinux.org/packages?name=*iptvnator*&branch=v3.24&repo=&arch=x86_64 — Alpine package search: *iptvnator* on v3.24 (no results; edge also none, queried 2026-12-17)
[164] https://pkgs.alpinelinux.org/packages?name=*megacubo*&branch=v3.24&repo=&arch=x86_64 — Alpine package search: *megacubo* on v3.24 (no results; edge also none, queried 2026-12-17)
[165] https://pkgs.alpinelinux.org/packages?name=*yuki*&branch=v3.24&repo=&arch=x86_64 — Alpine package search: *yuki* on v3.24 (no results; edge also none, queried 2026-12-17)
[166] https://pkgs.alpinelinux.org/packages?name=*engplayer*&branch=v3.24&repo=&arch=x86_64 — Alpine package search: *engplayer* on v3.24 (no results; edge also none, queried 2026-12-17)

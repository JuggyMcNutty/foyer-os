# Foyer feature audit

Snapshot: foyer at git 31fcdd5 (v3.0.0-14), foyer-os at 3b00291, read-only. Paths in Part 1 are relative to `foyer/`; in this summary and in Parts 2 to 5 they are relative to the foyer-os root. Nothing in this report was seen on the TV: it rests on reading the code, on the unit tests (65 of 65 pass) and on 34 offscreen screenshots of a local build without foyer-ctl. What needs the TV is listed at the end.

## Summary

### Counts per status (242 inventory rows, Part 1)

| status | rows | where |
|---|---|---|
| complete | 177 | |
| partial | 20 | S6, L4; settings rows P-A3, P-E5, P-D2, P-M2, P-N3, P-B1, P-B3, P-L1, P-L6, P-W4; keys `sound.volume`, `clock.enabled`, `input.mouse_select`, `weather.forecast_days`, inline-tile keys; commands X10, X26, X36 |
| stub | 0 | no row has a UI with nothing behind it; the nearest are P-B1 on a box without Bluetooth and P-L6 while Pointer is off |
| dead | 5 | S15 (Bluetooth status item), WX6 ("feels like" temperature), I7 (HDMI-CEC), W5 (`Foyer::power`), the struct field `clock_24h` |
| broken-by-read | 3 | S11 (Down between tile rows), WX2 (weekday names), K3 (the remote's Backspace) |
| undocumented | 29 | mostly 1.1, 1.2 and the key tables: status items, `:` commands, autostart, hotkeys, the key proxy, `[[power]]`, `hidden`/`args`/`env` |
| doc-only | 8 | N1-N8: all from the plan documents (`PLAN.md`, `plans/big-launcher-frontend.md`); the three maintained documents promise nothing the code lacks outright (their drift is in Part 3) |

Per table: Shell 22, Launching 14, Settings rows 64, Weather 6, Keyboard 4, Input 7, Power 5, settings.toml 32, layout.toml 10, apps.d 11, theme.toml 11, import/env/CLI 11, external commands 37, doc-only 8. A fact can sit in more than one table (a switch, its key and its command), so the counts are rows, not distinct defects.

### The ten findings that matter most

1. **Down on the Home screen steps sideways (S11).** From the second or third tile of a row, Down moves one tile left instead of to the row below; only the first tile works. Reproduced offscreen with the default layout; the cause is the 6 dp lift of the focused tile entering the focus rule (`foyer/src/screens/shell.cpp:87`, `foyer/src/ui/engine/focus.cpp:85`). AGENTS.md knows the symptom as a note on the key-injection tool.
2. **Red is built into Foyer's default YouTube tile, and VacuumTube is not Foyer's.** The tile says "TV mode, via Red", shows `icons/red.svg` and runs `foyer-app youtube`, which starts Red first; the VacuumTube tile lives in a foyer-os package that no stock image installs and is not in the default layout. Fourteen places in Foyer (Part 5.1) and the foyer-os list (5.2).
3. **No time zone.** The box has none (AGENTS.md:528-529), so the clock shows UTC; no build script sets one, the System page shows the zone read-only, and foyer-ctl's only setter cycles four zones and has no caller. Once a zone west of UTC is set the weather strip names the wrong weekdays (WX2, verified with `TZ=America/Chicago`).
4. **Closing an app, and volume while one runs.** Closing is one SIGTERM with no follow-up (L4); while an app is alive the launcher itself reacts only to Home, Menu, Power and the volume keys; the in-app menu's command breaks on a title with an apostrophe (X36); volume keys change the level with nothing on screen (L10).
5. **The remote's Backspace closes the on-screen keyboard and drops the text (K3)**, against the comment in `foyer/src/input/action.hpp:117`.
6. **Bluetooth page against foyer-ctl (M1).** Foyer waits for `unavailable`, foyer-ctl prints only `powered` or `off`: "no adapter" cannot be shown, on this box the switch does nothing. Every device says "Pair"; nothing unpairs. Error cases are also lost for `audio volume/get` (M2) and `bt power`, `bt pair`, `mode/revert` (M3). All 32 calls fit in name and arguments.
7. **Settings rows that do not do what they show.** Clock off leaves the clock on screen, frozen (P-L1, verified); the Units labels show two broken glyphs (P-W4, verified, a compiler warning names the line); "Mouse click selects" works only with Pointer on (P-L6); Render resolution offers sizes regardless of the output and restarts without a trial (P-D2); "Add app" writes a command `foyer-app` refuses (P-E5).
8. **Two rows can lock a remote-only box out (P-M2, P-M4):** Air mouse → Enable off leaves no OK button (by reading, medium confidence), and the remap lets every OK or direction be unassigned without a question.
9. **Dead and half-built parts.** HDMI-CEC is off in every package and a stub when on; `Foyer::power`, `Status.bt`, `clock_24h`, the "feels like" value and `parse_sys_procs` have no user. Six foyer-ctl subcommands have no caller anywhere: `audio sinks`, `audio sink/set`, `wifi status`, `sys procs`, `sys timezone/cycle`, `sys upgrade` (2.2).
10. **Documents.** `foyer/README.md` says "Everything is editable from the couch" (eight keys, the power entries, inline tiles and hiding an app are file-only), lists ten of twelve settings pages and calls libevdev optional though the remote depends on it. AGENTS.md says the remote's nodes "are released while an app runs"; the code keeps them and sends six keys through a uinput proxy no document mentions. The profile field `ASSET_BUDGET_MB` does not reach a flashed image (M6). No test drives a screen, and the tests write to fixed paths in `/tmp`.

# Part 1 — Feature inventory

Conventions for all tables in this part:

- Paths in **where** are relative to `foyer/` (so `src/core/app.cpp:495`); a path that starts with `OS:` is relative to the foyer-os snapshot root.
- **test**: `T-core` = `tests/test_core.cpp`, `T-engine` = `tests/test_engine.cpp`, `T-model` = `tests/test_model.cpp`, `T-weather` = `tests/test_weather.cpp` (line = the `TEST_CASE`). No test drives a screen, `App::execute`, the exit report or the quick panel: where the column says "none" there is none.
- **doc**: `F-README` = `foyer/README.md`, `OS-README` = foyer-os `README.md`, `AGENTS` = foyer-os `AGENTS.md`, `PLAN`/`plans` = `PLAN.md`, `plans/*.md` (historical or plans). A feature counts as documented when one of the three maintained documents (F-README, OS-README, AGENTS) names it or the settings page it sits on. `undocumented` = it works and none of the three names it.
- Quotes are copied from the source. Where the source writes a character as a byte escape (`\xC2\xB7`, `\xE2\x80\xA6`), the quote shows the character it produces (`·`, `…`); P-W4 is the exception, there the escape is the finding. Between the items of a quoted list `…` marks an omission of mine.
- **status** is exactly one word from the brief's list. "Verified offscreen" = I ran the built binary with `--screenshot` (1920x1080, software renderer, no foyer-ctl on PATH) and looked at the picture; everything else is by reading. Nothing here was seen on the TV.

## 1.1 Shell

| # | feature | where | reach | needs | test | doc | status | evidence |
|---|---|---|---|---|---|---|---|---|
| S1 | Tab bar | `src/screens/shell.cpp:172-188`, `:224-260` | top of the shell; Up from the content, Back from the content; moving focus onto a tab switches to it, OK drops into its content | `layout.toml` `[[tab]]` | none (focus engine: T-engine:162, :191) | F-README:16 "top tabs" | complete | shell.cpp:180 `if (f && id != tab_id_) show_tab(id);` |
| S2 | Tab kinds: rows, library, settings | `src/screens/shell.cpp:246-254`; fallback `src/core/app.cpp:376-381` | `kind` of a tab | `[[tab]] kind` | T-model:57, :194 | F-README:16-18 | complete | shell.cpp:252 `if (tab->kind == "library") build_library(e, *content_);`; an empty layout gets Home/Apps/Settings (app.cpp:377-380) |
| S3 | Rows of tiles (title, size, sideways scroller that remembers its tile) | `src/screens/shell.cpp:511-555` | a rows tab | `[[tab.row]]` title, size, tiles | T-model:57 | F-README:16-17 "tile rows" | complete | shell.cpp:529 `auto *sc = group->add<Scroller>(Dir::Row);`, :533 `sc->focus_memory = true;` |
| S4 | Tile card (logo, tile art or title; colour; small/medium/large; zoom, ring and glow on focus) | `src/screens/shell.cpp:46-121`, `:465-474` | every tile | apps.d `icon`, `tile`, `background`; theme `focus_scale` | none | F-README:16 | complete | shell.cpp:86 `scale.to(f ? e.tokens().focus_scale : 1.f);`; sizes :470-471 `w * 0.72f`, `w * 1.32f` |
| S5 | Tile whose app has no `apps.d` file | `src/screens/shell.cpp:142-144`, `:540-542` | a layout tile that names an unknown id | none | none | none | undocumented | shell.cpp:143 `i.title = t.app; i.subtitle = "App not installed";`; OK gives the toast `" has no command"` (:541). Only a missing `.toml` is noticed; a missing program shows at launch (L5) |
| S6 | Inline tiles (title/command/icon/background written in `layout.toml`, no app file) | `src/core/model.cpp:320-331`; `src/screens/shell.cpp:145-148` | a hand-written `[[tab.row.tile]]` | `layout.toml` | T-model:57 | only the header comment that Foyer writes into the file (model.cpp:411-412) | partial | It runs; it cannot be made or changed with the remote: editor.cpp:218 `app_.toast("This tile is an inline command; edit layout.toml");` |
| S7 | Hero area (title and subtitle of the focused tile) | `src/screens/shell.cpp:262-269`, `:486-502` | focus a tile on a rows tab | apps.d `title`, `subtitle` | none | F-README:16 "a focused-art hero" | complete | shell.cpp:264 `if (hero_title_) hero_title_->set(info.title);` |
| S8 | Wallpaper: art of the focused tile (blurred, cross-faded), a fixed image, or a plain colour | `src/screens/shell.cpp:266-285`, `:718-736`; `src/core/model.cpp:579-584` | automatic; Settings → Appearance → Wallpaper | `appearance.wallpaper`; theme `[wallpaper]` | T-model:118 | F-README:30-31 | complete | shell.cpp:275-276 `if (t.wallpaper_mode == "image") p = app_.resolve_art(t.wallpaper_image); else if (t.wallpaper_mode == "color") p.clear();` |
| S9 | App library tab ("All apps", grid sorted by title) | `src/screens/shell.cpp:565-618` | the tab of kind `library` ("Apps") | `apps.d/*.toml` in every data dir | T-model:90 | F-README:17 "an app library" | complete | shell.cpp:590 sorts by `title`; empty: :614 `"No apps installed. Drop .toml files into /etc/foyer/apps.d/"` |
| S10 | Spatial focus with the D-pad, focus memory, Back and Home rules | `src/ui/engine/focus.cpp:59-129`; `src/ui/engine/engine.cpp:140-167`; `src/screens/shell.cpp:637-659`; `src/core/app.cpp:795-799` | arrows, OK, Back, Home | none | T-engine:162, :191, :217, :247 | F-README:24 "spatial D-pad focus with row memory"; AGENTS:487-492 | complete | Back: content → tab bar → first tab → swallowed (shell.cpp:642-653); Home: app.cpp:797 `engine_->pop_to_root();` then the first tab. Home leaves the focused tile where it is (AGENTS:488-490 says the same) |
| S11 | Down from one tile row to the row below (Home) | `src/ui/engine/focus.cpp:84-88`, `:95`; `src/screens/shell.cpp:87`; `src/ui/engine/node.cpp:344` | Down on a Home tile | none | T-engine:162 and :247 use plain nodes without the focus lift, so they pass | AGENTS:489-491, as a note on the key-injection tool | broken-by-read | **Verified offscreen** with the default layout: `--keys right,down` ends on Jellyfin, `right,right,down` on YouTube, `right,right,down,down` on Jellyfin; only `down` from the first tile reaches the "Live" row. Cause: shell.cpp:87 `ty.to(f ? -6.f : 0.f);` lifts the focused tile, `screen_rect` adds it (node.cpp:344), so focus.cpp:85 `if (r.y < f.y + f.h - eps && cy <= fcy) continue;` no longer skips the tile's own row neighbours, and their score (focus.cpp:95, 4 × the 26 dp gap) beats the row below. Down therefore steps left along the row. Confidence high for the default metrics; not seen on the TV |
| S12 | Clock in the top bar | `src/screens/shell.cpp:209-211`, `:669-673` | top bar, right | `clock.enabled`, `clock.format` (strftime) | none | FORK.md:61-65 (history only) | undocumented | shell.cpp:672 `strftime(buf, sizeof buf, app_.settings().clock_format.c_str(), localtime(&now));`. Shows local time; the box has no time zone (AGENTS:528-529) and Foyer cannot set one (gap G1). The on/off row is P-L1 |
| S13 | Network item in the top bar (icon ethernet/wifi/offline and the IP address) | `src/screens/shell.cpp:201-204`, `:664-666`; `src/core/app.cpp:594-607` | top bar | `foyer-ctl net status`, every 5 s while no app runs | T-core:197 (parser) | none | undocumented | app.cpp:599-601 first interface with `state == "up"` and an address; text is the bare IP (`i.ip.substr(0, i.ip.find('/'))`), never an SSID or signal |
| S14 | Volume item in the top bar (icon, number, mute icon) | `src/screens/shell.cpp:205-207`, `:667-668`; `src/core/app.cpp:608-615` | top bar | `foyer-ctl audio volume/get` | none | none | undocumented | shell.cpp:668 `vol_text_->set(s.volume >= 0 && !s.muted ? std::to_string(s.volume) : "");` |
| S15 | Bluetooth item in the top bar | `src/core/app.hpp:52` | none | none | none | none | dead | `bool bt = false;` in `Status`; no code writes or reads it, the status cluster (shell.cpp:201-211) has no third icon |
| S16 | Toasts (up to three, 5 s each, red-tinted for errors, bottom centre) | `src/screens/shell.cpp:24-29`, `:738-770`; `src/core/app.cpp:487-492` | automatic | none | none | AGENTS:328-329 | complete | shell.cpp:27 `while (g_toasts.size() > 3) g_toasts.pop_front();`, :741 `> 5000`. Every toast is also logged (app.cpp:489). There is no way to read one again (gap G9) |
| S17 | Launch splash "Starting X…" | `src/screens/shell.cpp:31-36`, `:742`, `:754-755`; `src/core/app.cpp:531` | after OK on a tile | none | none | none | undocumented | shell.cpp:754 `if (!g_launching.empty() && now - g_launch_at < 8000)`; cleared when the app ends (app.cpp:656) |
| S18 | Idle dim ("screensaver") | `src/core/app.cpp:787`, `:959-960`, `:968-970` | after the idle time with no input and no app in front; any key wakes it and is swallowed | `screensaver.enabled`, `idle_seconds`, `dim_percent` | none | AGENTS:487-488 "a first key may only wake the screensaver" | complete | app.cpp:970 fill with alpha `settings_.screensaver_dim * 255 / 100`; a dim layer only, the TV is not blanked. By reading, the overlay process (L9) runs the same timer (`app_fg` is false there, app.cpp:945), so a quick panel left open over a video dims the whole picture after the idle time |
| S19 | UI sounds (click on move, select on OK) | `src/render/sound.cpp`; `src/core/app.cpp:190-200`, `:484-485` | every move and OK | `sound.enabled`, `sound.volume`; `data/sounds/click.wav`, `select.wav` | none | none | undocumented | app.cpp:199-200 `engine_->on_click = [this] { play_click(); };`. Opened on a thread so a stuck PipeWire cannot stall the UI (app.cpp:191-197) |
| S20 | Themes (three shipped; own themes in `/etc/foyer/themes/<name>/`; `inherit`; per-breakpoint overrides) | `src/core/model.cpp:477-588`; `src/core/app.cpp:399-407` | Settings → Appearance → Theme | `appearance.theme`; `theme.toml` | T-model:118, :194 | F-README:30-31 | complete | model.cpp:560 falls back with the warning `"theme '" + name + "' not found; using default"` |
| S21 | dp units, breakpoints, UI scale, TV safe area | `src/ui/engine/units.cpp`; `src/core/app.cpp:409-414` | automatic; Settings → Display → Interface | `appearance.ui_scale`, `appearance.overscan` | T-core:393, :400, :413 | F-README:23 "flex layout in dp units (480p → 4K, any aspect)" | complete | app.cpp:413 `engine_->configure(w, h, settings_.ui_scale, settings_.overscan);` |
| S22 | Toast for a broken config file | `src/core/app.cpp:384-385`; `src/core/model.cpp:168-173` | start Foyer with a TOML syntax error | none | T-model:48 | none | undocumented | app.cpp:385 `toast("Config problem: " + rep.warnings.front(), true);`: the first warning only, for 5 s; the file is then treated as empty (defaults) |

## 1.2 Launching and running apps

| # | feature | where | reach | needs | test | doc | status | evidence |
|---|---|---|---|---|---|---|---|---|
| L1 | Run a tile's command | `src/core/app.cpp:495-536`; `src/platform/process.cpp:77-110`; `src/core/model.cpp:61-68` | OK on a tile (Home or library); "Launch now" in the app editor | apps.d `command`, `args`, `env`; `/bin/sh` | T-core:159, :171; T-model:90 (quoting of args/env) | AGENTS:323-330 (the wrapper's side) | complete | process.cpp:99 `{"/bin/sh", "-c", command.c_str(), nullptr}` in a new session (:90 `setsid()`); app.cpp:528 `app_proc_ = Process::spawn(command, app_log_);` |
| L2 | Internal commands that start with `:` | `src/core/app.cpp:498-518` | any command field (tile, `[[power]]`, `[[hotkeys]]`, `launcher.autostart`, `--open`) | none | none | none (F-README:54 only shows `--open :display`) | undocumented | `quit`; `restart`/`reboot`; `shutdown`/`poweroff`; `sleep`/`suspend`; `home`; `settings [page]`; `audio`, `display`, `network`, `bluetooth`, `system`, `stats`, `power`, `appearance`, `layout`, `launcher`; `wifi`; `bt`; `volup`, `voldown`, `mute`; `app ID`. `:weather` and `:airmouse` are missing from the list (app.cpp:508-509): verified offscreen, `--open :weather` only logs `Unknown command`; `--open ":settings weather"` works. An unknown command is logged, not shown (app.cpp:517) |
| L3 | Running-app state (one app at a time) | `src/core/app.cpp:520-523`, `:650-662`, `:945-965`; `src/platform/process.cpp:112-139` | automatic | none | T-core:159 | FORK.md:32-33 (history) | undocumented | app.cpp:521 `toast(app_title_ + " is already running");`; while the app is alive Foyer stops painting (:965 `if (app_fg) continue;`) and stops the 5 s status polls (:957). Nothing on screen tells that an app is alive when Foyer is visible behind it |
| L4 | Close the running app | `src/core/app.cpp:540-546`; `src/screens/quick_panel.cpp:67-73`; `src/platform/process.cpp:149-165` | in-app menu → "Back to Foyer"; `:home` | the wrapper's `run_app` (`OS:session/bin/foyer-app:68-80`) | wrapper side: `OS:tests/app-close.sh`; T-core:171 | AGENTS:323-330 | partial | One SIGTERM to the process group and nothing more: app.cpp:544 `app_proc_.kill(SIGTERM);`, quick_panel.cpp:70 `kill(-pid, SIGTERM); kill(pid, SIGTERM);`. No wait, no SIGKILL, no message when the app stays: an app that ignores TERM keeps the screen (gap G4) |
| L5 | Exit report | `src/core/app.cpp:635-648`, `:72-90` | automatic when an app ends | the app's log file | none | AGENTS:328-329, :444-448 | complete | app.cpp:642 `" failed: command not found (" + app_command_ + ")"` for 127; :643 `else if (code == 143 \|\| code == 128 + SIGKILL) return;   // we closed it`; else `" crashed (signal N)"` / `" exited with error N"` plus the last log line (:646). `foyer-app` exits 127 with a reason for a missing program (`OS:session/bin/foyer-app:52`), which becomes the toast's tail |
| L6 | Per-app log file | `src/core/app.cpp:65-70`, `:526`; `src/platform/process.cpp:93` | automatic | `XDG_STATE_HOME` | none | AGENTS:494-495, :642 | complete | app.cpp:526 `slug(app_title_) + ".log"`; opened with `O_TRUNC`, so only the last run is kept |
| L7 | Quick panel in the launcher | `src/screens/quick_panel.cpp:26-109`; `src/core/app.cpp:561-563` | Menu on the remote, Tab/Menu on a keyboard, Start on a gamepad | `[[power]]` in layout.toml; `foyer-ctl audio …`, `sys stats` | none | F-README:21-22 | complete | Verified offscreen (`--keys menu`): "Quick menu / Foyer", rows Volume, Settings, Display, Sleep, Restart UI, Reboot, Shut down; hints "◀▶ Volume", "B Close". Volume row: Left/Right `volume/up` / `volume/down`, OK `mute/toggle` (quick_panel.cpp:86-91) |
| L8 | Live stats line in the quick panel | `src/screens/quick_panel.cpp:128-162` | open the quick panel | `foyer-ctl sys stats` every 2 s | T-core:275 (parser) | `plans/stats-panel.md` only | undocumented | quick_panel.cpp:151-159 builds `CPU n% · RAM used/total · temp · net` |
| L9 | In-app menu: the quick panel over a running app | `src/core/app.cpp:565-572`, `:96-127`, `:323-336`; `src/screens/quick_panel.cpp:45-75`, `:111-117` | Home, Menu or Power on the remote while an app runs | a second `foyer --overlay` process; gamescope's `STEAM_OVERLAY` atoms; env `FOYER_APP_PID`, `FOYER_APP_TITLE` | none | F-README:21-22; AGENTS:642 | complete | "Now running / TITLE", rows Back to Foyer, Resume, Volume, Sleep, the `[[power]]` entries without `:quit` (quick_panel.cpp:101). By reading only: needs gamescope. One case cannot work: the title goes into the shell command between plain quotes (app.cpp:570 `" FOYER_APP_TITLE='" + app_title_ + "' '"`), so an app title with an apostrophe (the on-screen keyboard has the key, keyboard.cpp:45) gives a broken command and no menu; for an app with no exit of its own the menu is the only way out |
| L10 | Volume and mute while an app runs | `src/core/app.cpp:665-675`, `:754-755`, `:885-887` | Vol+/Vol−/Mute on the remote or any keyboard | `foyer-ctl audio volume/up`, `volume/down`, `mute/toggle` | none | none | undocumented | app.cpp:755 `else if (a == Action::VolUp \|\| a == Action::VolDown \|\| a == Action::Mute) on_global(a);`. No on-screen feedback while the app is in front (Foyer does not paint) |
| L11 | Start an app when Foyer starts | `src/core/app.cpp:445-446`; `src/screens/settings.cpp:987-998` | Settings → Launcher → Start app on boot | `launcher.autostart` | none | none | undocumented | app.cpp:446 `else if (!settings_.autostart.empty()) execute(settings_.autostart);`; skipped on a start that shows the resolution question (app.cpp:443 `return;`) |
| L12 | Hotkeys | `src/core/app.cpp:820-821`; `src/core/model.cpp:268-276` | a keyboard key named in settings.toml | `[[hotkeys]] key, command` | none | `PLAN`, `plans/big-launcher-frontend.md` only | undocumented | app.cpp:821 `if (SDL_GetKeyFromName(hk.key.c_str()) == k && !e.key.repeat) { execute(hk.command); return; }`. Keyboard only: remote buttons never pass this path. No settings row |
| L13 | F12 screenshot | `src/core/app.cpp:822-825` | F12 on a keyboard | writes `/tmp/foyer-<time>.png` | none | F-README:57 | complete | app.cpp:823 `engine_->screenshot("/tmp/foyer-" + std::to_string(time(nullptr)) + ".png");` |
| L14 | Offscreen screenshot and key scripting | `src/core/app.cpp:900-939`; `src/main.cpp:40-52` | `--screenshot FILE [--size WxH] [--open CMD] [--keys LIST]` | none | used by me; no test | F-README:50-55 (not `--keys`) | complete | key names app.cpp:921-923 `up, down, left, right, accept, a, back, b, menu, home` |

## 1.3 Settings: the hub and every page, row by row

Reach for every page: the Settings tab → the page's tile (`src/screens/settings.cpp:22-35`, twelve tiles; opened by `open_settings_page`, `:110-126`), or the command `:settings PAGE`. Rows are in screen order. "ctl" = the `foyer-ctl` call the row needs; its match with foyer-ctl is judged in Part 2 (X numbers).

| # | page · row | where (`src/screens/settings.cpp` unless said) | reach | needs | test | doc | status | evidence |
|---|---|---|---|---|---|---|---|---|
| P-H1 | Settings hub (12 tiles: Appearance, Layout, Display, Audio, Air mouse, Network, Bluetooth, Launcher, Weather, System, Stats, Power) | `:22-35`, `:110-126` | Settings tab | none | none | F-README:17-18 names ten of them | complete | `:27` `{"airmouse", "Air mouse", "Wave pointer, button remap", "mouse"}` and `:31` weather are the two the README lacks |
| **Appearance** | | | | | | | | |
| P-A1 | Theme | `:866-878` | choice sheet | `appearance.theme`; themes dirs | T-model:118 | F-README:30-31 | complete | `:876` `app_.apply_appearance();   // rebuilds every layer live`; the row's hint is `"Drop your own into /etc/foyer/themes/"` |
| P-A2 | Accent colour (theme default + ten presets) | `:880-899` | choice sheet | `appearance.accent` | T-model:118 | F-README:17 (page) | complete | `:881-883` `{"Theme default", ""}, {"Blue", "#4F8CFF"}, …, {"Steam", "#1A9FFF"}`; no free colour |
| P-A3 | Wallpaper (Theme default / Focused app art / Solid colour / Image…) | `:901-922`; picker `src/screens/keyboard.cpp:181-222` | choice sheet, then a file picker | `appearance.wallpaper`; images already in `/etc/foyer/art` | T-model:118 | F-README:30-31 | partial | "Solid colour" offers no colour, it stores the theme's own background (`:909` `st.wallpaper = color_hex(app_.ui().tokens().bg);`); "Image…" lists `/etc/foyer/art` plus the `art/` and `icons/` folders of the data dirs (keyboard.cpp:191-193), that is the shipped app logos and whatever someone copied to the box (empty: keyboard.cpp:221 `"No images found. Copy some into "`); the sheet always opens on the first entry, not on the current one (`settings.cpp:905` `opts, 0`) |
| P-A4 | Reduce motion | `:925-931` | OK toggles | `appearance.reduce_motion` | none | F-README:17 (page) | complete | `:927` toggles, `:930` applies live |
| P-A5 | Animation speed (Relaxed / Normal / Snappy) | `:932-943` | Left/Right | `appearance.motion_speed` (0.6 / 1.0 / 1.6) | T-engine:260 (springs) | F-README:17 (page) | complete | `:938` `v = a == Action::Right ? (v < 0.9f ? 1.f : 1.6f) : (v > 1.1f ? 1.f : 0.6f);` |
| **Layout** (the layout editor, `src/screens/editor.cpp`) | | | | | | | | |
| P-E1 | Tabs: reorder, open | `editor.cpp:48-60` | Left/Right moves a tab, OK edits it | `layout.toml` (saved at once, `.bak` kept) | T-model:57 (file round trip) | F-README:33 "Everything is editable from the couch" | complete | `editor.cpp:48` `"Tabs  ·  Left / Right to reorder"`, `:57` `app_.save_layout();` |
| P-E2 | Add tab | `editor.cpp:63-72` | on-screen keyboard for the name | layout.toml | none | F-README:33 | complete | a new tab gets a "Favourites" row and goes in before the Settings tab |
| P-E3 | Apps list → app editor | `editor.cpp:76-80`, `:255-321` | OK on an app | `apps.d/<id>.toml` in the config dir | T-model:90 | F-README:29, :33 | complete | rows Title, Subtitle, Command (keyboard), Tile colour (`:299`), Pin to Home (`:307-317`), Launch now (`:319`); saving writes an override file into `/etc/foyer/apps.d` (`src/core/model.cpp:462-474`) |
| P-E4 | App editor: Logo / Tile art / Background art | `editor.cpp:278-290` | choice sheet → file picker | images on the box | none | F-README:29 | complete | `editor.cpp:285` picker on `"/etc/foyer/art"`, which also lists the shipped logos (keyboard.cpp:191-193). Own artwork has to be copied to the box first: nothing in the UI can fetch a picture |
| P-E5 | Add app | `editor.cpp:81-88` | keyboard for the name | apps.d | none | F-README:33 | partial | The new app's command is `foyer-app <name-slug>` (`editor.cpp:85` `a.command = "foyer-app " + id;`); `foyer-app` knows six names and answers anything else with its usage line and exit 2 (`OS:session/bin/foyer-app:293-296`). The tile fails until the Command row is retyped. An app, once added, cannot be removed or hidden from the UI (P-E9) |
| P-E6 | Restore default layout | `editor.cpp:91-108` | OK, then confirm | shipped `layout.toml` in a data dir | none | F-README:33 | complete | `editor.cpp:93` `"Your tabs and rows are replaced (a .bak copy is kept). Apps are not removed."` |
| P-E7 | Tab editor: Name, rows (reorder, open), Add row, Delete tab | `editor.cpp:116-170` | from P-E1 | layout.toml | none | F-README:33 | complete | library and settings tabs show `"All apps (automatic)"` / `"Settings (built in)"` (`:155`) |
| P-E8 | Row editor: Title, Tile size, tiles (reorder, options: edit app, small/medium/large, remove), Add tile, Delete row | `editor.cpp:176-249` | from P-E7 | layout.toml | none | F-README:33 | complete | `editor.cpp:195` `"Tiles  ·  Left / Right to reorder, A for options"` |
| P-E9 | Hide an app (`hidden = true`) | `src/core/model.cpp:455` | hand-edited file in `/etc/foyer/apps.d` | apps.d `hidden` | T-model:90 | none | undocumented | model.cpp:455 `if ((*tp)["hidden"].value_or(false)) { out.erase(a.id); continue; }`; no row writes it (`save_app`, model.cpp:462-474, has no `hidden`) |
| **Display** | | | | | | | | |
| P-D1 | Resolution (Native / Automatic / every EDID mode) with a keep-or-revert question after the restart | `:234-235`, `:361-390`; question `src/core/app.cpp:423-444`, `src/screens/kit.cpp:219-285` | choice sheet | ctl X15, X17, X18, X1, X2; `session.conf.pending` | T-core:226, :259 (parser) | F-README:18-20; the question only in `PLAN` | complete | `:387` `"Switching resolution… You'll be asked to keep it."`; app.cpp:437-442 `"Keep this resolution?"`, `"Keep", "Revert"`, 15 s, focus on Keep (kit.cpp:272); `session.sh` reverts by itself after 25 s (`OS:session/session.sh:31-34`). Needs the TV to see |
| P-D2 | Render resolution | `:236-237`, `:427-438` | choice sheet | ctl X15, X21 | none | `PLAN` and the comment block in `session.conf` only | partial | A fixed list whatever the output is (`:430` `{"3840x2160", "2560x1440", "1920x1080", "1600x900", "1280x720"}`); no keep-or-revert trial (`OS:session/bin/foyer-ctl:683-685` "without the keep/revert trial of mode/set"); choosing the value that is already set restarts the session all the same (no check like `settings.cpp:384` `if (v == current_) return;`) |
| P-D3 | HDR (Automatic / On / Off) | `:239-241`, `:414-425` | choice sheet; restarts the session | ctl X16, X20 | none | AGENTS:87-88; OS-README:78-80 | complete | `:421` `ctl("display", "hdr/mode", {vals[i]})`, toast `"Restarting the session…"`. No trial: "On" on a display without HDR is not caught here |
| P-D4 | SDR content brightness (80-1000 nits, step 10) | `:243-249`, `:401-412`; `src/core/app.cpp:289-294` | Left/Right; row exists only when `FOYER_HDR=1` | gamescope root property; ctl X19 | none | AGENTS:79-88; OS-README:80-81 | complete | `:246` `std::clamp(nits_ + (a == Action::Right ? 10 : -10), 80, 1000)`; live through `GAMESCOPE_SDR_ON_HDR_CONTENT_BRIGHTNESS` (app.cpp:292). Effect needs the TV |
| P-D5 | SDR colour vibrancy (0-100 %, step 5) | `:250-257` | Left/Right; HDR session only | as P-D4 | none | AGENTS:79-88 | complete | `:254` `std::clamp(gamut_ + (a == Action::Right ? 5 : -5), 0, 100)`; `GAMESCOPE_COLOR_SDR_GAMUT_WIDENESS` (app.cpp:293) |
| P-D6 | Reset SDR tuning | `:258-259` | OK; HDR session only | as P-D4 | none | AGENTS:79 (the sliders) | complete | `:259` `nits_ = 203; gamut_ = -1; apply_sdr_on_hdr();` |
| P-D7 | Panel info (Display, Size, Native resolution, Preferred mode, HDR, Variable refresh, Colour gamut, Deep colour, Audio, Max link clock) | `:261-264`, `:334-359` | read-only | ctl X17 | T-core:226 | F-README:18-20 | complete | `:343-357`; every key it reads is one foyer-ctl emits (Part 2) |
| P-D8 | UI scale (50-200 %, step 10) | `:267-275` | Left/Right, live | `appearance.ui_scale` | T-core:413 | F-README:17 (page) | complete | `:270` `std::clamp(st.ui_scale + (a == Action::Right ? 10 : -10), 50, 200)`; the file allows 250 (`src/core/model.cpp:277`) |
| P-D9 | TV safe area (0-10 %) | `:276-285` | Left/Right, live | `appearance.overscan` | T-core:413 | F-README:17 (page) | complete | `:280` `std::clamp(st.overscan + (a == Action::Right ? 1 : -1), 0, 10)`; the file allows 20 |
| P-D10 | Current: Launcher surface, Layout class | `:286-290` | read-only | none | none | F-README:17 (page) | complete | `:288` `kit::info_row(&b, "Launcher surface", …)` |
| **Audio** | | | | | | | | |
| P-U1 | Volume (steps of 5) | `:153-163`, `:185-192` | Left/Right; OK = one step up | ctl X10, X12 | none | F-README:17 (page) | complete | `:160` `ctl("audio", "volume/set", {std::to_string(v)})` |
| P-U2 | Mute | `:164-166` | OK | ctl X8 | none | F-README:17 (page) | complete | `:165` `ctl("audio", "mute/toggle")` |
| P-U3 | Output list (one row per card profile; "Active") | `:167-171`, `:193-213` | OK on an output | ctl X13, X14 | none | F-README:17 (page) | complete | `:205` toast `"Audio output: " + desc` or `"Could not switch output"`. Which outputs appear needs the box |
| P-U4 | UI sounds on/off | `:173-178` | OK | `sound.enabled` | none | F-README:17 (page) | complete | `:177` `"UI sounds take effect after restarting the launcher"` |
| **Air mouse** | | | | | | | | |
| P-M1 | Device (name or "Not connected") | `:1081-1084`, `:1008-1013` | read-only, live | the air-mouse reader | none | AGENTS:625-634 | complete | `:1012` `status_->set(dev ? *dev : "Not connected");` |
| P-M2 | Enable | `:1085-1091`; `src/core/app.cpp:699-709`, `:747` | OK | `input.airmouse.enabled` | T-model:219 (round trip) | AGENTS:627 | partial | The switch does what its hint says (`"When off the buttons pass through untouched"`), and by reading that leaves a remote-only box without an OK: with it off Foyer drops every grab and ignores the reader (app.cpp:747 `if (!settings_.airmouse.enabled) return;`); the remote's OK is a mouse button (`src/input/action.hpp:76` `[BTN_LEFT, pointer node]`), which Foyer ignores unless Pointer is on (app.cpp:871) and "Mouse click selects" too (:874); Select is `KEY_SELECT`, which no keyboard mapping covers (`src/input/action_mapper.cpp:7-14`). So the row cannot be switched back with the remote. Confidence medium: it depends on what gamescope passes on |
| P-M3 | Pointer | `:1092-1099`; `src/core/app.cpp:864-883` | OK | `input.airmouse.pointer` | T-engine:304, :348 | AGENTS:627 (the page) | complete | hint `"Motion, hover and wheel in the launcher (no cursor is drawn). Buttons always work"`. The same switch gates every mouse, not only the remote (app.cpp:865 `if (!settings_.airmouse.pointer) break;`). Needs the remote to judge |
| P-M4 | Buttons: one row per button code, action by Left/Right or from a list; the pressed button is marked live | `:1029-1075`, `:1100-1105`, `:1133-1139` | Left/Right cycles, OK opens the list | `input.airmouse.keys`; 13 actions (`src/input/action.hpp:62-66`) | T-core:434, :448; T-model:219 | AGENTS:625-631 | complete | `:1071` `app_.settings().airmouse.keys[code] = action_name(acts[i]);`. Nothing stops the user from taking Accept or a direction off every button (gap G7) |
| P-M5 | New buttons appear when pressed | `:1121-1131` | press an unknown button on this page | reader | T-core:485 (pairing) | AGENTS:626-628 | complete | `:1129` `it->second->set_value("New - assign an action");` |
| P-M6 | Reset to defaults | `:1106-1113` | OK | clears `keys` and `labels` | T-core:448 | AGENTS:628-631 | complete | `:1108-1109` |
| **Network** | | | | | | | | |
| P-N1 | Per interface: Status, IP address, Link speed, Gateway, DNS, MAC address | `:444-447`, `:457-483` | read-only | ctl X9 | T-core:197, :215 | F-README:17 (page) | complete | `:469-475`; without a Wi-Fi interface a row `"Adapter"` / `"None detected"` |
| P-N2 | Scan for networks | `:449`, `:485-498`, `:512` | OK | ctl X22 | none | F-README:17 (page) | complete | `:497` strength words from dBm: `"Excellent"`, `"Good"`, `"Fair"`, `"Weak"`. The box has no Wi-Fi (`OS:profiles/elitedesk-705-g5.sh:13`), not checkable there |
| P-N3 | Join a network | `:499-509` | OK on a network → password on the on-screen keyboard | ctl X23 | none | F-README:17 (page) | partial | Every network asks for a password (the scan carries no security flag, `OS:session/bin/foyer-ctl:804`); the connected network is not marked (`wifi status` is never called); one message for every failure (`settings.cpp:504` `"Could not connect (check the password)"`); no forget or disconnect row; a failed try stays saved (foyer-ctl:810-819 saves before it knows) |
| **Bluetooth** | | | | | | | | |
| P-B1 | Bluetooth on/off | `:521-524`, `:538-548` | OK | ctl X24, X26 | none | F-README:18 (page) | partial | Foyer waits for the word `unavailable` (`:542` `available_ = r.ok && !s.empty() && s != "unavailable";`); foyer-ctl prints only `powered` or `off`, also without an adapter (`OS:session/bin/foyer-ctl:830-834`). The texts `"No adapter"` (`settings.cpp:544`) and `"No Bluetooth adapter detected"` cannot appear while foyer-ctl is installed; a box without Bluetooth shows "Off" and the switch does nothing visible (`bt power` always exits 0, foyer-ctl:849-851) |
| P-B2 | Search for devices | `:525-529` | OK | ctl X25 | none | F-README:18 (page) | complete | `:527` `"Searching for 10 seconds… put your device in pairing mode"` |
| P-B3 | Device list, pair | `:530-533`, `:550-569` | OK on a device | ctl X27, X28 | none | F-README:18 (page) | partial | Every device says `"Pair"` (`:558`), paired and connected ones too: foyer-ctl's list has no state (`foyer-ctl:835-837`). No row to disconnect or forget a device |
| **Launcher** | | | | | | | | |
| P-L1 | Clock on/off | `:962`, `:951-960`; `src/screens/shell.cpp:210`, `:669` | OK | `clock.enabled` | none | F-README:18 (page) | partial | **Verified offscreen**: after switching it off and going back, the clock is still in the top bar (and `settings.toml` says `enabled = false`). The visibility is set only when the shell is built (shell.cpp:210 `clock_->visible = app_.settings().clock;`) and the text stops updating (shell.cpp:669), so the clock stays and freezes until Foyer restarts |
| P-L2 | Clock format (24-hour / 12-hour) | `:963-969` | OK | `clock.format` | none | F-README:18 (page) | complete | `:966` `st.clock_format == "%H:%M" ? "%I:%M %p" : "%H:%M"`; a hand-written format shows as "12-hour" and the next press replaces it |
| P-L3 | Dim when idle | `:971` | OK | `screensaver.enabled` | none | F-README:18 (page) | complete | see S18 |
| P-L4 | Idle time (1-60 min) | `:972-979` | Left/Right | `screensaver.idle_seconds` | none | F-README:18 (page) | complete | `:975` `std::clamp(v + (a == Action::Right ? 60 : -60), 60, 3600)` |
| P-L5 | Gamepad on/off | `:981` | OK | `input.gamepad` | none | F-README:18 (page) | complete | hint `"Applies after restarting the launcher"` |
| P-L6 | Mouse click selects | `:982`; `src/core/app.cpp:870-875` | OK | `input.mouse_select` | T-engine:304 | F-README:18 (page) | partial | The switch has an effect only while Air mouse → Pointer is on: app.cpp:871 `if (!settings_.airmouse.pointer) break;` comes before :874 `settings_.mouse_select`. The row says nothing of that |
| P-L7 | Air mouse remap (link) | `:983-985` | OK | none | none | AGENTS:627 | complete | `:985` `open_settings_page(app_, "airmouse");` |
| P-L8 | Start app on boot | `:987-998` | choice sheet: None or any app | `launcher.autostart` (`:app ID`) | none | F-README:18 (page) | complete | `:990` `cmds.push_back(":app " + id);` (see L11) |
| **Weather** | | | | | | | | |
| P-W1 | Show on home screen | `:1198-1206` | OK | `weather.enabled` | T-weather:284 | OS-README:69-72; AGENTS:183-187 | complete | `:1205` `if (w.enabled) app_.refresh_weather();` |
| P-W2 | Location (search) | `:1207`, `:1230-1258` | keyboard → list of matches | curl (X34) | T-weather:131, :193 | OS-README:71; AGENTS:191-192 | complete | `:1237` `"Location search failed (offline?)"`, `:1238` `"No matches for …"` |
| P-W3 | Coordinates | `:1208`, `:1260-1283` | keyboard, `lat, lon` | none | none | OS-README:72 | complete | `:1268` range check; `:1278` `w.country = "";   // manual: NWS alerts are tried; a 400 means "not covered"` |
| P-W4 | Units | `:1209`, `:1169-1174`, `:1285-1298` | choice sheet | `weather.units` | T-weather:284 | OS-README:72; AGENTS:192-193 | partial | **Verified offscreen**: the row and the sheet read `Celsius (▯▯, km/h)` / `Fahrenheit (▯▯, mph)`. `:1173` `"Celsius (\xC2\xB0C, km/h)"`: `\xB0C` is taken as one hex escape; the compiler says `settings.cpp:1172:15: warning: hex escape sequence out of range` (four times). The choice itself works |
| P-W5 | Refresh now | `:1210-1213`, `:1176-1183` | OK | curl (X33, X35) | none | AGENTS:204-206 | complete | value `"Updating…"`, `"Never"` or `"Updated " + age` |
| P-W6 | Data (source line) | `:1214` | read-only | none | none | OS-README:72-74 | complete | `"Open-Meteo · alerts: NWS (US)"` |
| **System** | | | | | | | | |
| P-Y1 | Foyer: Version, Config, Theme | `:575-580` | read-only | none | none | F-README:18 (page) | complete | verified offscreen: "Version 3.0.0.0", the config dir, "Midnight" |
| P-Y2 | Device: Name, Time zone, Storage, Memory, Temperature, Uptime | `:581-584`, `:594-604` | read-only | ctl X30 | none | F-README:18 (page) | complete | `:599-600` the six keys; foyer-ctl emits all six (`OS:session/bin/foyer-ctl:1084-1098`). Time zone is shown, never set (gap G1) |
| P-Y3 | Sync clock (NTP) | `:586-588` | OK | ctl X29 | none | F-README:18 (page) | complete | `:587` toast `"Clock synced"` / `"Sync failed"` |
| P-Y4 | Restart launcher | `:589` | OK | init restarts the session | none | F-README:18 (page) | complete | `app_.quit();` |
| **Stats** | | | | | | | | |
| P-T1 | Live figures: CPU (graph, per core), Load, Processes, Uptime, RAM, Swap, Storage, Disk I/O, GPU, Temperature, Network (graph) | `:615-650`, `:743-793` | read-only, every 2 s | ctl X31 | T-core:275, :347; T-engine:426, :450 | F-README:20-21; `plans/stats-panel.md` | complete | `:732` `ctl("sys", "stats", {"--top", std::to_string(kTopProcs)})` |
| P-T2 | Top processes, end one | `:651-662`, `:795-841` | OK on a process → confirm | ctl X32 | T-core:275 | `plans/stats-panel.md` | complete | `:833` `"Sends SIGTERM to process " + std::to_string(pid) + "."`; foyer-ctl's reason for a refusal (stderr) is not shown, the toast is `"Could not end " + name` (`:838`) |
| **Power** | | | | | | | | |
| P-P1 | Sleep | `:851` | OK, at once | ctl X5 | none | F-README:18 (page) | complete | `app_.execute(":sleep");`; the only power action without a question. Needs the box |
| P-P2 | Restart / Shut down | `:852-853`, `:847-850` | OK, then confirm | ctl X3, X4 | none | F-README:18 (page) | complete | `:848` `std::make_unique<ConfirmDialog>(app_, title + "?", "", title, "Cancel",`, focus on Cancel (kit.cpp:272) |
| P-P3 | Restart launcher | `:854` | OK | none | none | F-README:18 (page) | complete | `app_.quit();` (the same row as P-Y4) |

## 1.4 Weather widget

| # | feature | where | reach | needs | test | doc | status | evidence |
|---|---|---|---|---|---|---|---|---|
| WX1 | Weather card on the Home tab (place, temperature, condition icon and word, humidity, wind) | `src/screens/shell.cpp:287-463`, `:503-509`, `:678-702`; `src/core/weather.cpp` | Home tab, top right; never focusable | `[weather]` settings; `curl`; cache in the state dir | T-weather:95, :166, :237 | OS-README:69-76; AGENTS:183-210 | complete | **Verified offscreen** from a prepared cache: "Chicago, Illinois, US", "28°F", "Light snow", "80% RH · 12 mph". shell.cpp:504 `// non-focusable corner panel (never in the focus order)`; shown only when enabled, a location is set and a snapshot exists (shell.cpp:681) |
| WX2 | Weekday names of the three-day strip | `src/screens/shell.cpp:291-303`, `:437-448` | on the card | the forecast's dates | T-weather:166 parses the days; no test for the weekday | OS-README:70 "3-day strip" | broken-by-read | **Verified offscreen**: the cached days 2026-12-27/28/29 (Sunday to Tuesday) read "Sun Mon Tue" with `TZ=UTC` and `TZ=Europe/Berlin`, and "Sat Sun Mon" with `TZ=America/Chicago`. shell.cpp:298 `time_t t = timegm(&tm);` then :301 `localtime_r(&t, &lt);`: midnight UTC is the evening before in every zone west of UTC. Right on the box today only because it has no time zone. Confidence high |
| WX3 | NWS alert strip (the two most severe; red for Severe and Extreme) | `src/screens/shell.cpp:321-330`, `:423-436`; `src/core/weather.cpp:416-436`; `src/core/weather.hpp:65` | on the card | `curl` to api.weather.gov with a User-Agent; country `US` or manual coordinates | T-weather:137, :209 | OS-README:70-71; AGENTS:194-199 | complete | shell.cpp:424 `size_t na = s.alerts.size() > 2 ? 2 : s.alerts.size();`; verified offscreen ("Winter Storm Warning · Sev…" in red, "Wind Chill Advisory · Moderate"). A long first line is cut off with "…" as seen. The expiry time is stored and used only to sort (weather.cpp:273): a cached alert stays on the card until the next successful fetch |
| WX4 | Last-good cache, stale mark | `src/core/weather.cpp:280-369`; `src/screens/shell.cpp:408-411`; `src/core/app.cpp:186-188` | automatic | `$XDG_STATE_HOME/foyer/weather.cache` | T-weather:237, :262, :271 | OS-README:75-76; AGENTS:201-204 | complete | shell.cpp:410 `if (s.fetched && now > s.fetched + 3 * 3600)` → `"Updated " + weather_age(…)` |
| WX5 | Refresh times (at start, every 30 min while no app runs, on demand) | `src/core/app.cpp:619-633`, `:898-899`, `:958` | automatic; Weather → Refresh now | `curl` | none | AGENTS:204-206 | complete | app.cpp:958 `if (now - last_weather_ > 30 * 60 * 1000 && !app_fg) refresh_weather();`; a failed fetch is only logged (weather.cpp:413, :434) |
| WX6 | "Feels like" temperature | `src/core/weather.cpp:115`, `:194`, `:289`, `:319` | nowhere | Open-Meteo `apparent_temperature` | T-weather:166 (parsed value) | none | dead | Asked for, parsed (weather.cpp:194 `s.apparent = …`) and written to the cache (:289); no screen reads `apparent` |

## 1.5 On-screen keyboard and file picker

| # | feature | where | reach | needs | test | doc | status | evidence |
|---|---|---|---|---|---|---|---|---|
| K1 | On-screen keyboard (digits and letters, one-shot shift, a symbols layer, space, backspace key, Done; hidden text with show/hide for passwords) | `src/screens/keyboard.cpp:13-179` | every text row: Wi-Fi password, weather search and coordinates, names and commands in the layout editor | none | none | F-README:21 "an on-screen keyboard" | complete | keyboard.cpp:42-50 the two layers; :92-97 the bottom row; :154-159 Done hands over the text, also an empty one. The caret is always at the end (:36 `field_->set(shown + "\|");`): text can only be changed from its end (gap G6) |
| K2 | Typing with a real keyboard into the sheet | `src/screens/keyboard.cpp:166-172`; `src/core/app.cpp:839`, `:844-847` | any USB keyboard | SDL text input | none | the sheet's own hint (keyboard.cpp:135 `"A physical keyboard works too"`) | undocumented | app.cpp:839 `if (k == SDLK_BACKSPACE && engine_->dispatch_text("\b")) return;` |
| K3 | The remote's Backspace button erases a character | `src/input/action.hpp:117`; `src/core/app.cpp:720-763` | Backspace on the air mouse while the keyboard sheet is open | the air-mouse reader | T-core:448 checks only that the button maps to Back | AGENTS:629-630 (maps it to Back) | broken-by-read | action.hpp:117 `case 0x07002A: return "Back";     // also erases in text fields`. The erasing exists only for SDL key events (app.cpp:839); the remote's nodes are grabbed and its buttons arrive through `on_airmouse`, which only calls `dispatch(a)` (app.cpp:762). On the sheet Back is not handled (keyboard.cpp:178 `return false;   // Back pops (engine default)`), so this button closes the keyboard and the typed text is gone. Confidence high by reading; needs the remote to see |
| K4 | Image picker | `src/screens/keyboard.cpp:181-222` | Wallpaper → Image…; app editor artwork rows | files in `/etc/foyer/art` and the data dirs' `art/`, `icons/` | none | OS-README:113 lists `art/` | complete | keyboard.cpp:221 `"No images found. Copy some into " + dir_` |

## 1.6 Input devices

| # | feature | where | reach | needs | test | doc | status | evidence |
|---|---|---|---|---|---|---|---|---|
| I1 | Keyboard | `src/input/action_mapper.cpp:5-16`; `src/core/app.cpp:818-843` | arrows; Enter, keypad Enter, Space = OK; Esc, Backspace = Back; Home; Tab, Menu = quick panel; volume and mute keys; F12 | SDL | T-core:137 | F-README:57 | complete | app.cpp:828-833; held arrows repeat, other keys do not (:837) |
| I2 | Gamepad | `src/input/action_mapper.cpp:19-45`; `src/core/app.cpp:204-208`, `:848-863` | D-pad, left stick, A = OK, B = Back, Guide = Home, Start = quick panel, LB = volume up, RB = volume down | SDL gamepad; `input.gamepad` | T-core:147 | F-README:3 "gamepad/remote-friendly" | complete | action_mapper.cpp:30-31 `LEFT_SHOULDER: return Action::VolUp;`, `RIGHT_SHOULDER: return Action::VolDown;`. By reading only: a held D-pad does not repeat (only `SDL_EVENT_GAMEPAD_BUTTON_DOWN`, app.cpp:851), and no button gives Mute or Power. No gamepad on the box |
| I3 | Air-mouse reader (XING WEI 2.4G): reads the remote's event nodes itself, keyed by HID usage; grabs them; makes its own key repeat; follows unplug/replug | `src/input/airmouse.cpp`; `src/core/app.cpp:225-250`, `:696-763` | the remote | `FOYER_EVDEV` + libevdev; `/dev/input`; `input.airmouse.*` | T-core:434, :448, :485 | AGENTS:625-634 | complete | airmouse.cpp:194 `ioctl(fd, EVIOCGRAB, on ? 1 : 0)`; repeat `REPEAT_DELAY_US = 400000`, `REPEAT_RATE_US = 80000` (airmouse.hpp:63-64), used for the four directions only (app.cpp:735); device found by a case-blind match on the USB strings (airmouse.cpp:105-118, default `"XING WEI"`). Needs the remote to judge |
| I4 | Remote buttons sent on to the running app (uinput proxy) | `src/input/uinput_proxy.cpp`, `uinput_proxy.hpp:32-40`; `src/core/app.cpp:237-247`, `:750-759` | the remote while an app runs | `/dev/uinput` | T-core:472 | none (AGENTS:632-633 says the opposite, Part 3) | undocumented | uinput_proxy.hpp:35-40: the four directions → arrow keys, Accept → `KEY_ENTER`, Back → `KEY_ESC`; nothing else reaches the app. Two virtual devices, `"Foyer remote keyboard"` and `"Foyer remote pointer"` (uinput_proxy.cpp:35, :45). If uinput cannot be opened the nodes are released instead (app.cpp:694-695) |
| I5 | Pointer in the launcher (hover moves the focus, wheel scrolls, left click = OK, right click = Back) | `src/ui/engine/engine.cpp:215-262`; `src/core/app.cpp:864-883` | a mouse or the remote's motion, after Air mouse → Pointer is switched on | `input.airmouse.pointer`, `input.mouse_select` | T-engine:304, :348 | AGENTS:627 (the page) | complete | engine.cpp:231 ignores moves under 6 px (`if (dx * dx + dy * dy < 36.f) return;`); off by default, and no cursor is drawn (settings.cpp:1093). Needs the TV to judge |
| I6 | Global keys from other devices while an app runs | `src/input/evdev_global.cpp:104-112`; `src/core/app.cpp:210-224`, `:885-887` | Home, Menu, volume keys on any keyboard; Guide on a gamepad | `FOYER_EVDEV`; `/dev/input` | none | F-README:38-39 "global Home/volume keys" | complete | evdev_global.cpp:104-112 `KEY_HOME`, `KEY_HOMEPAGE`, `KEY_TV` → Home; `KEY_MENU`, `KEY_COMPOSE` → Menu; volume up/down, mute; `BTN_MODE` → Home. Used only while an app is alive (app.cpp:887); the remote's own nodes are skipped (app.cpp:215) |
| I7 | HDMI-CEC | `src/input/cec.cpp`, `cec.hpp`; `src/core/app.cpp:252-254`; `CMakeLists.txt:12` | nowhere | libcec; build option `FOYER_CEC` | none | F-README:47 "`FOYER_CEC` (off)" | dead | `option(FOYER_CEC "Build with HDMI-CEC support (libcec)" OFF)`; no package turns it on (`OS:aports/foyer/APKBUILD:28` has only `-DFOYER_EVDEV=ON`). With it on, app.cpp:253 only constructs the object: `init()`, `standby()`, `active()` have no caller, and the callback is empty (cec.cpp:10 `// Map CEC messages to actions here (Phase 3).`) |

## 1.7 Power

| # | feature | where | reach | needs | test | doc | status | evidence |
|---|---|---|---|---|---|---|---|---|
| W1 | Power menu (Sleep / Restart / Shut down) | `src/core/app.cpp:575-588`, `:801` | the remote's Power button while the launcher is in front | none | none | AGENTS:631 "Power `0x010081` → power menu" | complete | app.cpp:578 `"Power", std::vector<std::string>{"Sleep", "Restart", "Shut down"}`; Sleep at once, the other two after a question. While an app runs the same button opens the in-app menu instead (app.cpp:754) |
| W2 | Sleep, restart, shut down | `src/core/app.cpp:503-505` | power menu, quick panel, Power page, `:sleep` `:restart` `:shutdown` | ctl X3, X4, X5 | none | F-README:18 (Power page) | complete | app.cpp:505 `jobs_->run(ctl("power", "suspend"), nullptr);`. By reading: the suspend job holds Foyer's only job worker until the box wakes. Needs the box |
| W3 | The remote's Power button never reaches acpid | `src/input/airmouse.cpp:147-157`; `src/core/app.cpp:704`, `:709` | automatic | the grab of the remote's System Control node | none | AGENTS:633-634 | complete | app.cpp:704 `bool system = on && !yield;`. It holds only while Air mouse → Enable is on (P-M2) |
| W4 | Own entries in the quick panel (`[[power]]`) | `src/core/model.cpp:368-374`; `src/screens/quick_panel.cpp:97-107` | hand-edited `layout.toml` | `[[power]] title, command` | T-model:194 (the shipped file parses) | none | undocumented | quick_panel.cpp:104 every entry but `:quit` asks first; any command works, also a shell command. Shipped: Restart UI, Sleep, Reboot, Shut down (`data/layout.toml:27-41`); the editor keeps the entries and has no row for them |
| W5 | Direct power calls (`Foyer::power`) | `src/platform/power.cpp:5-20`, `power.hpp` | nowhere | OpenRC commands, `/sys/power/state` | none | FORK.md:33 (history) | dead | Compiled (`src/CMakeLists.txt:9`), no caller: `grep "power::"` finds nothing outside the two files. It also holds `hibernate()` and `hybrid()`, which no UI offers |

## 1.8 Configuration: every key Foyer reads

Short file names in these tables: `app.cpp`, `model.cpp`, `model.hpp`, `weather.cpp`, `weather.hpp` are in `src/core/`; `shell.cpp`, `settings.cpp`, `quick_panel.cpp` in `src/screens/`. Columns here follow the brief's list for keys. **status** uses the same words: a key is `complete` when it is read, does what its name says and is either written by a settings row or shown in the shipped default file; `undocumented` when it works and appears neither in the shipped file nor in a document.

### settings.toml

Read by `load_settings` (`src/core/model.cpp:198-284`), written by `save_settings` (`:286-317`). Every save rewrites the whole file from memory: comments and unknown keys in a hand-edited file are lost (`:316`, header `"# Foyer settings (written by the Settings screens; safe to hand-edit)"`). Defaults in code: `src/core/model.hpp:61-105`. Shipped file: `data/settings.toml` (copied to the config dir on the first run, `src/core/app.cpp:365-373`).

| key | type | default in code | shipped default | read at (`model.cpp`) → used at | written by a settings row | status | note |
|---|---|---|---|---|---|---|---|
| `appearance.theme` | string | `"default"` | `"default"` | :205 → `app.cpp:404` | Appearance → Theme (P-A1) | complete | |
| `appearance.accent` | string | `""` | `""` | :206 → `model.cpp:578` | Appearance → Accent colour (P-A2) | complete | `"#RRGGBB"`; anything else is ignored |
| `appearance.wallpaper` | string | `""` | `""` | :207 → `model.cpp:579-584` | Appearance → Wallpaper (P-A3) | complete | `""`, `"focused-art"`, `"#RRGGBB"` or a path |
| `appearance.ui_scale` | int | 100 (clamp 50-250, :277) | 100 | :208 → `app.cpp:413` | Display → UI scale (50-200) | complete | |
| `appearance.overscan` | int | 0 (clamp 0-20, :278) | 0 | :209 → `app.cpp:413` | Display → TV safe area (0-10) | complete | |
| `appearance.reduce_motion` | bool | false | false | :210 → `model.cpp:585` | Appearance → Reduce motion | complete | |
| `appearance.motion_speed` | float | 1.0 | 1.0 | :211 → `model.cpp:586`, `src/ui/engine/engine.cpp:44` (clamp 0.25-4) | Appearance → Animation speed | complete | |
| `sound.enabled` | bool | true | true | :214 → `app.cpp:190` (at start) | Audio → UI sounds | complete | needs a restart |
| `sound.volume` | int | 7 (clamp 0-10, :279) | 7 | :215 → `app.cpp:193`, `src/render/sound.cpp:25` | none | partial | No row. 0 does not silence: `sound.cpp:25` `if (volume <= 0 \|\| volume >= Foyer::MAX_VOLUME) return;` leaves the samples at full level |
| `clock.enabled` | bool | true | true | :218 → `shell.cpp:210`, `:669` | Launcher → Clock | partial | applied only when the shell is built (P-L1) |
| `clock.format` | string | `"%H:%M"` | `"%H:%M"` | :219 → `shell.cpp:672` | Launcher → Clock format | complete | any strftime text by hand; the row knows two |
| `screensaver.enabled` | bool | true | true | :222 → `app.cpp:959` | Launcher → Dim when idle | complete | |
| `screensaver.idle_seconds` | int | 300 (no clamp) | 300 | :223 → `app.cpp:960` | Launcher → Idle time (60-3600) | complete | a hand-set value under 60 shows as "0 min" |
| `screensaver.dim_percent` | int | 70 (clamp 0-100, :280) | 70 | :224 → `app.cpp:970` | none | complete | file only |
| `input.gamepad` | bool | true | true | :227 → `app.cpp:204` (at start) | Launcher → Gamepad | complete | needs a restart |
| `input.gamepad_mappings` | string | `""` | `""` | :228 → `app.cpp:206-207` | none | complete | path of an SDL mappings file; file only |
| `input.mouse_select` | bool | false | false | :229 → `app.cpp:874` | Launcher → Mouse click selects | partial | read only after `airmouse.pointer` passed (`app.cpp:871`), see P-L6 |
| `input.airmouse.enabled` | bool | true | absent | :234 → `app.cpp:212`, `:699`, `:747` | Air mouse → Enable | complete | see P-M2 for the way back |
| `input.airmouse.pointer` | bool | false | absent | :235 → `app.cpp:708`, `:865` | Air mouse → Pointer | complete | |
| `input.airmouse.match` | string | `"XING WEI"` | absent | :236 → `app.cpp:214`, `:236` | none | undocumented | which USB device is "the remote"; no row, not in the shipped file, AGENTS names only the section |
| `input.airmouse.keys.<code>` | table, decimal usage code → action name | empty; defaults `src/input/action.hpp:107-126` | absent | :237-249 → `app.cpp:677-682` | Air mouse → button rows, Reset | complete | T-model:219 |
| `input.airmouse.labels.<code>` | table, code → text | empty | absent | :237-249 → `settings.cpp:1017-1019` | none (Reset only clears it, `settings.cpp:1109`) | undocumented | renames a button row; file only |
| `weather.enabled` | bool | true | true | :254 → `app.cpp:631`, `shell.cpp:681` | Weather → Show on home screen | complete | |
| `weather.place` | string | `""` | `""` | :255 → `app.cpp:625` | Weather → Location / Coordinates | complete | |
| `weather.latitude`, `weather.longitude` | float | 0, 0 (= not set) | 0, 0 | :256-257 → `app.cpp:626-627` | Weather → Location / Coordinates | complete | |
| `weather.country` | string | `""` | `""` | :258 → `app.cpp:628`, `weather.hpp:65` | Weather → Location (code) / Coordinates (`""`) | complete | `""` or `"US"` lets the alert fetch run |
| `weather.units` | string | `"celsius"` | `"celsius"` | :259 (anything but `"fahrenheit"` becomes celsius, :282) → `app.cpp:629` | Weather → Units | complete | |
| `weather.forecast_days` | int | 3 (clamp 1-7, :281) | 3 | :260 → `app.cpp:630`, `weather.cpp:117` | none | partial | No row. More than 3 days are fetched and cached, the card has three slots (`shell.cpp:437` `for (int i = 0; i < 3; ++i)`) |
| `launcher.autostart` | string | `""` | `""` | :263 → `app.cpp:446` | Launcher → Start app on boot | complete | any command by hand |
| `launcher.asset_budget_mb` | int | 96 (clamp 16-2048, :266) | 96 | :265 → `app.cpp:387` | none | complete | file only; the profile field that should set it does not reach a flashed image (Part 2, M6) |
| `[[hotkeys]]` `key`, `command` | array of tables | none | absent | :268-276 → `app.cpp:820-821` | none | undocumented | keyboards only (L12) |
| (struct field `clock_24h`) | bool | true (`model.hpp:93`) | — | never | none | dead | `bool clock_24h = true;` is neither loaded, saved nor used |

Keys in the shipped file that no code reads: none. Keys the code reads that the shipped file lacks: `[input.airmouse]` (all five) and `[[hotkeys]]`.

### layout.toml

Read by `load_layout` (`src/core/model.cpp:333-376`), written by `save_layout` (`:378-413`; the short form `apps = [...]` comes back as `[[tab.row.tile]]` tables). Shipped: `data/layout.toml`.

| key | type | default in code | shipped default | read at | written by | status | note |
|---|---|---|---|---|---|---|---|
| `[[tab]] id` | string | slug of the title (:346) | `home`, `apps`, `settings` | :344 | layout editor (new tabs) | complete | |
| `[[tab]] title` | string | `""` | `Home`, `Apps`, `Settings` | :343 | Tab editor → Name | complete | |
| `[[tab]] kind` | string | `"rows"` | `library`, `settings` on two tabs | :345 → `shell.cpp:252-254` | none (kept on save) | complete | a library or settings tab cannot be added from the UI |
| `[[tab.row]] title` | string | `""` | `Watch`, `Live` | :352 | Row editor → Title | complete | |
| `[[tab.row]] size` | string `small`/`medium`/`large` (also `s`, `m`, `l`, `hero`) | medium | `large` on "Watch" | :353, :187-189 | Row editor → Tile size | complete | |
| `[[tab.row]] apps` | array of ids | none | `["jellyfin", "youtube", "amazon"]`, `["twitch", "iptv"]` | :359-361 | none (rewritten as tiles) | complete | T-model:57 |
| `[[tab.row.tile]] app` | string | `""` | — | :323 | Row editor → Add tile | complete | |
| `[[tab.row.tile]] size` | string | the row's size | — | :328-329 | Row editor → tile options | complete | |
| `[[tab.row.tile]] title`, `command`, `icon`, `background` | string | `""` | — | :324-327 → `shell.cpp:145-148` | none | partial | inline tiles: file only (S6) |
| `[[power]] title`, `command` | string | none | Restart UI `:quit`, Sleep `:sleep`, Reboot `:restart`, Shut down `:shutdown` | :368-374 → `quick_panel.cpp:97-107` | none (kept on save) | complete | W4 |

### apps.d/*.toml

Read by `parse_app` / `load_apps` (`src/core/model.cpp:416-460`) from `apps.d/` of every data dir; the config dir wins (`:438`). Written by `save_app` (`:462-474`) into the config dir. Shipped by Foyer: `amazon`, `iptv`, `jellyfin`, `twitch`, `youtube`; by the foyer-os package `foyer-vacuumtube`: `vacuumtube`.

| key | type | default in code | shipped | read at | written by | status | note |
|---|---|---|---|---|---|---|---|
| `id` | string | the file name without `.toml` | absent | :420 | none | undocumented | overrides the id from the file name |
| `title` | string | the id (:432) | in all | :421 | app editor | complete | |
| `subtitle` | string | `""` | in all | :422 | app editor | complete | youtube: `"TV mode, via Red"` |
| `command` | string | none; a file without it is skipped with the warning `": no command"` (:452) | in all, `foyer-app NAME` | :423 | app editor | complete | |
| `icon` | path | `""` | in all | :424 | app editor → Logo | complete | youtube: `"icons/red.svg"` |
| `tile` | path | `""` | absent | :425 | app editor → Tile art | complete | |
| `hero` | path | `""` | absent | :426 | app editor → Background art | complete | |
| `background` | `#RRGGBB` | `""` (tile colour `#1E222E`, `shell.cpp:40`) | in all | :427 | app editor → Tile colour | complete | |
| `args` | array of strings | empty | absent | :428-429 → `:61-68` | none (kept on save) | undocumented | appended, shell-quoted; T-model:90 |
| `env` | table of strings | empty | absent | :430-431 → `:61-68` | none (kept on save) | undocumented | put in front as `K=V`; T-model:90 |
| `hidden` | bool | false | absent | :455 | none | undocumented | P-E9 |

Keys in a shipped app file that no code reads: none.

### theme.toml

Read by `apply_theme_table` and `load_theme` (`src/core/model.cpp:503-588`); never written by Foyer. Code defaults: `src/ui/engine/tokens.hpp:12-48`; they equal the shipped `data/themes/default/theme.toml`. No settings row changes a theme file; Accent colour, Wallpaper and the motion rows lay their values over the theme (`:577-586`).

| key | type | default in code = shipped default theme | read at | status | note |
|---|---|---|---|---|---|
| `[meta] title`, `author` | string | "Midnight", "Foyer" | :492-493 | complete | shown in the theme list |
| `[meta] inherit` | string | none | :566 | complete | used by `light` and `oled`; T-model:118 |
| `[colors] bg`, `surface`, `surface_hi`, `accent`, `on_accent`, `text`, `text_dim`, `danger`, `focus_ring`, `shadow`, `scrim` | `#RRGGBB[AA]` | `#0B0D12`, `#171A22`, `#232733`, `#4F8CFF`, `#FFFFFF`, `#F4F6FA`, `#9AA3B5`, `#F25555`, `#FFFFFF`, `#00000099`, `#000000B0` | :509-512 | complete | |
| `[fonts] body`, `display` | file name | `Inter-Medium.ttf` twice | :522 | complete | a file in the theme dir or a bundled name |
| `[type] xs`, `sm`, `md`, `lg`, `xl`, `hero` | number (dp) | 18, 22, 27, 34, 48, 76 | :525-526 | complete | |
| `[shape] radius_sm`, `radius_md`, `radius_lg`, `focus_ring_width`, `focus_scale` | number | 10, 16, 24, 4, 1.07 | :529-530 | complete | |
| `[layout] page_margin`, `tile_width`, `tile_aspect`, `tile_gap` | number | 72, 300, 1.7778, 26 | :533-534 | complete | these also decide whether Down reaches the next row (S11) |
| `[motion] speed` | number | 1.0 | :536 | complete | |
| `[wallpaper] mode`, `dim`, `blur` | string, number, number | `focused-art`, 0.55, 28 | :538, :544-545 | complete | |
| `[wallpaper] image` | path | none; absent from the three shipped themes | :539-543 | complete | the only theme key the code reads that no shipped theme has |
| `[breakpoint.<xs\|sm\|md\|lg>]` + any table above | table | shipped: `xs.layout`, `sm.layout` | :571-572 | complete | T-model:118 |

Every key of the three shipped themes is read.

### Legacy import, environment, command line

| # | feature | where | reach | needs | test | doc | status | evidence |
|---|---|---|---|---|---|---|---|---|
| C1 | One-time import of big-launcher's `layout.xml` + `config.ini` | `src/core/model.cpp:590-711`; `src/core/app.cpp:347-355`; `src/core/config.cpp`, `src/core/layout_model.cpp` | first start with a `layout.xml` and no `layout.toml` in the config dir, or `-l FILE` / `-c config.ini` | libxml2 | T-model:150; T-core:28, :90 | F-README:33 | complete | model.cpp:680-681 `if (fs::exists(lt, ec)) return false;`; entries become app files and tiles, `:` commands become inline tiles, sidebar commands become `[[power]]`; toast `"Imported N apps from …"`. It maps `foyer-app red` and `htpc-red` to the app id `youtube` (model.cpp:598-599), see the Red list |
| C2 | env `FOYER_CONF` | `src/main.cpp:72-73` | default config dir | — | none | `--help` text (main.cpp:20) | complete | `o.config_dir = env && *env ? env : "/etc/foyer";`; `session.sh` passes `-c` as well |
| C3 | env `FOYER_HDR` | `src/core/app.cpp:283-287` | set by `session.sh` | — | none | AGENTS:77 | complete | `return e && std::string(e) == "1" && opt_.screenshot.empty();` shows the SDR rows (P-D4..6) |
| C4 | env `FOYER_DATA_DIR` | `src/core/model.cpp:114`; `src/render/util.cpp:180` | developer runs | — | none | F-README:53-54 | complete | an extra data dir after the config dir |
| C5 | env `FOYER_ISOLATED` | `src/core/model.cpp:113` | tests | — | T-model:120, :206 use it | none | undocumented | `if (getenv("FOYER_ISOLATED")) return v;   // tests: config dir only` |
| C6 | env `FOYER_LOG_STDERR` | `src/core/app.cpp:42-43` | boot tests (`OS:scripts/make-image.sh:193`) | — | none | none | undocumented | console log level; default `warn` |
| C7 | env `XDG_STATE_HOME`, `HOME` | `src/core/app.cpp:34-36`, `:67-69` | log and state directory | — | none | AGENTS:642 (the resulting path) | complete | `foyer.log` is emptied by every Foyer start, the in-app menu's process included (app.cpp:39, second argument `true`) |
| C8 | env `PATH` gets `/usr/local/sbin:/usr/local/bin` in front | `src/core/app.cpp:53-63` | automatic | — | none | none | undocumented | `// init-spawned sessions lack /usr/local/bin (app wrappers live there)` |
| C9 | env `SDL_VIDEO_DRIVER` | `src/core/app.cpp:299-302` | `session.sh:145` sets `kmsdrm` when gamescope fails | — | none | none | undocumented | unset: `offscreen,dummy` for screenshots, `x11` for the overlay |
| C10 | env `FOYER_APP_PID`, `FOYER_APP_TITLE` | `src/screens/quick_panel.cpp:46`, `:70`; set at `src/core/app.cpp:569-570` | Foyer → its own overlay process | — | none | none | undocumented | internal to the in-app menu (L9) |
| C11 | Command line: `-c/--config`, `-l/--layout`, `--window`, `--size`, `--screenshot`, `--open`, `--keys`, `--overlay`, `-d/--debug`, `-v`, `-h` | `src/main.cpp:16-68` | shell | — | none | `--help`; F-README:53-54 shows five of them | complete | main.cpp:40-52. `--debug` adds a frame count to the log every 5 s (app.cpp:974-977) |

## 1.9 External commands Foyer runs

Every command goes through `/bin/sh`: jobs with `popen` on one worker thread (`src/jobs/job_queue.cpp:84`; a job's success is its exit status 0, `:125-126`), apps with `fork` + `/bin/sh -c` (`src/platform/process.cpp:99`). `foyer-ctl` commands are built by `ctl()` (`src/platform/sysctl.cpp:28-36`: `foyer-ctl GROUP CMD` plus shell-quoted arguments) and found through `PATH`. The jobs run one after the other, with no time limit and no way to cancel.

"foyer-ctl side" names the lines in `OS:session/bin/foyer-ctl`. **status** `complete` = the subcommand exists, the arguments fit, and Foyer reads what is printed; the verdicts that are not a plain match are spelled out in Part 2.

| # | command | called from | what Foyer expects | foyer-ctl side | status | verdict |
|---|---|---|---|---|---|---|
| X1 | `foyer-ctl display mode/confirm` | `src/core/app.cpp:440` | nothing (result unused) | :665-669 removes `.prev` and `.pending`, prints `OK` | complete | match |
| X2 | `foyer-ctl display mode/revert` | `src/core/app.cpp:440` | nothing | :670-679 restores `.prev`, restarts the session; `FAIL nothing to revert`, exit 1 | complete | match; a failure is not shown |
| X3 | `foyer-ctl power reboot` | `src/core/app.cpp:503` | nothing | :1156 | complete | match |
| X4 | `foyer-ctl power shutdown` | `src/core/app.cpp:504` | nothing | :1155 | complete | match |
| X5 | `foyer-ctl power suspend` | `src/core/app.cpp:505` | nothing | :1157-1167 `be_suspend`, then `sys gpu/clock` | complete | match; on OpenRC the job returns only after the box wakes (`OS:session/backend_openrc.sh:5`) |
| X6 | `foyer-ctl audio volume/up` | `src/core/app.cpp:513`; `src/screens/quick_panel.cpp:87` | nothing; then X10 | :558-565, +5, capped at 100 | complete | match |
| X7 | `foyer-ctl audio volume/down` | `src/core/app.cpp:514`; `quick_panel.cpp:87` | nothing; then X10 | :566-571 | complete | match |
| X8 | `foyer-ctl audio mute/toggle` | `src/core/app.cpp:515`; `quick_panel.cpp:91`; `src/screens/settings.cpp:165` | nothing; then X10 | :572-574 | complete | match |
| X9 | `foyer-ctl net status` | `src/core/app.cpp:594` (every 5 s); `settings.cpp:459` | lines `iface` + 8 tab fields (name, type, state, ip/cidr, mac, gateway, dns, speed; `-` = none), `eth=…`, `wifi=…` (`src/platform/sysctl.cpp:59-75`) | :853-889, same order (:878) | complete | match |
| X10 | `foyer-ctl audio volume/get` | `src/core/app.cpp:608` (every 5 s); `quick_panel.cpp:167`; `settings.cpp:185` | `volume=N`, `muted=0` or `1`; exit status for "unavailable" | :540-549 | partial | the lines match; the error case does not: with PipeWire down foyer-ctl still prints `volume=0`, `muted=0` and exits 0 (:542 `[ -z "$VOL" ] && VOL=0`), so Foyer shows 0 %, never `"unavailable"` (settings.cpp:186) |
| X11 | `foyer-ctl sys stats` | `quick_panel.cpp:146` (every 2 s while open) | tab records `cpu`, `core`, `mem`, `swap`, `load`, `proc`, `up`, `temp`, `gpu`, `net`, `dio`, `disk`, `top` (`sysctl.cpp:138-188`) | :891-1061, the same thirteen record names | complete | match (T-core:275 holds a sample) |
| X12 | `foyer-ctl audio volume/set N` | `settings.cpp:160` | nothing | :550-557, N 0-100 | complete | match |
| X13 | `foyer-ctl audio outputs` | `settings.cpp:193` | lines of 4 tab fields: card, profile, description, `1`/`0` | :583-614 (:610 `"%s\t%s\t%s\t%d\n"`) | complete | match |
| X14 | `foyer-ctl audio output/set CARD PROFILE` | `settings.cpp:204` | exit status | :615-624 `OK` / `FAIL` + exit 1; also writes `audio.conf` | complete | match |
| X15 | `foyer-ctl display mode/get` | `settings.cpp:297` | line 1 = `native`, `auto` or `WxH@R`; `render=…` | :738-753; also `pending=1` | complete | match; `pending=1` is not read |
| X16 | `foyer-ctl display hdr/get` | `settings.cpp:309` | `mode=auto` / `on` / `off`, `nits=`, `gamut=` | :705-716 | complete | match |
| X17 | `foyer-ctl display modes` | `settings.cpp:317` | `connector` NAME STATE [TYPE]; `mode` WxH RATE [native / preferred]; `key=value` lines (`sysctl.cpp:97-129`) | :657-660 → `display_report` | complete | match; Foyer shows `name`, `make`, `size`, `native`, `preferred`, `hdr`, `hdr_max`, `vrr`, `colorimetry`, `deepcolor`, `audio`, `char_rate`, `scdc`, `tmds` and ignores `model`, `year`, `cb420`, `cb420_depth`, `phys`, `underscan` |
| X18 | `foyer-ctl display mode/set V` | `settings.cpp:385` | exit status; the output is put into the failure toast | :754-785 `auto`, `native`, `WxH@R`; `OK` / `FAIL …` | complete | match |
| X19 | `foyer-ctl display hdr/set NITS [GAMUT]` | `settings.cpp:409` | exit status | :725-737, digits only | complete | match (one job and one rewrite of session.conf per slider step) |
| X20 | `foyer-ctl display hdr/mode auto` / `on` / `off` | `settings.cpp:421` | exit status | :717-724 writes `HDR=auto` / `yes` / `no`, restarts | complete | match |
| X21 | `foyer-ctl display render/set V` | `settings.cpp:434` | exit status | :680-704 `native` or `WxH`, restarts | complete | match |
| X22 | `foyer-ctl wifi scan` | `settings.cpp:489` | lines `SSID` tab `dBm` | :796-806 (wpa_supplicant), :525-529 (NetworkManager, converts % to dBm) | complete | match; no security flag, no mark for the connected network |
| X23 | `foyer-ctl wifi connect SSID PSK` | `settings.cpp:503` | exit status | :807-828, up to 20 s; :530-534 | complete | match; an empty password means an open network on both sides |
| X24 | `foyer-ctl bt power on` / `off` | `settings.cpp:523` | nothing | :849-851 prints `OK` or `FAIL`, always exit 0 | complete | match; a failure cannot be seen |
| X25 | `foyer-ctl bt scan` | `settings.cpp:528` | lines `MAC` tab `name` | :838-841, 10 s | complete | match |
| X26 | `foyer-ctl bt status` | `settings.cpp:540` | first line `powered`, or `unavailable` for "no adapter" | :830-834 prints `powered` or `off`, nothing else | partial | **mismatch**: foyer-ctl never prints `unavailable` (P-B1) |
| X27 | `foyer-ctl bt devices` | `settings.cpp:545` | lines `MAC` tab `name` | :835-837 | complete | match; no paired/connected state on either side |
| X28 | `foyer-ctl bt pair MAC` | `settings.cpp:561` | exit status | :842-848 pair, trust, connect; `FAIL pair` + exit 1 | complete | match; the toast says `"Connected "` although the result of `connect` is not checked (:846-847) |
| X29 | `foyer-ctl sys ntp/sync` | `settings.cpp:587` | exit status | :1113-1115 | complete | match |
| X30 | `foyer-ctl sys info` | `settings.cpp:596` | `hostname=`, `timezone=`, `storage=`, `ram=`, `temp=`, `uptime=` | :1083-1099, all six | complete | match |
| X31 | `foyer-ctl sys stats --top 8` | `settings.cpp:732` (every 2 s on the Stats page) | as X11, with `top` records | :899-901, :949-980 | complete | match |
| X32 | `foyer-ctl sys kill PID` | `settings.cpp:836` | exit status | :1066-1082; refusals exit 2 with a reason on stderr | complete | match; the reason is dropped |
| X33 | `curl -fsS --max-time 12 'https://api.open-meteo.com/v1/forecast?…'` | `src/core/weather.cpp:403` (URL :114-118) | JSON with `current` and `daily` | — | complete | T-weather:116, :166 |
| X34 | `curl -fsS --max-time 12 'https://geocoding-api.open-meteo.com/v1/search?name=…&count=8&format=json'` | `weather.cpp:449` (URL :126-127) | JSON `results[]` with name, admin1, country, country_code, latitude, longitude | — | complete | T-weather:131, :193 |
| X35 | `curl -fsS --max-time 12 -H 'User-Agent: foyer-os (https://github.com/JuggyMcNutty/foyer-os)' 'https://api.weather.gov/alerts/active?point=LAT,LON'` | `weather.cpp:426` (URL :130-134, header :49) | GeoJSON `features[]`; any failure = no alerts | — | complete | T-weather:137, :209 |
| X36 | `FOYER_APP_PID=N FOYER_APP_TITLE='TITLE' 'DIR/foyer' --overlay -c 'CONFIG'` | `src/core/app.cpp:568-572` | a second Foyer that draws the in-app menu | — | partial | breaks for a title that contains `'` (L9) |
| X37 | the tile's command: `foyer-app jellyfin`, `youtube`, `amazon`, `twitch`, `iptv` (Foyer's five tiles), `foyer-app vacuumtube` (package tile) | `src/core/app.cpp:528` | exit status: 0, 143 and 137 are quiet, 127 = "command not found", others an error toast with the last log line | `OS:session/bin/foyer-app:167-296` | complete | all six names are handled (Part 2.3) |

## 1.10 Described in a document, absent from the code

The plan documents in the snapshot (`OS:PLAN.md`, historical; `OS:plans/big-launcher-frontend.md`, the frontend plan) describe these as parts of the launcher or of its backend. No maintained document repeats them, and the code does not have them.

| # | feature | where it is described | reach | needs | test | doc | status | evidence |
|---|---|---|---|---|---|---|---|---|
| N1 | Bluetooth status icon and a notification dot in the top bar | `OS:PLAN.md:154-155` | none | none | none | PLAN "clock, net/audio/BT status icons and a notification dot" | doc-only | the top bar has network, volume and clock (`src/screens/shell.cpp:201-211`); `Status.bt` is never set (S15); the frontend plan marks it "BT/badge deferred" (`OS:plans/big-launcher-frontend.md:112`) |
| N2 | App file key `logo` | `OS:PLAN.md:171-172` | none | none | none | PLAN "Fields: id, title, subtitle, command, env, args, `icon`, `tile` art, `hero` art, `background` color, `logo`" | doc-only | `parse_app` reads no `logo` (`src/core/model.cpp:416-434`); the logo is the `icon` key |
| N3 | Wi-Fi and Bluetooth: forget, disconnect; Bluetooth battery level | `OS:plans/big-launcher-frontend.md:69` | none | none | none | plan "existing `htpc-net` logic plus forget/disconnect/power. BT battery comes from `bluetoothctl info`" | doc-only | foyer-ctl has `wifi status scan connect` and `bt status devices scan pair power` (`OS:session/bin/foyer-ctl:12-13`); no row in Foyer (P-N3, P-B3) |
| N4 | DHCP or static address | `OS:plans/big-launcher-frontend.md:70` | none | none | none | plan "`net`: eth/wifi IP, DHCP or static via `/etc/network/interfaces`" | doc-only | `net` has one subcommand, `status` (`OS:session/bin/foyer-ctl:14`); the Network page is read-only apart from Wi-Fi |
| N5 | Sleep timer | `OS:plans/big-launcher-frontend.md:73` | none | none | none | plan "`power`: `poweroff`, `reboot`, `echo mem > /sys/power/state` …, sleep timer" | doc-only | no timer in `src/core`, `src/screens` or foyer-ctl's power group (`OS:session/bin/foyer-ctl:1155-1167`) |
| N6 | Quick menu rows "audio output" and "Switch to running app" | `OS:plans/big-launcher-frontend.md:85` | none | none | none | plan "Quick-menu contents: Volume ±/mute, audio output, **Close app**, **Switch to running app**, Home, Sleep/Power, Settings" | doc-only | `src/screens/quick_panel.cpp:66-107` has Back to Foyer, Resume, Volume, Settings, Display, Sleep and the power entries; one app at a time (L3) |
| N7 | Find installed programs (`.desktop` scan) in the layout editor | `OS:plans/big-launcher-frontend.md:116` | none | none | none | plan "(`.desktop` scan + colour/icon edit deferred.)" | doc-only | no `.desktop` in `foyer/src`; "Add app" asks for a name only (P-E5). The colour and icon half of that line exists (P-E3, P-E4) |
| N8 | Update the system, set the time zone and the hostname from the System page | `OS:plans/big-launcher-frontend.md:71` | none | half a backend: `sys upgrade`, `sys timezone/cycle` | none | plan "`sys`: hostname, timezone (`setup-timezone`), NTP sync, `apk update/upgrade` (streamed progress)" | doc-only | the System page has Sync clock and Restart launcher (`src/screens/settings.cpp:586-589`); the two backend calls have no caller (2.2); nothing sets a hostname |

# Part 2 — Where the two halves disagree

## 2.1 Each `foyer-ctl` call in Foyer against foyer-ctl

Table 1.9 lists all 32 calls (X1-X32) with the lines on both sides. Every subcommand Foyer calls exists, and the argument count and order fit in all 32. Three verdicts are not a plain match:

- **M1 (X26, `bt status`)**: Foyer tests for the word `unavailable` (`foyer/src/screens/settings.cpp:542` `available_ = r.ok && !s.empty() && s != "unavailable";`). foyer-ctl prints `off` when `bluetoothctl show` gives nothing (`session/bin/foyer-ctl:832` `[ -z "$OUT" ] && { echo "off"; exit 0; }`) and otherwise `powered` or `off`. So "no adapter" and "switched off" look the same, the texts `"No adapter"` and `"No Bluetooth adapter detected"` are unreachable, and on a box without Bluetooth (this one: `profiles/elitedesk-705-g5.sh:14` `BT=no`, while `bluez` is installed as a dependency of foyer-session, `aports/foyer-session/APKBUILD:14`) the page shows a switch that does nothing.
- **M2 (X10, `audio volume/get`, error case)**: Foyer keeps `"unavailable"` for a failed call (`settings.cpp:186`); foyer-ctl turns a failing `wpctl` into `volume=0` with exit 0 (`foyer-ctl:541-548`). A dead audio service reads as "0 %" in the top bar, the quick panel and the Audio page.
- **M3 (X24, X28, X2: results that cannot be seen)**: `bt power` prints `FAIL` and exits 0 (`foyer-ctl:850`), Foyer ignores the result anyway (`settings.cpp:523`); `bt pair` answers `OK` after `connect` whatever `connect` did (`foyer-ctl:845-847`) and Foyer toasts `"Connected "` (`settings.cpp:562`); `mode/revert` can fail with `FAIL nothing to revert` and Foyer passes no callback (`foyer/src/core/app.cpp:440`).

Smaller notes, no mismatch: `display mode/get` prints `pending=1`, unread (the question comes from the `.pending` file itself, `app.cpp:426`). `display modes` prints six keys Foyer does not show. `fill_panel` tests for `hdr == "none"` (`settings.cpp:348`), which foyer-ctl never prints (`foyer-ctl:448` emits `hdr` only when the EDID has it). Foyer's dialog asks for 15 s (`app.cpp:442`), `session.sh` reverts after 25 s (`session/session.sh:31`): the two timers agree in order.

## 2.2 foyer-ctl subcommands that nothing in Foyer calls

| subcommand | lines in `session/bin/foyer-ctl` | other callers | what it means |
|---|---|---|---|
| `audio sinks` | :575-582 | none anywhere | dead backend (the Audio page uses `outputs`) |
| `audio sink/set NAME` | :648-655 | none anywhere | dead backend |
| `audio output/restore` | :625-647 | `session/session.sh:114` | session start only |
| `display native` | :661-664 | `session/session.sh:44`, `session/bin/foyer-app:46` | session side only |
| `wifi status` | :787-795, :519-524 | none anywhere | a feature without UI: the connected SSID is never shown (P-N3) |
| `sys procs [N]` | :1062-1065 | none; Foyer has a parser for it that only a test calls (`foyer/src/platform/sysctl.cpp:190`, T-core:368) | dead on both sides |
| `sys timezone/cycle` | :1100-1112 | none anywhere | a feature without UI: steps through UTC, America/New_York, Europe/London, Europe/Berlin with Alpine's `setup-timezone`; the System page only shows the zone |
| `sys upgrade` | :1116-1120 | none anywhere | a feature without UI: `foyer-update` plus the distro upgrade; no update row in Foyer |
| `sys gpu/clock` | :1121-1153 | `session/session.sh:96`; `power suspend` | session side only |

## 2.3 `foyer-app NAME`: tiles against names

Names `foyer-app` handles (`session/bin/foyer-app:167-296`): `jellyfin`, `youtube` and `red` (one branch), `amazon`, `twitch`, `vacuumtube`, `iptv`; anything else prints the usage line and exits 2 (:293-296).

| tile | from | command | on a stock image |
|---|---|---|---|
| Jellyfin | `foyer/data/apps.d/jellyfin.toml` | `foyer-app jellyfin` | works with the optional package `foyer-jellyfin-desktop`; otherwise chromium on the URL in `/etc/foyer/jellyfin.url`, whose shipped default is one site's host (`session/jellyfin.url`: `https://sexbox.lan/jellyfin`); with neither, exit 127 |
| YouTube | `foyer/data/apps.d/youtube.toml` | `foyer-app youtube` | Red when the optional package `foyer-red` is there (`foyer-app:200-201`), else chromium on youtube.com/tv (`:203-205`), else exit 127 with `command not found: red (and no chromium fallback)` |
| Prime Video, Twitch | `amazon.toml`, `twitch.toml` | `foyer-app amazon`, `foyer-app twitch` | need chromium (`apps-browser`) |
| Live TV | `iptv.toml` | `foyer-app iptv` | needs mpv (`apps-media`) |
| VacuumTube | `aports/foyer-vacuumtube/vacuumtube.toml` | `foyer-app vacuumtube` | **not on a stock image**: `foyer-vacuumtube` is not in `FOYER_PKGS` (`scripts/lib-profile.sh:57`) and needs `electron` from a third-party repository (`foyer-app:216-218`). Where installed, the tile is only in the Apps library: the default layout has no `vacuumtube` tile (`foyer/data/layout.toml:11`) |

- **M4**: the five tiles ship inside the `foyer` package whatever the profile installs. A profile without `apps-browser` / `apps-media` (`profiles/qemu.sh:19` `EXTRA_PKGS=""`) shows five tiles of which none can start; the "App not installed" mark (S5) looks only for the `.toml`. The profile field `APPS` (`"jellyfin youtube amazon twitch iptv"` in four profiles, `profiles/elitedesk-705-g5.sh:23`; `"jellyfin youtube"` in `profiles/qemu.sh:18`) is read by no script.
- **M5**: name handled without a tile: `red` (alias of `youtube`). Tile-making path without a handled name: "Add app" writes `foyer-app <slug>` (P-E5).

## 2.4 Environment variables across the boundary

| variable | set by | read by | verdict |
|---|---|---|---|
| `FOYER_CONF` | `session/session.sh:8` | Foyer `foyer/src/main.cpp:72`; foyer-ctl :30; foyer-app :6 | fits; Foyer also gets `-c` (`session.sh:125`) |
| `FOYER_HDR=1` | `session.sh:62` | Foyer `foyer/src/core/app.cpp:285`; foyer-app :96 | fits |
| `FOYER_INIT` | `session.sh:11` | foyer-ctl :35-36 | not for Foyer |
| `FOYER_RENDER_WIDTH` | `session.sh:80` | foyer-app :45 | not for Foyer |
| `FOYER_RENDER_HEIGHT` | `session.sh:80` | nobody | exported for no reader |
| `FOYER_REFRESH_SWITCH`, `FOYER_GPU_PERF`, `FOYER_SDR_APPS` | `session.sh:85`, `:98`, `:103` | foyer-app, the mpv and gamescope scripts | not for Foyer; they reach the apps because Foyer hands its whole environment to what it starts |
| `XDG_STATE_HOME=/var/lib/foyer/state` | `session.sh:16` | Foyer (log, app logs, weather cache); foyer-app :254 | fits |
| `PATH` | `session.sh:13` | Foyer puts `/usr/local/sbin:/usr/local/bin` in front again (`app.cpp:54-63`); foyer-app does the same (:14) | fits |
| `SDL_VIDEO_DRIVER=kmsdrm` | `session.sh:145` (gamescope failed twice) | Foyer `app.cpp:299-302` | fits |
| `FOYER_LOG_STDERR` | `scripts/make-image.sh:193`, `scripts/make-image-debian.sh:102` (boot test) | Foyer `app.cpp:42` | fits |
| `FOYER_DATA_DIR`, `FOYER_ISOLATED` | nobody in foyer-os | Foyer `foyer/src/core/model.cpp:113-114` | developer and test only |
| `FOYER_APP_PID`, `FOYER_APP_TITLE` | Foyer for its overlay (`app.cpp:569-570`) | Foyer `foyer/src/screens/quick_panel.cpp:46`, `:70` | internal |

Foyer exports nothing to the apps beyond its own environment and the tile's `env` table.

## 2.5 session.conf keys

| key | written through Foyer | read by `session/session.sh` | verdict |
|---|---|---|---|
| `WIDTH`, `HEIGHT`, `RATE` | Display → Resolution → `mode/set` (`foyer-ctl:754-785`) | :41-56 | fits |
| `RENDER_WIDTH`, `RENDER_HEIGHT` | Display → Render resolution → `render/set` (:680-704) | :76-80 | fits |
| `HDR` | Display → HDR → `hdr/mode` (:717-724), values `auto`/`yes`/`no` | :59-60 | fits |
| `HDR_SDR_NITS`, `HDR_SDR_GAMUT` | the two SDR rows → `hdr/set` (:725-737) | :67-68 | fits |
| `HDR_ITM`, `HDR_ITM_TARGET_NITS` | no row | :72-73 | file only (ITM is dead in gamescope, AGENTS) |
| `REFRESH_SWITCH` | no row | :84 | file only |
| `GPU_PERF` | no row | :97; `foyer-ctl:1136` | file only |
| `SDR_APPS` | no row | :102 | file only |

Foyer writes no session.conf key that session.sh does not read. Four behaviours of the session (24p switching, GPU clock, SDR for browser apps, ITM) have no row in Foyer.

## 2.6 Keys read and not shipped, shipped and not read

- settings.toml: read and absent from `foyer/data/settings.toml`: `[input.airmouse] enabled, pointer, match, keys, labels` and `[[hotkeys]]`. Shipped and unread: none. (Table 1.8.)
- theme.toml: read and absent from the three shipped themes: `[wallpaper] image`. Shipped and unread: none.
- apps.d: read and absent from every shipped app file: `id`, `tile`, `hero`, `args`, `env`, `hidden`. Shipped and unread: none.
- layout.toml: every shipped key is read; `[[tab.row.tile]]` tables are read and not shipped (the shipped file uses the `apps = [...]` short form).

## 2.7 Defaults and facts stated in the documents against the code

| statement | code | verdict |
|---|---|---|
| OS-README:64 `ASSET_BUDGET_MB=64     # Foyer's texture cache budget` (profile field) | **M6**: `scripts/make-image.sh:45` hands the value to the image stage and no line uses it; `scripts/provision.sh:136-137` edits `asset_budget_mb` only `if [ -f /etc/foyer/settings.toml ]`, a file Foyer creates on its first start | a flashed image, and a box provisioned before Foyer first ran, use Foyer's 96 (`foyer/src/core/model.hpp:103`), not the profile's value (256 for this box, `profiles/elitedesk-705-g5.sh:20`) |
| AGENTS:192-193 "Units come from `[weather] units` (celsius default …)" | `model.hpp:78` `units = "celsius"` | fits |
| AGENTS:80 "SDR content brightness (nits, gamescope default 203)" | `settings.cpp:313` `n.empty() ? 203 : …` | fits |
| AGENTS:203-206 "data older than 3 h", "every 30 min while no app runs" | `shell.cpp:410`, `app.cpp:958` | fits |
| AGENTS:76-77 "`HDR=auto` in session.conf; `yes`/`no` to override" | `session.sh:59-60`; `lib-profile.sh:44` | fits |
| AGENTS:628-631 air-mouse default map | `foyer/src/input/action.hpp:107-126`; T-core:448 | fits |
| F-README:47-48 CMake option defaults | `foyer/CMakeLists.txt:12-14`, `:27`, `:111` | fits |
| F-README:19-20 "default the session to the panel's native resolution" | `lib-profile.sh:40` `WIDTH=native` | fits |

One more thing that crosses the boundary without being a call: Foyer hard-codes `/etc/foyer` in four user-visible places although the config dir is an option: the image picker's folder (`settings.cpp:911`, `editor.cpp:285` `"/etc/foyer/art"`) and the hints at `shell.cpp:614` and `settings.cpp:878`. With the legacy dir `/etc/htpc` (which session.sh, foyer-ctl and foyer-app still fall back to) these point at the wrong place.

# Part 3 — The documents

Checked: `foyer/README.md` (F-README, 67 lines), `foyer/FORK.md`, and the Foyer-related parts of foyer-os `README.md` (OS-README) and `AGENTS.md`.

## 3.1 Statements the code contradicts or no longer backs

| # | document | sentence | what the code says |
|---|---|---|---|
| D1 | F-README:33 | "Everything is editable from the couch." | Not everything. No row exists for `sound.volume`, `screensaver.dim_percent`, `input.gamepad_mappings`, `input.airmouse.match` and `.labels`, `weather.forecast_days`, `launcher.asset_budget_mb`, `[[hotkeys]]` (table 1.8); for the quick panel's `[[power]]` entries; for inline tiles (`foyer/src/screens/editor.cpp:218` `"This tile is an inline command; edit layout.toml"`); for hiding or deleting an app (`foyer/src/core/model.cpp:455`, file only); for a new library or settings tab; and themes and pictures have to be copied onto the box (`settings.cpp:878` `"Drop your own into /etc/foyer/themes/"`, `keyboard.cpp:221` `"No images found. Copy some into "`) |
| D2 | F-README:16-18 | "settings (appearance, layout, display, audio, network, Bluetooth, launcher, system, stats, power)" | The hub has twelve pages: Air mouse and Weather are missing from the list (`foyer/src/screens/settings.cpp:27`, `:31`). The README names neither the weather widget nor the air mouse at all |
| D3 | F-README:21-22 | "a quick panel drawn over running apps (gamescope external overlay)" | The overlay window is tagged with `STEAM_OVERLAY` and `STEAM_INPUT_FOCUS` (`foyer/src/core/app.cpp:121`); `GAMESCOPE_EXTERNAL_OVERLAY` appears only in FORK.md:44 (history) and, as words, in the `--help` text (`foyer/src/main.cpp:29` `Quick panel for gamescope's external overlay.`). Whether gamescope treats the two alike needs the box |
| D4 | F-README:38-39 | "libevdev is optional (global Home/volume keys)." | libevdev also carries the air-mouse reader and the key proxy: `foyer/src/CMakeLists.txt:32-33` adds `input/evdev_global.cpp input/airmouse.cpp input/uinput_proxy.cpp` together. Without it the box's only input device has no remap, no grab and no OK button. The option's own text is as old (`CMakeLists.txt:13` `"Build with global evdev input (Home/Vol)"`) |
| D5 | AGENTS:632-633 | "While Foyer is in front, the button nodes are EVIOCGRAB'd. They are released while an app runs." | With the uinput proxy open (the normal case) they stay grabbed and the buttons are sent on as keys: `foyer/src/core/app.cpp:702-703` `bool proxied = app && !yield && proxy_ && on;` `bool buttons = on && !yield && (!app \|\| proxied);`, and the comment above (`:684-695`): "Foyer always holds the remote's nodes (EVIOCGRAB) … Without a working proxy, the button nodes are released while an app runs". AGENTS does not mention the proxy at all (I4) |
| D6 | AGENTS:631 | "Power `0x010081` → power menu." | True in the launcher (`app.cpp:801`). While an app runs the button opens the in-app menu (`app.cpp:754` `if (a == Action::Home \|\| a == Action::Menu \|\| a == Action::Power) open_quick_panel();`) |
| D7 | AGENTS:489-491 | "`down` from the third or fourth tile of the first row did not reach the shorter second row: go `left` to the first tile, then count." | Written as a property of the key-injection tool. It is Foyer's focus rule and it also hits the second tile, above a tile of the next row (S11, verified offscreen: `right,down` ends on the first tile) |
| D8 | AGENTS:206-207 | "Config: `[weather]` in settings.toml (enabled, place, latitude, longitude, country, units, forecast_days) + Settings → Weather page." | `forecast_days` has no row, and a value above 3 changes nothing a user can see (`foyer/src/screens/shell.cpp:437` `for (int i = 0; i < 3; ++i)`) |
| D9 | OS-README:64 | "`ASSET_BUDGET_MB=64     # Foyer's texture cache budget`" (profile field) | The field does not reach a flashed image: `scripts/make-image.sh:45` passes it on and nothing uses it; `scripts/provision.sh:136-137` only edits an existing `/etc/foyer/settings.toml` (Part 2, M6) |

Two statements are true for the snapshot and are what the change in progress ends: OS-README:23 "`foyer-vacuumtube` (on trial, not in the default build set)" and AGENTS:370-371 "VacuumTube is on trial next to Red (tile `vacuumtube`, YouTube logo; Red keeps the `youtube` tile, RED logo)"; see Part 5.

`foyer/FORK.md` calls itself history (line 9: "The sections below describe the fork as it was before the rename."). Its content no longer describes the code (`htpc-ctl`, `BL_*` options, `Screen`/`ScreenStack`, `power` (OpenRC), a clock "at the bottom of the sidebar column"); I did not count that as drift.

Statements I checked and found backed: the SDR-on-HDR sliders and the HDR row (AGENTS:79-88), the weather widget's place, sources, cache, stale mark and refresh times (AGENTS:185-206; OS-README:69-76), the exit-status rule "Foyer toasts every status but 0, 143 and 137" (AGENTS:328-329), the log being emptied by every Foyer start (AGENTS:642), the air-mouse default map (AGENTS:628-631), the CMake option defaults (F-README:47-48).

## 3.2 The ten most important things the code does that no document mentions

1. **The remote is passed on to apps as six keys.** While an app runs Foyer keeps the remote grabbed and re-sends the D-pad, OK and Back as arrows, Enter and Esc through two virtual devices; no other button reaches the app (`foyer/src/input/uinput_proxy.hpp:35-40`, `foyer/src/core/app.cpp:750-759`).
2. **Internal `:` commands** (`:quit`, `:restart`, `:shutdown`, `:sleep`, `:home`, `:settings PAGE`, ten page names, `:wifi`, `:bt`, `:volup`, `:voldown`, `:mute`, `:app ID`) work in every command field (`app.cpp:498-518`).
3. **Every save from a settings row rewrites the whole `settings.toml` or `layout.toml`** from memory; comments and unknown keys of a hand-edited file are gone, a `.bak` is kept (`foyer/src/core/model.cpp:286-317`, `:378-413`).
4. **The resolution trial**: after a mode change Foyer asks "Keep this resolution?" for 15 s and `session.sh` reverts by itself after 25 s (`app.cpp:423-444`, `session/session.sh:26-36`). Only `PLAN.md` mentions it. On that start `--open` and the autostart app are skipped (`app.cpp:443`).
5. **`[[power]]` in `layout.toml` defines the quick panel's power rows**, with any command (`model.cpp:368-374`, `foyer/src/screens/quick_panel.cpp:97-107`).
6. **Start an app at boot** (`launcher.autostart`, Settings → Launcher → Start app on boot; `app.cpp:446`).
7. **App files: `hidden`, `args`, `env`, `id`, and the override order** (a file in `/etc/foyer/apps.d` replaces the packaged one of the same id; `hidden = true` removes it; `model.cpp:416-460`).
8. **Foyer polls the system while it is in front**: `foyer-ctl net status` and `audio volume/get` every 5 s (`app.cpp:957`), `sys stats` every 2 s while the quick panel or the Stats page is open; all on one worker, so a slow job (Wi-Fi connect up to 20 s, Bluetooth scan 10 s, suspend until wake-up, curl up to 12 s) holds back everything queued after it, volume keys included (`foyer/src/jobs/job_queue.cpp`).
9. **Hotkeys** (`[[hotkeys]]` in settings.toml, SDL key names, keyboards only; `app.cpp:820-821`) and the screenshot scripting option `--keys`.
10. **The idle dim and the UI sounds**, with their keys (`[screensaver]`, `[sound]`): no maintained document names either; the dim is a dark layer, not a blanked output (`app.cpp:959-970`), and the first key after it is swallowed.

Also unmentioned: the top bar's network and volume items, the "Starting X…" splash, the config-problem toast, `FOYER_LOG_STDERR`, `FOYER_ISOLATED`, the `PATH` fix-up, the gate that makes every mouse depend on Air mouse → Pointer.

# Part 4 — Gaps (judgement)

This part is my judgement, not inventory. It is limited to what the code shows is missing or awkward for the one box: a TV, a family, the air-mouse remote only. Ranked by how much it would matter in daily use. Size: **small** = one function or page, **medium** = a new page or a new backend call, **large** = more.

| rank | gap | what the code shows | size |
|---|---|---|---|
| G1 | **Down on the Home screen often does not go down.** | S11: from any tile but the one nearly centred above a tile of the next row, Down moves one tile to the left. With the default layout that is the second and third tile of "Watch". Every user meets it on every visit to Home | small (the rule in `focus.cpp:84-88`, or measure the tile without its 6 dp lift) |
| G2 | **Volume keys give no feedback while an app runs.** | L10: the keys change the volume through foyer-ctl, but Foyer does not paint while an app is in front (`app.cpp:965`) and the in-app menu is not shown for them. On a TV nobody sees what level was set, or that mute is on | medium (a brief overlay window, as the in-app menu already is) |
| G3 | **The clock shows UTC and nothing in the UI can change the time zone.** | The box has no zone (AGENTS:528-529), and no profile field or build script sets one (no match for `timezone` in `scripts/`, `profiles/`, `aports/`). The System page shows the zone read-only (P-Y2); foyer-ctl has only `sys timezone/cycle` over four zones (`session/bin/foyer-ctl:1100-1112`), with no caller (2.2). Once a zone west of UTC is set, the weather strip names the wrong weekdays (WX2) | medium (a zone list in foyer-ctl and a row), plus small (the weekday function) |
| G4 | **An app that does not end cannot be left with the remote.** | L4, L9: the only exit Foyer offers is in-app menu → "Back to Foyer" = one SIGTERM; no SIGKILL after a wait, no "closing…" state, no message. While the app is alive the launcher answers only Home, Menu, Power and the volume keys (`app.cpp:754-755`, `:788-791`), so the Stats page's "End process" is out of reach too. If the menu's process cannot start (a title with an apostrophe, X36) there is no exit at all | small (kill after a timeout; quote the title) |
| G5 | **The remote's Backspace throws away what was typed.** | K3: on the on-screen keyboard that button closes the sheet instead of deleting a character. A long Wi-Fi password or a place name is lost by the key whose label says the opposite | small (`on_airmouse`: send `"\b"` to the text layer first, as `app.cpp:839` does for keyboards) |
| G6 | **Errors are on screen for five seconds or only in the log.** | S16, L5: an app's exit reason is one toast of 5 s; an unknown `:command`, a failed weather fetch, a refused "End process" (the reason), a failed `bt power` are log-only or dropped (`app.cpp:517`, `weather.cpp:413`, `settings.cpp:838`, `:523`). The log is emptied by each Foyer start, the in-app menu included (`app.cpp:39`). Nothing in the UI shows past messages or an app's log | medium (a "recent messages" page; keep the log across starts) |
| G7 | **Two rows on the Air mouse page can lock the user out.** | P-M2: "Enable: Off" leaves no OK button (by reading). P-M4: the remap lets Accept or the directions be taken off every button, at once and without a question. The resolution change has a timed "keep or revert"; these have nothing | small (a timed confirm, or refuse to remove the last Accept/direction) |
| G8 | **Typing can only be corrected from the end.** | K1: the caret is fixed at the end (`keyboard.cpp:36`); a wrong character in the middle of a command or password means deleting back to it. Shift is one-shot, no caps lock | medium |
| G9 | **One slow job blocks the others, and nothing can be cancelled.** | 3.2 item 8: one worker, no time limit, no cancel. During a Wi-Fi join, a Bluetooth scan or pairing the volume keys and the status items wait; the only sign is a toast that left after 5 s | medium (time limits per job, or a second worker for volume) |
| G10 | **Idle only dims.** | S18: a dark layer over a still picture, no blanking, no sleep after a time (the Power page has Sleep, nothing automatic), and CEC is dead (I7), so the TV is never told to stand by. In the in-app menu's process the same dim can cover a playing video | medium (blank or suspend after a second, longer time) |
| G11 | **An added app cannot be removed, and starts broken.** | P-E5, P-E9: "Add app" writes a `foyer-app` name the wrapper refuses; no row deletes or hides an app (`hidden` is file-only) | small |
| G12 | **Bluetooth and Wi-Fi pages do not show state.** | P-B1, P-B3, P-N3: no "no adapter" (M1), every device says "Pair", no disconnect or forget, the joined Wi-Fi network is not marked, open networks ask for a password. This box has neither radio, so it ranks low here | medium (state in foyer-ctl's lists, a few rows) |
| G13 | **No update row.** | 2.2: `foyer-ctl sys upgrade` and `foyer-update` exist; the System page offers "Sync clock" and "Restart launcher" only and shows Foyer's version, not the image's | medium (a long job with progress; the job queue can stream lines, `job_queue.hpp:32-34`, though no caller uses that yet) |
| G14 | **Small visible defects in settings.** | P-L1 (clock stays after "off"), P-W4 (unit labels show two broken glyphs), P-L6 (a switch that depends on another without saying so), P-D2 (render sizes that do not fit the output, restart without a trial), P-A3 ("Solid colour" with no colour) | small each |
| G15 | **Session behaviour without a row.** | 2.5: 24p refresh switching, SDR output for browser apps and Live TV, the GPU clock mode are `session.conf` keys with no row; changing one needs ssh | medium (three rows and three foyer-ctl setters) |

Not ranked because it is the change in progress: after Red goes, the default YouTube tile still says "via Red" and shows the RED logo, and VacuumTube is neither in the default layout nor in a stock image (Part 5).

# Part 5 — Every place that names Red or assumes it

## 5.1 In Foyer (`foyer/`): code, data, tests

| # | place | text | kind |
|---|---|---|---|
| R1 | `foyer/data/apps.d/youtube.toml:2` | `subtitle = "TV mode, via Red"` | names Red; shown in the hero area (seen offscreen) |
| R2 | `foyer/data/apps.d/youtube.toml:4` | `icon = "icons/red.svg"` | the YouTube tile carries the RED logo |
| R3 | `foyer/data/icons/red.svg` | (file) | used only by R2 and the fixture R6 |
| R4 | `foyer/src/core/model.cpp:598` | `return b == "red" ? "youtube" : b;` | legacy import: `foyer-app red` / `htpc-app red` → app id `youtube` |
| R5 | `foyer/src/core/model.cpp:599` | `return id == "red" ? "youtube" : id;` | legacy import: `htpc-red` → `youtube` |
| R6 | `foyer/tests/test_model.cpp:156` | `<icon>assets/icons/red.svg</icon>` | legacy-import fixture |
| R7 | `foyer/tests/test_model.cpp:157` | `<entry title=\"Old Red\"><command>htpc-red</command>` | legacy-import fixture |
| R8 | `foyer/tests/test_model.cpp:177` | `CHECK(tiles[2].app == "youtube");              // htpc-red -> youtube` | asserts R5 |
| R9 | `foyer/data/apps.d/youtube.toml:3` | `command = "foyer-app youtube"` | assumes Red without naming it: that name starts `red --tv` first (`session/bin/foyer-app:198-201`) |
| R10 | `foyer/data/layout.toml:11` | `apps = ["jellyfin", "youtube", "amazon"]` | the default Home row holds the `youtube` tile and no `vacuumtube` tile |
| R11 | `foyer/data/apps.d/` | (no `vacuumtube.toml`) | the VacuumTube tile is not Foyer's: it comes from `aports/foyer-vacuumtube/vacuumtube.toml`, with `icon = "icons/youtube.svg"` |
| R12 | `foyer/data/icons/youtube.svg` | (file) | no Foyer tile uses it today; the package tile (R11) and `foyer/config/layout.xml.in:33` name it |
| R13 | `foyer/data/apps.d/youtube.toml:5` | `background = "#211F23"` | tile colour behind the RED logo (cosmetic) |
| R14 | `foyer/tests/test_model.cpp:202` | `CHECK(apps.size() == 5);` | assumes today's five app files: a `vacuumtube.toml` added to Foyer's data, or `youtube.toml` removed, fails it; `:205` `for (auto &t : row.tiles) CHECK(apps.count(t.app));` ties the ids in the default layout (R10) to the app files |

Not the client, listed so nobody greps them twice: `foyer/src/screens/settings.cpp:882` `{"Red", "#E5484D"}` (accent colour), `foyer/src/screens/editor.cpp:295` `{"Red", "#C4161C"}` (tile colour), `foyer/tests/test_engine.cpp:393`, `:474` (pixel-colour comments), `foyer/tests/doctest.h` (the test framework's `Color::Red`). `foyer/README.md`, `foyer/FORK.md` and `foyer/data/icons/README.md` do not mention Red.

## 5.2 In foyer-os (outside `foyer/`)

- `session/bin/foyer-app`: `:15` (comment "QtWebEngine apps (Red, jellyfin-desktop)") and `:21-22` (comment "Chromium and QtWebEngine (Red, jellyfin-desktop) refuse to start as root"), `:198` `youtube|red)`, `:199` `# Red is our YouTube client (TV mode); fall back to youtube.com/tv in chromium.`, `:200-201` `if have red; then` / `run_sdr "" red --tv "$@"`, `:203` `die "command not found: red (and no chromium fallback)"`, `:214` `# VacuumTube (on trial next to Red)`.
- `session/layout.xml:16` `<icon>assets/icons/red.svg</icon>` (legacy layout); `session/icons/red.svg` (file).
- `aports/foyer-red/` (`APKBUILD` and `musl-execinfo.patch`); `aports/foyer-vacuumtube/APKBUILD:3` "On trial as an alternative to Red (foyer-red)."
- `scripts/build-apks.sh:13` (`ORDER` holds `foyer-red`); `scripts/build-debs.sh:5`, `:7-9` (`FOYER_DEB_RED`); `scripts/lib-profile.sh:57` `FOYER_PKGS="… --optional foyer-jellyfin-desktop foyer-red"` (and no `foyer-vacuumtube`); `scripts/provision.sh:131` `[ -x /usr/bin/red ] && rm -f /usr/local/bin/red`.
- `tests/app-close.sh:24-25`, `:31`, `:38`, `:48`, `:63` (a stub `red` stands for "what `foyer-app youtube` starts"); `tests/newest-apks.sh:79`, `:85`, `:87`, `:108`, `:113` (`foyer-red` as the optional package).
- `README.md:23`; `AGENTS.md:283-305`, `:313`, `:336`, `:342-371`, `:404`, `:497`, `:502-505`; `hardwarefacts-ideapad-120s.md:141`, `:158`; `.gitignore:6` `/red/`.
- `plans/youtube-clients.md` (16 lines with the word) and `PLAN.md` (13 lines): plan and history.

## 5.3 What stays on a box after the files change (from the code; not checked on the box)

- The Home layout on a box is a copy: Foyer copies the shipped `layout.toml` into the config dir on its first start and never again (`foyer/src/core/app.cpp:365-373`). A changed default layout reaches an existing box only through Settings → Layout → Restore default layout (P-E6). So the id `youtube` of R10 is also in every existing `/etc/foyer/layout.toml`; the tile keeps working as long as an app file with that id exists, whatever client it starts.
- A YouTube tile that was edited once in the app editor is a full copy in `/etc/foyer/apps.d/youtube.toml` (`foyer/src/core/model.cpp:462-474` writes title, command, subtitle, icon and colour) and wins over the packaged file (`model.cpp:438` `// Later dirs are lower priority: iterate in reverse so earlier dirs override.`). Such a box keeps "TV mode, via Red" and `icons/red.svg` after an update, and the icon path no longer resolves once R3 is gone.
- `launcher.autostart` may hold `:app youtube` (P-L8), and the legacy import still produces the id `youtube` (R4, R5): both depend on that id, not on Red.

# What could not be determined without the TV or the box

- Anything gamescope does: whether the in-app menu is composited over the app and gets the keys (L9), the live effect of the SDR sliders (P-D4, P-D5), the resolution trial as seen on screen (P-D1).
- What the air mouse really sends and what gamescope forwards when Foyer does not grab it (P-M2), hover with no cursor drawn (P-M3), unplug and replug (I3).
- Sleep and wake-up (W2), the audio output list (P-U3), NTP sync (P-Y3).
- Wi-Fi and Bluetooth flows: this box's profile has neither radio.
- Whether the box's own `/etc/foyer/layout.toml` and theme differ from the shipped defaults, which decides where exactly S11 shows; AGENTS:489-491 suggests it shows there.
- Gamepad behaviour (I2): no gamepad was used; by reading only.
- The remote's Backspace on the on-screen keyboard (K3), an app title with an apostrophe (L9) and the idle dim inside the in-app menu (S18): read from the code, not run; each needs the remote, a running app or gamescope.
- What the box has installed and set today (which YouTube packages, its `settings.toml`, its time zone): the snapshot holds the sources, not the box.

# How this was made, and one thing that went outside the scratch directory

- Read: the sources under `foyer/src` that carry features (main, core, platform, input, jobs, screens, and the engine's `engine`, `focus`, `widgets`, `assets`, `scroller`, `text`, `units` files); not the vendored `src/external`; the drawing files (`canvas.cpp`, `node.cpp`) and the legacy readers (`config.cpp`, `layout_model.cpp`) only where a finding led there. Also the shipped data files, the four test files' case lists, `session/bin/foyer-ctl`, `session/bin/foyer-app`, `session/session.sh`, the two backends, the packages' build files, the profiles, both READMEs and AGENTS.md. `plans/` and `PLAN.md` only by search.
- Built Foyer (Release) in the scratch directory: four compiler warnings, all `hex escape sequence out of range` in `settings.cpp` (P-W4). Ran the unit tests once: `[doctest] test cases:  65 |  65 passed | 0 failed | 0 skipped`, 551 assertions.
- Took 34 offscreen screenshots (`--screenshot`, 1920x1080, `-c` under the scratch directory, `PATH=/usr/bin:/bin`, so no foyer-ctl and no foyer-app; no network: Foyer skips the weather fetch in screenshot mode, `app.cpp:622`). Pages fed by foyer-ctl were empty, as expected.
- **The unit tests write to fixed paths in `/tmp`** (`foyer/tests/test_core.cpp:21` `"/tmp/bl_test_"`, `test_engine.cpp:383`, `test_weather.cpp:285`), outside my scratch directory, whatever `TMPDIR` says, and leave two files behind (`/tmp/bl_test_config.ini.bak`, `/tmp/bl_test_layout.xml.bak`: the tests delete the files they wrote, not the `.bak` copies made by the writers under test). My one run created those two files (time stamp = the run); I deleted them afterwards. Nothing else was written outside the scratch directory and this report. If the same tests had been run on this machine before by someone else, earlier copies of the two files would have been overwritten by my run and removed with it. About half an hour after my run (seen at 16:40) the two files were there again, with the time stamp 16:28:39, and at the end of my work once more, with 16:54:26. I did not run the tests a second time: my run's log and its temp directory in the scratch directory both carry 16:09:32, and nothing in the scratch directory changed between 16:27 and 16:30. So other runs of the same tests on this machine wrote them (presumably the reviews running in parallel); I left those alone. It shows the cost of the fixed paths: two runs at the same time share and overwrite each other's files.
- No foyer-os script was executed, no other machine was contacted, and no session history or other agent's file was read. One `git status`, run from the snapshot directory at the end, answered for the enclosing project repository (the snapshot has no `.git` of its own) and wrote nothing: that `.git` directory still carries its time stamp of 23 December.

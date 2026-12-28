# Foyer: code review and feature audit, 2026-12-27

What was reviewed: `foyer` at 31fcdd5 (v3.0.0-14), with foyer-os 3b00291 as context, from a
write-protected export of both. Four independent reviewers, one per area, each with its own
brief and no view of the others: **core** (`src/main.cpp`, `src/core`, `src/platform`,
`src/jobs`), **engine, build, tests** (`src/ui/engine`, CMake, CI, `tests/`), **input,
screens, render** (`src/input`, `src/screens`, `src/render`) and a **feature audit** (every
feature the code has, against the documents and against `foyer-ctl`/`foyer-app`). None of
them touched the box or the TV: findings were reproduced with probes, sanitizer builds and
scripted keys on an offscreen build, or rest on reading, and each report says which.

Full reports, in `foyer-review-2026-12-27/` beside this file (each lists what it read, what
it ran and what it could not check):

| Report | Findings |
|---|---|
| `review-core.md` | 17: 1 critical, 4 high, 5 medium, 7 low |
| `review-engine.md` | 25: 2 critical, 6 high, 6 medium, 11 low |
| `review-ui.md` | 35: 3 critical, 8 high, 14 medium, 10 low |
| `feature-audit.md` | 242 inventory rows: 177 complete, 20 partial, 5 dead, 3 broken, 29 undocumented, 8 only in a document |

"Confirmed" below means: I read the quoted lines in the tree and they do what the finding
says. The reproductions are the reviewers'; I did not run the launcher. Everything else is
listed as reported. Nothing was fixed: this is a review.

## 1. The pattern behind most of the serious findings

Nodes and layers are destroyed while something still points at them. `Engine::pop()`
destroys a layer at once when the pop is not animated, a screen rebuild replaces the node
tree, and raw pointers, `this` captures and running callbacks outlive both. The code already
has the cure (`alive_`, a `weak_ptr` check) at two callbacks, `src/screens/settings.cpp:731`
and `:1234`; the reviewers count 22 job callbacks of that file without it. The unit tests
pass under ASan, UBSan and TSan because no test drives a screen.

## 2. Confirmed by reading

| ID | Severity | Where | What goes wrong |
|---|---|---|---|
| ENG-1 | critical | `src/screens/shell.cpp:701` | `weather_card_` is a raw pointer that only `build_home` resets (`:482`). A switch to the Apps or Settings tab destroys the card (`:236-238`) and leaves the pointer; the next weather update (start, every 30 min, "Refresh now") writes into freed memory. |
| ENG-2 = CORE-1 | critical | `src/screens/settings.cpp:459` and the other `jobs().run` callbacks | The callbacks capture `this` and run when the `foyer-ctl` job ends (`src/jobs/job_queue.cpp:167-177`), also after Back destroyed the page. Read here: the Network page, where leaving while `foyer-ctl net status` still runs is enough; the reports list the other pages (22 callbacks in all). |
| ENG-5 | high | `src/ui/engine/engine.cpp:277-281`, `src/screens/kit.cpp:229-236`, `:275-284` | `Engine::update()` walks `layers_` in a range-for while a layer's `tick()` may pop it. The confirm dialog with a countdown pops itself from `tick()` when the time runs out: the loop then uses the removed slot. The one dialog with a countdown is "Keep this resolution?" (`src/core/app.cpp:437-442`, 15 s): the crash comes when a display-mode trial expires unanswered, which is the case the trial exists for. Under the sanitizers: null access and SEGV. On the Release build three runs survived it; with Reduce motion on, three of three crashed. |
| ENG-4 | high | `src/ui/engine/engine.cpp:106-123` | A pop that is not animated (reduce-motion, or `pop(false)`) destroys the layer before `pop()` returns, while the callback that called it is still running inside that layer. `src/screens/quick_panel.cpp:93-94` then uses `app_` of the destroyed panel (Settings and Display in the launcher's own quick panel, every time); `src/screens/kit.cpp:209-213` reads its capture `i`. |
| ENG-3 | high | `src/screens/editor.cpp:55-61`, `:203-210` | Moving a tab or a tile in the layout editor calls `rebuild_page` (`:10-22`), which replaces the page's whole node tree, from inside the row's own `on_adjust`; the callback then reads its captures. |
| ENG-6 | high | `src/ui/engine/text.cpp:16-20`, `:32-37` | A font that cannot be opened is stored as an alias of the Inter entry ("closed via the Inter entry"), but `clear()` closes every entry: the same font is closed twice. Needs a theme that names a missing font file. |
| ENG-7 | high | `src/ui/engine/engine.cpp:81-82`, `:91` | `Layer::saved_focus` is a raw node pointer; `activate_layer` passes it to `Node::contains`, which walks its parents (`src/ui/engine/node.cpp:118-123`). When the shell rebuilt its content under an open page (`src/screens/shell.cpp:692-698`), the node is gone. |
| ENG-8 | high | `src/ui/engine/engine.cpp:118-121`, `src/screens/shell.cpp:628-635` | After Back, `pop()` first restores the focus and then calls `Shell::on_enter`, which rebuilds the tab and destroys the focused node: no focus on the Apps and Settings tabs, the first tile on Home (the reviewer's run). |
| CORE-2 | high | `src/jobs/job_queue.cpp:95-108`, `src/core/config.cpp:145` | `line.back()` on an empty string when a line of a command's or a server's reply starts with a NUL byte; `v.front()` for a `Hotkey` key with an empty value in a legacy config. Undefined behaviour in general; in the package it is an abort: the r18 binary has libstdc++'s assertions compiled in (its strings hold `!this->empty()`). Reachable from the body of the three curl fetches (reviewer). |
| CORE-3 | high | `src/core/weather.cpp:204-210` | `dc->at(i)->as_int()`: `at()` returns null past the end (`src/external/json.hpp:52-55`), so a forecast whose daily arrays differ in length crashes the launcher. Input from the network. |
| CORE-4 | high | `src/core/app.cpp:568-572` | The in-app menu's command line puts the app title between single quotes without escaping. A title with `'` (a tile added in the editor, an apps.d file) breaks the menu, and the rest of the title is run by the shell, as root. Local input only. |
| CORE-5 | high | `src/core/model.cpp:82-101` | `write_file_atomic` checks the stream before it is flushed and closed. On a full disk the temp file is empty, the check passes, the good file goes to `.bak` and the empty one takes its place; a second save loses the `.bak` too. Returns true. |
| ENG-10 | medium | `src/screens/settings.cpp:1172-1173`, `:1289` | `"\xC2\xB0C"`: `C` and `F` are hex digits, so the escape swallows the letter. Settings → Weather → Units shows two broken glyphs instead of °C / °F. My own package build logged the four warnings. |
| S11 (audit) | broken | `src/screens/shell.cpp:87`, `src/ui/engine/focus.cpp:85` | Down on Home moves sideways from every tile but a row's first: the focused tile is lifted 6 dp, so its neighbours' centres lie below its own and pass the "is below" test with no distance to cover. This is the navigation trap AGENTS.md describes for the key-injection tool; it is a bug, not a property of short rows. |
| K3 (audit) | broken | `src/input/action.hpp:117` | The remote's Backspace maps to Back with the comment "also erases in text fields"; `src/screens/keyboard.cpp` has no handling for it, so it closes the on-screen keyboard and the text is lost. Not tried with the remote. |

### CI (checked on GitHub, not by a reviewer)

Foyer's own CI is red: the last six runs on `main` failed (2026-11-30 to 2026-12-06, the
pinned 31fcdd5 included), 11 of the 17 runs on record. In the newest and the oldest of the
six, job `alpine-musl` (`-DFOYER_WERROR=ON`) stops at the build step:
`src/input/airmouse.cpp:153:23` and `:167:23`, `overflow in conversion from 'long unsigned
int' to 'int'` (the `ioctl` request numbers, which musl takes as `int`). The hex escapes of
ENG-10 are four more errors behind it (reviewer's run, GCC 16.2.1). So that job's test step
did not run in those runs; `debian-glibc` passed. foyer-os's own CI is green on what is
pushed (358f27e, 2026-12-18): its packages are built without `-Werror`.

## 3. Reported, not re-read by me

Core, medium: CORE-6 JobQueue containers under two mutexes or none; CORE-7 one worker, no
time limit, `stop()` runs the whole queue (power-off and volume wait behind a slow command);
CORE-8 a theme inheritance cycle recurses without end, and the theme is saved before it is
applied; CORE-9 a successful forecast wipes the stored alerts; CORE-10 `slug()` ids are not
unique ("Add app" replaces an existing app file). Low: CORE-11 to CORE-17 (weather refresh
dropped or postponed, `hidden = true` alone ignored, zombies after `Process::release()`, a
hotkey with an unknown key name fires on every unmapped key, `idle_seconds = 0`, gamepads
never closed, no size limit on a network reply).

Engine, medium: ENG-9 single-line texts ellipsized although they fit (the clock reads
"17:…" at some sizes); ENG-11 scaled raster images lose brightness where translucent;
ENG-12 an image that failed once is not tried again until restart; ENG-13 no size limit in
decode; ENG-14 the bundled-SDL build downloads four archives without a hash. Low: ENG-15 to
ENG-25 (`-DFOYER_EVDEV=OFF` does not build, the Home rows jump instead of gliding, two
unsynchronised accesses from the decode workers, an unchecked `strftime`, tests that pass
only in file order, the .deb and portable builds cannot fail on a failing test, and others).

## 3a. The screens' side (`review-ui.md`): the same family, run on the Release build

The third reviewer reached the defects of section 2 from the screens and ran each trigger
on the unmodified `-O2` build, three runs each (five for the font):

| Trigger | Same as | Release build |
|---|---|---|
| leaving the Audio, Display or System page while its `foyer-ctl` job still waits | UI-1 = ENG-2 = CORE-1 | crash, 3 of 3 |
| leaving the Network or Bluetooth page, a Wi-Fi scan in flight | UI-1 | no crash seen; use-after-free under ASan |
| a weather refresh arriving while the Apps tab is shown | UI-2 = ENG-1 | crash, 3 of 3 |
| moving a tab or a tile in the layout editor | UI-3 = ENG-3 | crash, 3 of 3 |
| Reduce motion on: picking a theme, the file picker | UI-4 = ENG-4 | crash, 3 of 3 |
| quick panel → Settings | UI-4 | no crash seen; use-after-free under ASan |
| the "Keep this resolution?" countdown running out | UI-5 = ENG-5 | no crash in 3 runs; with Reduce motion on, 3 of 3 |
| a theme that names a font file that does not exist | UI-11 = ENG-6 | crash, 5 of 5 |
| Air mouse page after a rebuild: a button press, Reset | UI-13 | crash, 3 of 3 |

Other overlaps: UI-7 = CORE-4, UI-8 = ENG-8, UI-9 = CORE-10, UI-12 = ENG-7, UI-16 = CORE-7,
UI-18 = K3, UI-24 = CORE-5, UI-25 = ENG-9, UI-30 = ENG-22.

New in this report, confirmed by my reading:

| ID | Severity | Where | What goes wrong |
|---|---|---|---|
| UI-6 | high | `src/screens/settings.cpp:503`, `src/jobs/job_queue.cpp:131-135` | The Wi-Fi passphrase is an argument of the `foyer-ctl wifi connect` command line (visible in the process list, and passed on to `nmcli` or `wpa_cli` the same way: `session/bin/foyer-ctl:532`, `:814`), and when the connection fails the job queue writes the whole command line into `foyer.log`. This box has no Wi-Fi radio; the other profiles do. |
| UI-10 | high | `src/screens/shell.cpp:291-303` | The forecast's weekday is computed from UTC midnight of the date (`timegm`) and read back in local time: west of UTC every day is named one weekday early. Not visible on the box today only because it has no time zone; it starts the day one is set (audit finding 3). |
| UI-23 | medium | `session/bin/foyer-ctl:622`, `:635-637` | The chosen audio card and profile are written unquoted into `audio.conf`, and that file is later sourced as shell code, as root. The names come from PipeWire's card list, so it takes an odd card name to matter; quoting or a parser would close it. |

Reported, not re-read by me. Medium: UI-13 row pointers kept across a page rebuild (Air
mouse page, "Start app on boot" sheet); UI-14 an air-mouse button whose release is lost
repeats for ever; UI-15 the Power node is not grabbed while the remote is handed to the
in-app menu and back; UI-17 rows rebuilt under the focus; UI-19 "Add tab" makes duplicate
tab ids; UI-20 Back on a confirm dialog reports no decision; UI-21 with Pointer and "Mouse
click selects" both on, one OK press activates twice; UI-22 Wi-Fi names and passphrases are
mangled between the Network page and the Wi-Fi back end. Low: UI-26 to UI-35 (every press
of Sleep queues another suspend, reordering rows undoes itself on the second press, the
Bluetooth page without an adapter, the on-screen keyboard with long text, `[sound] volume =
0` plays at full level, and others).

## 3b. On the box today (read-only, 2026-12-28 01:22 UTC)

The weather widget is on and Reduce motion is off, so of the triggers above the box can
meet the weather refresh on the Apps or Settings tab, the settings pages left early, the
layout editor and the quick panel; not the Reduce-motion ones. The box has no time zone
(UI-10 sleeps). init's log, which names every end of the session, has one between
2026-12-18 03:20 and 2026-12-27 16:42 UTC (2026-12-18 03:19:53, cause not looked up): in
nine days of use the launcher was not seen to die. The kernel's own crash lines do not
reach `/var/log/messages` (no klogd runs), so that log cannot show a segfault either way.

## 4. Feature audit: the ten findings its author ranks first

1. Down on Home steps sideways (S11; confirmed above).
2. Red was built into Foyer's default YouTube tile and VacuumTube was not Foyer's. **Settled
   by the change of 2026-12-27** (tile, icon, `foyer-app youtube`); the audit's Part 5 lists
   every place, and the legacy alias `red` → `youtube` in `src/core/model.cpp` stays on
   purpose.
3. No time zone: the clock shows UTC, no build script sets one, the System page shows the
   zone read-only, and `foyer-ctl`'s only setter has no caller. With a zone west of UTC the
   weather strip names the wrong weekdays (WX2).
4. Closing an app is one SIGTERM with no follow-up; while an app runs the launcher reacts to
   Home, Menu, Power and volume only; volume keys change the level with nothing on screen.
5. The remote's Backspace on the on-screen keyboard (K3; confirmed above).
6. Bluetooth page against `foyer-ctl`: Foyer waits for `unavailable`, `foyer-ctl` prints
   only `powered` or `off`; every device says "Pair", nothing unpairs. (This box has no
   radio.)
7. Settings rows that do not do what they show: Clock off leaves a frozen clock; the Units
   labels (ENG-10); "Mouse click selects" works only with Pointer on; Render resolution
   restarts without a trial; "Add app" writes a command `foyer-app` refuses.
8. Two rows can lock a remote-only box out: Air mouse → Enable off, and a remap that leaves
   no OK or no direction assigned, without a question.
9. Dead and half-built parts: HDMI-CEC (off in every package, a stub when on),
   `Foyer::power`, `Status.bt`, `clock_24h`, the "feels like" value; six `foyer-ctl`
   subcommands that nothing calls.
10. Documents: `foyer/README.md` says everything is editable from the couch (eight keys, the
    power entries, inline tiles and hiding an app are file-only); AGENTS.md says the
    remote's nodes are released while an app runs, the code keeps them and sends six keys
    through a uinput proxy no document mentions; `ASSET_BUDGET_MB` does not reach a flashed
    image.

The inventory itself (Part 1 of the report: shell, launching, every settings row, weather,
keyboard, input, power, every config key, every external command) is the reference for
"does Foyer have X, and where".

## 5. Not checked by anyone

Anything gamescope does (the in-app menu over an app, the SDR sliders live, the resolution
trial on screen), the air mouse itself, sleep and wake, the audio output list, Wi-Fi and
Bluetooth flows (no radio in this box), a gamepad. The reviewers' crashes were produced on a
local build with scripted keys, not on the box. Their builds are glibc and the box's is
musl, whose allocator treats freed memory differently: a use-after-free that stayed silent
there (the quick panel, the Network page) may crash on the box, and the other way round.
Also open, from the reviewers' lists: no code handles a lost GPU context
(`SDL_EVENT_RENDER_DEVICE_RESET`), and `foyer-ctl`'s Bluetooth calls run `bluetoothctl`
without a time limit, which could block the one job worker for good.

Whether a reviewer touched the box cannot be proven from its log (every login comes from
this machine, and my own sessions cover the same hours); the briefs forbade it and the
transcripts show no ssh call and no mention of the address.

The reviewers' probe programs, scripts and logs are not in the repository. A copy without
the builds (6 MB) is in `.cache/foyer-review/probes/` on the development machine; the paths
in the reports that point into a scratch directory are theirs and may be gone.

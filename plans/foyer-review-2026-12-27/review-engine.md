# Foyer review — area "UI engine, build, tests"

Reviewer: independent, working alone. Date of the runs: 2026-12-27. Snapshot: `foyer` at git 31fcdd5
(= v3.0.0-14, as stated in the brief; the snapshot carries no `.git`, so the commit could not be re-checked).
All paths are relative to `foyer/` unless they start with `../` (foyer-os context).
Everything I built or ran lives under
`S=~/.hermes/cache/scratch/foyer-review-engine` (`$S/logs`, `$S/runs`, `$S/probes`).

## 0. Result in one paragraph

25 findings: **2 critical, 6 high, 6 medium, 11 low**. The engine's own data structures are mostly sound
(layout math, focus search, text cache, LRU accounting, shape caches held up under probes and sanitizers). The
serious defects are all one family: **nodes and layers are destroyed while something still points at them** —
a raw pointer kept by a screen (`weather_card_`), a job callback that captured `this`, a callback that is still
running inside the node it just destroyed (`pop()` under reduce-motion, `rebuild_page()` in the layout editor),
a range-for over `layers_` while a layer pops itself, `Layer::saved_focus`. Six of them were reproduced as
crashes or heap corruption in the **real Release binary** with scripted keys, not only under ASan. The unit
tests pass under ASan, UBSan and TSan because none of these paths has a test. The Alpine CI job
(`-DFOYER_WERROR=ON`) cannot compile this tree (ENG-10).

## 1. What I read

Read completely, every line (line counts from `wc -l`):

| File | Lines | | File | Lines |
|---|---|---|---|---|
| src/ui/engine/engine.cpp / .hpp | 378 / 122 | | src/ui/engine/assets.cpp / .hpp | 275 / 84 |
| src/ui/engine/node.cpp / .hpp | 351 / 163 | | src/ui/engine/canvas.cpp / .hpp | 258 / 70 |
| src/ui/engine/text.cpp / .hpp | 219 / 77 | | src/ui/engine/widgets.cpp / .hpp | 183 / 114 |
| src/ui/engine/focus.cpp / .hpp | 130 / 37 | | src/ui/engine/scroller.cpp / .hpp | 71 / 32 |
| src/ui/engine/units.cpp / .hpp | 52 / 52 | | src/ui/engine/tokens.hpp | 57 |
| tests/test_engine.cpp | 481 | | tests/test_core.cpp | 513 |
| tests/test_model.cpp | 254 | | tests/test_weather.cpp | 323 |
| tests/CMakeLists.txt | 42 | | CMakeLists.txt | 115 |
| src/CMakeLists.txt | 64 | | .github/workflows/ci.yml (only file in .github) | 40 |
| vcpkg.json | 14 | | config/config.h.in, vcpkg.cmake | 18, 17 |
| config/config.ini.in, layout.xml.in, big-launcher.manifest.in | 61, 86, 10 | | data/settings.toml, layout.toml | 40, 41 |
| data/apps.d/*.toml (5 files) | 5 each | | data/themes/{default,light,oled}/theme.toml | 62, 20, 13 |

The engine sources were read twice (once before judging, once to re-check every quoted line).

Read as context, in part (only the lines needed to trace a path): `src/core/app.cpp`, `app.hpp`, `model.cpp`,
`model.hpp`, `weather.cpp`; `src/screens/shell.cpp`, `shell.hpp`, `settings.cpp`, `kit.cpp`, `kit.hpp`,
`editor.cpp`, `keyboard.cpp`, `quick_panel.cpp`; `src/render/util.cpp`, `logger.hpp`; `src/jobs/job_queue.hpp`;
`src/platform/sysctl.cpp`; `../aports/foyer/APKBUILD`, `../scripts/build-debs.sh`, `../scripts/build-portable.sh`,
`../session/session.sh` lines 20-38 (read only, never executed).

Not read line by line: `tests/doctest.h` (third party, doctest 2.4.12), `src/external/*` (usage and versions
only, see 1.1), the artwork and fonts under `data/`, the rest of `src/` (other reviewers).
Not used: session search, other agents' files, the other reports in `out/`.

### 1.1 Third-party code in src/external (versions as far as identifiable)

| File | Lines | Identity | sha256 (first 16 hex) |
|---|---|---|---|
| nanosvg.h | 3012 | "Copyright (c) 2013-14 Mikko Mononen", **no version macro**; `NSVG_MAX_ATTR 128`, gradient `refIter` cap 32; no `paintOrder` field, so it is not a current upstream copy. Upstream commit could not be identified offline. | f1d6c8c28d1800e7 |
| nanosvgrast.h | 1457 | same header, no version | 06b46854a8405390 |
| fast_gaussian_blur_template.h | 438 | "Copyright (C) 2017-2022 Basile Fraboni", (C) 2014 Ivan Kutskir; no version | 63a71521f76ee831 |
| toml.hpp | 17752 | toml++ 3.4.0 (`TOML_LIB_MAJOR/MINOR/PATCH`) | 05ad104c530d33b8 |
| ini.c / ini.h | 322 / 184 | inih, "Copyright (C) 2009-2020, Ben Hoyt", no release number in the file | e7c50767734bc123 / 1de9d1a9d287a86e |
| json.hpp | 288 | not third party: "Minimal read-only JSON reader" written for Foyer | 969448d6cad9b407 |

How the engine uses them (`src/ui/engine/assets.cpp`): `nsvgParseFromFile(path, "px", 96)` + `nsvgRasterize` into
an RGBA32 surface on a worker thread (lines 222-241); `fast_gaussian_blur<Uint8>(in, out, w, h, 4, sigma)` on two
heap copies of the pixels (lines 263-274; the in/out pointer swap done by the template is handled correctly:
the result is copied back from `out`). Findings from this use: ENG-12, ENG-13, ENG-21.

## 2. Checks run (commands and real results)

All runs were wrapped in `bwrap` (`/tmp` → `$S/tmp`, `HOME`/`XDG_STATE_HOME` under `$S`, `--unshare-net`,
`PATH=/usr/bin:/bin`, i.e. without `foyer-ctl`/`foyer-app`). Compiler: g++ (GCC) 16.2.1. Nothing was downloaded
(`-DFETCHCONTENT_FULLY_DISCONNECTED=ON`, `FOYER_BUNDLE_SDL` never enabled).

### Check 1 — warnings build

```
cmake -S $ROOT/foyer -B $S/warn -G Ninja -DCMAKE_BUILD_TYPE=Release -DFETCHCONTENT_FULLY_DISCONNECTED=ON \
  -DCMAKE_CXX_FLAGS="-Wall -Wextra -Wpedantic -Wshadow -Wconversion -Wnull-dereference -Wformat=2"
ninja -C $S/warn          # 58/58 targets built
```
168 warning lines, 63 distinct (file:line:message). Foyer's own code: **43**; third party: 20
(fast_gaussian_blur_template.h 11, json.hpp 8 `-Wnull-dereference`, doctest.h 1).

| Own file | Warnings | | Own file | Warnings |
|---|---|---|---|---|
| src/screens/settings.cpp | 11 | | src/ui/engine/widgets.cpp | 3 |
| src/ui/engine/assets.cpp | 7 | | src/ui/engine/canvas.cpp | 2 |
| src/screens/shell.cpp | 5 | | src/ui/engine/engine.cpp | 2 |
| src/ui/engine/units.cpp | 5 | | tests/test_engine.cpp | 2 |
| src/ui/engine/text.cpp | 3 | | src/core/app.cpp, src/screens/editor.cpp, src/ui/engine/node.cpp | 1 each |

By kind: `-Wconversion` 34 (all int/size_t → float in pixel arithmetic, harmless), `-Wshadow` 3,
`-Wformat-nonliteral` 2, "hex escape sequence out of range" 4 (on by default, no flag needed).
Warnings that point at real defects:
- `src/screens/settings.cpp:1172,1173,1289 (x2): hex escape sequence out of range` → **ENG-10** (garbled "°C" and a broken `-Werror` build).
- `src/screens/shell.cpp:672: format not a string literal` (`strftime` with the user's `clock_format`) → **ENG-22**.
- `src/screens/settings.cpp:611` (`snprintf` in a local helper, all callers pass literals) and the 8 `json.hpp`
  null-dereference warnings (callers check for null) are false alarms.

Same tree with the CI's own flags: `cmake ... -DCMAKE_BUILD_TYPE=Release -DFOYER_WERROR=ON` → `ninja` **fails**:
`FAILED: src/CMakeFiles/foyer.dir/screens/settings.cpp.o`, 4 × `error: hex escape sequence out of range [-Werror]`
(`$S/logs/werror-build.log`). Only `foyer_tests` (which does not contain settings.cpp) links.

### Check 2 — ASan + UBSan build, ctest

```
cmake -S $ROOT/foyer -B $S/asan -G Ninja -DCMAKE_BUILD_TYPE=Debug -DFETCHCONTENT_FULLY_DISCONNECTED=ON \
  -DCMAKE_CXX_FLAGS="-fsanitize=address,undefined -fno-omit-frame-pointer" ...   # built
ctest --test-dir $S/asan --output-on-failure
```
| Run | doctest | ctest |
|---|---|---|
| default video driver (tests ask for `offscreen,dummy`, tests/test_engine.cpp:25) | 65/65 cases, 551/551 assertions | **Failed**: LeakSanitizer, 14 × 128 bytes, every stack inside `<unknown module>` under `pthread_once` (Mesa, loaded by SDL's offscreen driver) — not Foyer code |
| `SDL_VIDEO_DRIVER=dummy` (what CI and the APKBUILD use) | 65/65, 551/551 | Passed, no report |
| same two with `ASAN_OPTIONS=detect_leaks=1:detect_stack_use_after_return=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1` | 65/65, 551/551 | identical: Mesa leaks with the default driver, clean with dummy |

No ASan or UBSan report from Foyer code in any test run. Repeats, order, locale, time zone (ASan binary, dummy driver):
- 20 repeats in file order: 20 passes.
- `--order-by=rand --rand-seed=1..15`: **6 of 15 fail** (seeds 4, 5, 7, 9, 10, 11), always
  `tests/test_model.cpp:188: ERROR: CHECK( fs::exists(cfg / "apps.d/jellyfin.toml") ) is NOT correct!` → ENG-23.
- `LC_ALL=C`, `LC_ALL=de_DE.UTF-8`, `LC_ALL=tr_TR.UTF-8`, `LANG=de_DE.UTF-8 LC_NUMERIC=de_DE.UTF-8`,
  `TZ=Pacific/Kiritimati`, `TZ=America/Los_Angeles`, `LC_ALL=de_DE.UTF-8 TZ=Pacific/Kiritimati`: all 65/65, 551/551,
  **no difference**. (Neither Foyer nor the tests call `setlocale`, so the process stays in the "C" locale
  whatever the environment says; the locale runs therefore prove little.)

### Check 3 — TSan build of the tests

`-DCMAKE_BUILD_TYPE=Debug -DCMAKE_CXX_FLAGS="-fsanitize=thread -fno-omit-frame-pointer -O1"`, target `foyer_tests`.
65/65, 551/551. Default driver: 29 race reports, every frame in `libgallium-26.3.2` (Mesa, uninstrumented).
`SDL_VIDEO_DRIVER=dummy`: **0 reports**. The tests touch the image cache with one worker and one request at a
time, so this says little; a probe that hammers the cache from the UI thread (`$S/probes/p6_assets.cpp race2`)
does produce a TSan report in Foyer code → ENG-20.

### Check 4 — `g++ -fanalyzer`

`g++ -std=gnu++23 -O1 -fanalyzer -c` on the 9 engine translation units, in parallel: finished in 6 s wall
(assets.cpp 6 s, the others ≤ 3 s), **0 warnings**. Repeated at `-O0` with
`-Wanalyzer-too-complex -Wanalyzer-symbol-too-complex`: 171 + 62 "too complex" notes and nothing else — the
analyzer gives up on most of the C++ here, so the empty result is weak evidence.

### Check 5 — offscreen smoke test under ASan

```
FOYER_DATA_DIR=$ROOT/foyer/data SDL_VIDEODRIVER=<drv> $S/asan/src/foyer -c $S/cfg5 --size <WxH> --screenshot <png>
```
| Driver | Size | Exit | Time | PNG | Sanitizer output |
|---|---|---|---|---|---|
| dummy | 854x480 | 0 | 2 s | written, 44,354 bytes, 854x480 RGB | none |
| dummy | 3840x2160 | 0 | 61 s | written, 202,362 bytes, 3840x2160 RGB | none |
| offscreen | 854x480 | 1 | 3 s | written, 48,281 bytes | LeakSanitizer: 1 × 128 bytes inside Mesa |
| none set (no DISPLAY) | 854x480 | 1 | 4 s | written, 48,281 bytes (SDL picked offscreen) | same Mesa leak |

So no display is needed; `dummy` is the clean choice, `offscreen` works but pulls in Mesa and its leak makes
the exit code 1. Printed in every run (expected, PATH has no foyer-ctl): `sh: line 1: foyer-ctl: command not
found` and `[warning] Job N failed (exit 127): foyer-ctl net status` / `... audio volume/get`; log line
`Video: software renderer, output 854x480`. Both screenshots were inspected: the Home tab with five tiles,
complete and correctly scaled at both sizes. 61 s at 4K is ASan plus SDL's software renderer (gdb samples show
the time in `Engine::screenshot`/software blits), the Release binary needs 17 s for the same run (exit 0, PNG written).

### Additional checks I added

- Seven engine-level probes built against the engine objects of the ASan / TSan / Release builds
  (`$S/probes/p1 … p8`, `build.sh`), results quoted in the findings.
- 77 scripted runs of the real binary (`--keys`, `--open`, always `--screenshot`, `-c` under `$S`), ASan and
  Release, incl. gdb traces; logs in `$S/runs/<name>/out.log`.
- Option matrix (configure, and build where possible): `FOYER_EVDEV=OFF` (does not build, ENG-15),
  `FOYER_CEC=ON` (configure stops: libcec is not installed here — unverified), `BUILD_SHARED_LIBS=ON` (ENG-24),
  no build type (flags are just `-std=gnu++23 -Wall -Wextra`: no optimisation; every packaging script passes
  `-DCMAKE_BUILD_TYPE=Release`), `FOYER_WERROR=ON` (fails, above).
- Shipped data against code defaults: every key of `data/settings.toml` equals the default in
  `src/core/model.hpp:73-105` (incl. `asset_budget_mb = 96` = `AssetCache`'s default); `data/layout.toml` and
  `apps.d` name only existing apps and icons; all three themes name only `Inter-Medium.ttf`, the one font shipped;
  the engine's `Tokens` defaults equal `themes/default/theme.toml`. No disagreement found.

## 3. Findings (most severe first)

Severity scale of the brief. "Release" means the plain `-DCMAKE_BUILD_TYPE=Release` binary (`$S/warn/src/foyer`),
"ASan" the Debug ASan+UBSan binary; both run offscreen with `--screenshot`, keys injected with `--keys`
(the launcher's own script option, `src/core/app.cpp:914-926`). Exit 139 = SIGSEGV, 134 = abort from glibc's
heap checks. Files under `src/screens`, `src/core` are outside my line-by-line area; I report them where the
defect is a node/layer lifetime problem that the engine's design makes possible, and say so.

### ENG-1 — critical — `src/screens/shell.cpp:701` (with :236-238, :482, :633)
**The weather card pointer dangles after any tab switch; the next weather update writes into freed memory.**

`weather_card_` is set in `build_home()` and reset only at the start of `build_home()`. `show_tab()` and
`on_enter()` destroy the card with `clear_children()`; when the new tab is "Apps" or "Settings",
`build_home()` does not run, so the pointer keeps the old address. `Shell::tick()` (every frame, also while the
shell is covered by a page) then calls `set_snapshot()` on it as soon as the weather generation changes.

```cpp
236|        if (content_) {
237|            content_->clear_children();
238|            build_tab(app_.ui());
...
482|        weather_card_ = nullptr;                 // only place it is cleared (build_home)
...
701|        if (weather_card_) weather_card_->set_snapshot(app_.weather().snapshot());
```
Conditions (ordinary use once a weather location is set, i.e. the card exists on Home): the Apps or Settings
tab is showing — or any settings page opened from it — and a refresh stores new data
(`src/core/weather.cpp:397 gen_++`: at startup, every 30 minutes `src/core/app.cpp:958`, and on "Refresh now").
"Settings → Weather → Refresh now" is therefore a direct trigger. `set_snapshot` assigns strings into the freed
card's child nodes: heap corruption, crash at some later allocation.

Confirmed: real binary, weather location + valid `weather.cache` in the scratch config, `--open :settings`.
ASan: `heap-use-after-free READ of size 8 … Shell::weather_refresh_check() src/screens/shell.cpp:701 ←
Shell::tick shell.cpp:708 ← Engine::update engine.cpp:279` (`$S/runs/r5_asan`). Release, three runs:
exit 134 `corrupted size vs. prev_size while consolidating`, exit 134 `free(): double free detected in tcache 2`,
exit 139 (`$S/runs/r5_rel_1..3`). The same config without the tab switch runs clean (`r5_home`).

Fix: clear `weather_card_` (and every other cached child pointer of the content: `hero_title_`, `hero_sub_`)
wherever `content_->clear_children()` is called — best inside one `clear_content()` helper used by `show_tab`,
`on_enter` and `weather_refresh_check`. Confidence: high.

### ENG-2 — critical — `src/screens/settings.cpp:459-482` and 21 more callbacks (with `src/ui/engine/engine.cpp:285`)
**Settings pages start `foyer-ctl` jobs whose callbacks capture `this` without a liveness check; leaving the page
before the job returns runs the callback on a destroyed page.**

```cpp
457|    void NetworkPage::refresh()
459|        app_.jobs().run(ctl("net", "status"), [this](const JobResult &r) {
461|            ifaces_->clear_children();
...
528|            app_.jobs().run(ctl("bt", "scan"), [this](const JobResult &r) { list(r.output); });
```
`JobQueue` has no cancel and no owner (`src/jobs/job_queue.hpp:26-42`); a popped page is deleted when its exit
animation ends (`engine.cpp:285 it = dying_.erase(it)`, a fraction of a second) or at once under reduce-motion. The same
pattern, unguarded: settings.cpp lines 160, 165, 185, 193, 204, 297, 309, 317, 385, 409, 421, 434, 459, 489,
503, 523, 528, 540, 545, 561, 587, 596 (Audio, Display, Network, Bluetooth, System pages). StatsPage (:731-734),
WeatherPage (:1234-1236) and QuickPanel do it right with a `weak_ptr` ("page already popped").
Ordinary trigger: Settings → Bluetooth → "Search for devices" (the toast says "Searching for 10 seconds…") →
Back; or Network → Scan → Back; or opening and leaving any of these pages faster than `foyer-ctl` answers.

Confirmed: real binary, keys `up,right,right,down,down,right,accept,back` (open Network, leave). Jobs were made
slow (1 s) by binding a sleeping wrapper over the sandbox's `/bin/sh`; no `foyer-ctl` in PATH. ASan:
`heap-use-after-free READ of size 8 … operator() src/screens/settings.cpp:461 ← JobQueue::handle_event
job_queue.cpp:177 ← App::handle app.cpp:810`, `freed by … NetworkPage::~NetworkPage() ← Engine::update
engine.cpp:285` (`$S/runs/job_asan`). Release: 1 of 3 runs aborted with `free(): double free detected in
tcache 2` (`job_rel_1`), 2 passed by luck. Control (stay on the page): clean. Not reproduced with the real
`foyer-ctl` (forbidden here); the job duration is the only thing I substituted.

Fix: give `Page` (the base class in kit.hpp) the `alive_` token StatsPage already has and wrap job submission in
one helper that drops the result when the token expired; or let `JobQueue::run` take an owner token. Confidence: high.

### ENG-3 — high — `src/screens/editor.cpp:55-61` and `:203-210` (with `:10-22`, `src/screens/kit.cpp:38-41`)
**Reordering a tab or a tile in the layout editor destroys the row whose callback is running; the launcher
crashes on every Left/Right press there.**

```cpp
55|            r->on_adjust = [this, i, &e](Action a) {
56|                move_item(app_.layout().tabs, i, a == Action::Right ? 1 : -1);
57|                app_.save_layout();
58|                rebuild_page(*this, e);                       // page.root = std::make_unique<Node>()  (editor.cpp:14)
59|                if (Node *n = root->find("tab" + std::to_string(std::clamp(i + ...   // reads captures of the destroyed closure
```
`rebuild_page()` replaces the page's root, which deletes the `RowButton` that owns this `std::function`
(and the `on_action` lambda in kit.cpp:38-41 that called it). Line 59 then reads `i` and `this` out of the freed
closure; line 208 does the same in the tile reorder (`R()`, `root`). The two reorder callbacks that only
`return true` after the rebuild (:139-144, :187-194) run on a destroyed closure too but touch nothing.

Confirmed, default settings: `--open :layout --keys right` → ASan `heap-use-after-free READ of size 8 … operator()
src/screens/editor.cpp:59 ← operator() kit.cpp:39 ← Engine::dispatch engine.cpp:146`; Release exit 139 in 4 of 4
runs (`$S/runs/r4_release_1..3`, `r4_rel_new`), each **after** `layout.toml` had been rewritten ("Apps" now before "Home"). Tile reorder,
`--open :layout --keys accept,down,accept,down,down,right` → ASan same report at `editor.cpp:208`; Release exit 139
in 3 of 3 (`$S/runs/f3b_*`); control without the last key: clean.

Fix (engine, covers ENG-3/4/5 together): never delete nodes or layers synchronously from inside dispatch/tick —
move the old root / popped layer into an engine "graveyard" emptied at the start of the next `update()`; and in
`Engine::dispatch` call copies (`auto fn = n->on_action; fn(a);`). Local fix: copy what is needed before
`rebuild_page` (`int target = …; LayoutEditor *self = this;`). Confidence: high.

### ENG-4 — high — `src/ui/engine/engine.cpp:106-123` (callers `src/screens/kit.cpp:209-213`, `quick_panel.cpp:93-94`, `keyboard.cpp:213-217`)
**`Engine::pop()` deletes the layer before returning whenever it is not animated (reduce-motion, or
`pop(false)`), while the callback that called it is still running inside that layer.**

```cpp
109|        auto l = std::move(layers_.back());
113|        if (animate && !Motion::reduce) { ... dying_.push_back(std::move(l)); }
123|    }                                                   // otherwise `l` dies here
// kit.cpp
209|            b->on_activate = [this, i, &e] {
210|                auto cb = on_pick_;
211|                e.pop();
212|                if (cb) cb(i);                           // `i` lives in the closure that pop() just freed
// quick_panel.cpp
93|            add("Settings", "sliders", [this] { app_.ui().pop(false); app_.open_settings(); });
```
(a) With `reduce_motion = true` **every choice list** (15 `ChoiceSheet` users: the power menu `src/core/app.cpp:578`,
10 in settings.cpp such as HDR mode and weather units, 4 in the layout editor) passes a freed, usually garbage
index to its handler.
Confirmed: `reduce_motion = true`, `--open :display --keys down,down,accept,accept` → ASan `heap-use-after-free
READ of size 4 … operator() src/screens/kit.cpp:212 ← Engine::dispatch engine.cpp:157`; Release exit 139 in 3 of 3
(`$S/runs/r2_release_reduce_1..3`); with animations on: clean.
(b) Quick panel → "Settings"/"Display" (`pop(false)`, default settings) reads `this->app_` from the freed panel.
Confirmed: `--keys menu,down,accept` → ASan `heap-use-after-free READ of size 8 … operator()
src/screens/quick_panel.cpp:93` (`$S/runs/r3_quick`). The glibc Release binary survived 5 of 5 runs (the freed
bytes were still intact); not tested on musl, whose allocator returns memory differently.
(c) `FilePicker` (keyboard.cpp:213-217, `cb(p)` after `pop()`): same shape as (a) under reduce-motion; by reading only.
`ConfirmDialog::finish` and the on-screen keyboard copy what they need first and are safe.

Fix: as in ENG-3 (deferred deletion in `pop()`); locally `int idx = i;` before `e.pop()`, and
`App &app = app_;` in quick_panel.cpp:93-94. Confidence: high for (a) and (b), medium for (c).

### ENG-5 — high — `src/ui/engine/engine.cpp:277-281` (trigger `src/screens/kit.cpp:275-284`)
**`Engine::update()` walks `layers_` with a range-for while `Layer::tick()` may pop or push layers.**

```cpp
277|        for (auto &l : layers_) {
278|            a |= l->enter.step(dt, 300.f);
279|            a |= l->tick(*this, dt);          // ConfirmDialog::tick -> finish() -> e.pop()
280|            a |= tick_node(*l->root, dt);     // l is the moved-from slot of the popped vector element
```
The only in-tree trigger is the countdown of "Keep this resolution?" (`src/core/app.cpp:437-442`, 15 s, shown
after a display-mode change): when nobody answers, `ConfirmDialog::tick` pops its own layer. A tick that pushes
reallocates the vector under the loop instead.

Confirmed: engine probe (`$S/probes/p2_tick_pop.cpp`): pop → UBSan `engine.cpp:280:32: runtime error: member
access within null pointer of type 'struct Layer'` + SEGV; push → ASan `heap-use-after-free … engine.cpp:280`,
freed at `Engine::push engine.cpp:96`. Real binary with `session.conf.pending` in the scratch config and the
countdown shortened to 1 s with gdb (screenshot mode stops after 8 s): ASan build → the same UBSan line and
SIGSEGV in `Engine::update` (`$S/logs/gdb-cd_asan.log`); Release with `reduce_motion = true` → SIGSEGV in
`Engine::update`, and no `mode/revert` job appears in the log (`gdb-cd_rel_reduce.log`); Release with default settings
→ survives and runs `foyer-ctl display mode/revert` (`gdb-cd_rel.log`) — only because the optimiser dropped the
null store of the moved-from `unique_ptr` and the layer is still alive in `dying_` (`-Os` and
`-fno-lifetime-dse` builds of the probe crash). The crash is softened by `../session/session.sh:22-36`, which
restores the old mode when the session comes back with a stale `.pending`.

Fix: do not change `layers_` during the walk: while `update()` runs, let `pop()`/`push()` queue the operation
(an `updating_` flag and a small vector of pending operations) and apply it after the loop; together with the
deferred deletion of ENG-3 the popped layer then also stays alive for the rest of its own `tick`. Confidence: high.

### ENG-6 — high — `src/ui/engine/text.cpp:16-20` and `:32-37`
**A font that cannot be opened is cached as an alias of the Inter font and then closed twice: the launcher
crashes at start-up whenever the active theme names a missing or unreadable font.**

```cpp
18|        for (auto &[k, f] : fonts_) if (f) TTF_CloseFont(f);
...
34|            f = get("Inter-Medium.ttf", px);
35|            fonts_[key] = f;
36|            return f;   // alias; closed via the Inter entry
```
The comment is not true: `clear()` closes every non-null entry, so the Inter `TTF_Font` is closed once under its
own key and once more for every alias. `clear()` runs from `Engine::set_tokens`/`configure` — on every
`SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED`/`WINDOW_RESIZED`/`DISPLAY_CURRENT_MODE_CHANGED`
(`src/core/app.cpp:813-816`), on every appearance change, and in `~Engine`.
Conditions: a theme with `[fonts] body` or `display` that is not found or not a loadable font
(`src/core/model.cpp:514-522` passes the name through). Only `Inter-Medium.ttf` is shipped, so any other name
depends on a file the user installed. Result: crash during start-up, init respawns the session, same crash:
black screen until the theme is fixed over ssh. Picking such a theme in Settings → Appearance ends the same way at
the next appearance change, resize or restart.

Confirmed: probe (`p1_font_alias.cpp`) → ASan `SEGV … in pthread_rwlock_rdlock ← FontCache::clear()
src/ui/engine/text.cpp:18`. Real binary, theme `[fonts] body = "Missing-Font.ttf"`: ASan same stack via
`Engine::set_tokens engine.cpp:47 ← App::apply_appearance app.cpp:406 ← App::handle app.cpp:816`, no screenshot;
Release 3 runs: exit 134, 139, 134, no screenshot (`$S/runs/font_rel_1..3`); a run that tries to switch away from
that theme in Settings aborts with `double free or corruption (!prev)` (`font_rel2`).
Theme-local font file with random bytes: Release exit 139 (`font_corrupt`); the same theme with a valid font:
exit 0 (`font_ok`).

Fix: do not store the alias as an owning entry — keep a second map `alias_` (key → key of the real font), or
store `nullptr`-owned aliases in a separate `std::set` and skip them in `clear()`. Confidence: high.

### ENG-7 — high — `src/ui/engine/engine.cpp:81-82` and `:91` (trigger `src/screens/shell.cpp:692-698`)
**`Layer::saved_focus` is a raw node pointer that nothing clears when the node dies; `pop()` dereferences it.**

```cpp
81|        Node *f = l->saved_focus;
82|        if (!f || !l->root->contains(f)) f = l->initial_focus;     // contains() walks f->parent_
...
91|            t->saved_focus = Focus::current();                    // push(): remember focus of the covered layer
```
`Focus` and `Node::remembered` are cleaned up in `~Node` (`node.cpp:72-74`), `saved_focus`/`initial_focus` are
not. If the covered layer rebuilds part of its tree, the next `pop()` reads a freed node; when the walk happens
to reach the root, the freed node becomes the focus and its `on_focus_changed` is called.
In-tree trigger: `Shell::weather_refresh_check()` rebuilds the tab content when the card's visibility flips
(first successful fetch, i.e. while the user sits in Settings → Weather after choosing a location).

Confirmed at engine level: probe `p4_saved_focus.cpp` (push a page, rebuild the lower layer's content, Back) →
ASan `heap-use-after-free READ of size 8 … Node::contains node.cpp:120 ← Engine::activate_layer engine.cpp:82 ←
Engine::pop engine.cpp:119`; the Release probe does not crash, focus lands on whichever node reuses the address.
The in-app trigger is traced by reading only (the launcher does not fetch weather in screenshot mode).

Fix: in `~Node` also clear the owning layer's `saved_focus`/`initial_focus` (keep a `Layer*` on the root, or let
`Focus::node_destroyed` walk the engine's layers); or store the focus as an id and look it up on return, as
`rebuild_all()` already does. Confidence: high for the engine defect, medium for the described trigger.

### ENG-8 — high — `src/ui/engine/engine.cpp:118-121` with `src/screens/shell.cpp:628-635`
**After Back from any page or panel the shell has no focus (Apps and Settings tabs) or the wrong focus (Home):
the engine restores the focus, then `on_enter()` deletes the focused node.**

```cpp
118|        if (Layer *t = top()) {
119|            activate_layer(t);        // focus restored to the saved tile
120|            t->on_enter(*this);       // Shell::on_enter: content_->clear_children(); build_tab(...)
// shell.cpp
633|        else { content_->clear_children(); build_tab(app_.ui()); }
```
`build_home` then focuses the first tile (shell.cpp:559); `build_library`/`build_settings` set only
`initial_focus`, which nobody applies, so nothing is focused. The next D-pad press takes `Focus::move`'s
"no focus" branch (`focus.cpp:108-111`): first focusable of the layer = the "Home" tab button, and focusing a
tab button switches the tab (shell.cpp:180).

Confirmed with screenshots of the real binary at 1280x720, default data (`$S/runs/f6_a1..a4/shot.png`):
`up,right,right,down` → Settings tab, "Appearance" focused; `…,accept,back` → Settings tab, **no tile
focused**; `…,accept,back,right` → **Home tab shown, "Home" button focused**; control `up,right,right,down,right`
→ "Layout" focused. So every visit to a settings page ends with the user thrown back to Home on the next press.
On Home the rebuild focuses the first tile again (shell.cpp:556-559, by reading), so closing the quick panel or
a page moves the focus away from the tile the user was on.

Fix: in `Shell::on_enter` rebuild only when layout/apps really changed (a generation counter in App), or
remember the focused node's `id` before the rebuild and `Focus::set(root->find(id))` after it (what
`rebuild_page` in editor.cpp:12-20 does); in the engine, call `on_enter` before `activate_layer`. Confidence: high.

### ENG-9 — medium — `src/ui/engine/text.cpp:206` (with `:195`, `src/ui/engine/node.cpp:294-313`)
**Single-line texts are ellipsized although they fit: the clock reads "17:…" at 1280x720, at 1600x900 and at
110 % UI scale.**

```cpp
206|        int wrap = std::max(1, (int) (r0.w - e.metrics().dp(style.pad.l + style.pad.r)));   // paint
195|        int wrap = std::isfinite(avail_w) ? std::max(1, (int) avail_w) : 0;                // measure
```
A row measures its children and sums widths and gaps in one order, `arrange_node` sums them in another
(node.cpp:291-295); with a scale that is not exactly representable (0.7333, 0.8333, 1.1, 2.2) `free` comes out
as about -1e-5, the shrink branch (node.cpp:304-313) takes a hair off every child, a 52-px text gets a frame of
51.999996 px, `(int)` makes that 51, and `ellipsize` (text.cpp:50) cuts a text that is 52 px wide.

Confirmed: probe `p5_text_layout.cpp` (the status row of the shell rebuilt node for node): at 1280x720
`'Offline' tex=52 frame.w=51.999996 wrap=51 → ELLIPSIZED`, same for the volume and the clock. Sweep over all
1440 clock values × 3 network labels (`$S/logs/p5-clock.log`): clock cut in 1440 of 4320 layouts at 1280x720
(every minute of the day next to "Offline"), 658 at 1600x900, 2880 at 1920x1080 with 110 % UI scale, 2880 at
3840x2160 with 110 %; 0 at 854x480, 1024x576, 1366x768, 2560x1440, 3840x2160 at 100 % and 1920x1080 at 90/100/125 %.
Real binary at 1280x720,
default data: the top bar shows "Offli…" and "17:…", the hint bar "Sele…" instead of "Select"
(`$S/runs/f6_a1/shot.png`, `wx_units/shot.png`).

Fix: round, do not truncate (`(int) std::lround(...)`, or `ceil(w - 0.01f)`) in text.cpp:195/206, and make
`arrange_node` ignore |free| < 0.01 px before shrinking. Confidence: high.

### ENG-10 — medium — `src/screens/settings.cpp:1172-1173` and `:1289` (build: `CMakeLists.txt:17-18`, `.github/workflows/ci.yml:21`)
**`"\xC2\xB0C"` is not "°C": the hex escape swallows the letter. The Units row shows garbage, and the CI's own
`-Werror` configuration cannot compile the file.**

```cpp
1172|            ? "Fahrenheit (\xC2\xB0F, mph)"
1173|            : "Celsius (\xC2\xB0C, km/h)";
1289|            std::vector<std::string>{"Celsius (\xC2\xB0C, km/h)", "Fahrenheit (\xC2\xB0F, mph)"},
```
`C` and `F` are hex digits, so `\xB0C` is one escape, out of range, truncated to 0x0C. A three-line test program
compiled with the same g++ prints the bytes `… 28 C2 0C 29` for `"Celsius (\xC2\xB0C)"` (`C2 B0 46` when written
as `"\xC2\xB0" "F"`, the form `src/platform/sysctl.cpp:231` already uses).
Confirmed in the product: Release binary, Settings → Weather: the row reads "Celsius (▯▯, km/h)"
(`$S/runs/wx_units/shot.png`); the choice sheet has the same strings. Build: GCC reports
`hex escape sequence out of range` without any `-W` flag; with `-DFOYER_WERROR=ON` — exactly what the
`alpine-musl` CI job passes — the build stops with 4 errors in settings.cpp (`$S/logs/werror-build.log`, GCC
16.2.1). I could not look at the CI's own history; by this reproduction that job cannot be green on this tree,
so its test step never runs.
Fix: `"Celsius (\xC2\xB0" "C, km/h)"` / `"Fahrenheit (\xC2\xB0" "F, mph)"`. Confidence: high.

### ENG-11 — medium — `src/ui/engine/assets.cpp:250-254`
**Every raster image that is scaled loses brightness where it is translucent (dark fringes on logos with
alpha).**

```cpp
252|                out = SDL_CreateSurface(ow, oh, SDL_PIXELFORMAT_RGBA32);
253|                if (out) SDL_BlitSurfaceScaled(src, nullptr, out, nullptr, SDL_SCALEMODE_LINEAR);
```
`src` is an RGBA surface with SDL's default blend mode (BLEND), so the blit alpha-blends it onto transparent
black: colour is multiplied by alpha, alpha is kept. The texture is then drawn with `SDL_BLENDMODE_BLEND`
(straight alpha, assets.cpp:112) and multiplied by alpha a second time. `crop_center` gets it right
(`SDL_SetSurfaceBlendMode(s, SDL_BLENDMODE_NONE)`, line 190); the scaling blit does not.
Confirmed: probe `p6_assets alpha`, a 64x64 PNG with every pixel rgba 255,255,255,128 through
`AssetCache::decode`: same size → `255,255,255,128`; scaled to 32x32, to 128x128, and cover 48x32 →
`128,128,128,128` (`$S/logs/p6-alpha.log`). Affects PNG/WebP art and icons with soft edges or transparency
(almost every request is scaled); SVG takes another path and is fine. Nothing shipped in `data/` is a raster
image, so the default box does not show it; user-supplied art does.
Fix: `SDL_SetSurfaceBlendMode(src, SDL_BLENDMODE_NONE);` before line 253. Confidence: high.

### ENG-12 — medium — `src/ui/engine/assets.cpp:85-88, 93-94, 120-122, 133, 144-147` (with `src/ui/engine/widgets.cpp:54-55, 61-64`)
**An image that fails once is never tried again until restart: the failed entry stays in the cache map and
every later request for the same file and size gets it back.**

```cpp
 85|            if (a.use_count() <= 2 && SDL_GetTicks() - a->last_used > 30000) {
 86|                a->state = -1;                       // "nobody wants it" is recorded as a failure
...
133|        if (bytes_ <= budget_) return;               // evict(): early return ...
144|        for (auto it = map_.begin(); it != map_.end();) {   // ... so this purge of failed entries
145|            if (it->second.use_count() == 1 && it->second->failed()) it = map_.erase(it);   // runs only when over budget
```
Three ways into state -1: decode error (file missing, half written, unreadable — line 94), texture creation
failure (line 121, not even logged), and the worker's skip of requests older than 30 s whose node is gone
(line 85; e.g. a page closed while a slow decode blocked the queue — when the page is opened again its images
stay blank). `Image::tick` never re-requests while `handle_` is set (widgets.cpp:54-55).
Confirmed: probe `p6_assets retry` (`$S/logs/p6-retry.log`): `1. file missing -> FAILED (cache entries 1)`,
`2. file now exists, same request again -> FAILED (same Asset object: yes)`, `3. all handles dropped + evict(),
request again -> FAILED (entries 1, bytes 0, budget 100663296)`, `4. control: same file at another size -> ready`.
On an appliance with weeks of uptime: art copied in while the launcher runs, or one transient failure, stays
invisible until the next restart.
Fix: in `request()`, when the hit is failed and only the map holds it, erase it and queue a fresh asset (with a
retry limit or a few seconds of back-off); purge failed entries before the early return of `evict()`; give the
"skipped" case its own state; log the `SDL_CreateTextureFromSurface` error. Confidence: high.

### ENG-13 — medium — `src/ui/engine/assets.cpp:172-181, 243-257`
**Decode has no size limit: the source is decoded at full size, and for "cover" the whole source is scaled
before it is cropped. A 124-byte file costs a quarter of a gigabyte; a strip-shaped wallpaper costs gigabytes.**

```cpp
178|        double s = cover ? std::max(sx, sy) : std::min(sx, sy);
179|        ow = std::max(1, (int) std::lround(sw * s));        // cover: the long side is scaled by the short side's factor
...
252|                out = SDL_CreateSurface(ow, oh, SDL_PIXELFORMAT_RGBA32);
257|        if (out && cover && bw > 0 && bh > 0) out = crop_center(out, bw, bh);
```
Measured with the Release build (`$S/logs/p6-aspect.log`, `p6-huge*.log`), one decode each:

| Source | Request | Time | Peak RSS |
|---|---|---|---|
| 4000x2 PNG, 124 bytes | cover 320x184 (a tile) | 139 ms | +255 MB (368,000 x 184 intermediate) |
| 2x3000 PNG, 144 bytes | cover 320x184 | 312 ms | +327 MB |
| 8000x8000 PNG, 265 KB | cover 304x168 | 606 ms | 263 MB |
| 16000x16000 PNG, 1.0 MB | cover 304x168 | 2.5 s | 995 MB |

By the same arithmetic a 1920x1 gradient strip used as the blurred 4K wallpaper (box 960x540) asks for
1,036,800 x 540 x 4 = 2.2 GB, and up to three workers decode at once. Nothing crashes at these sizes on a 16 GB
box, but the stated requirement is that a huge file must not stall or endanger the launcher, and the memory is
shared with the GPU and the running app. By reading: `blur_surface` (line 267) allocates two more full copies
in `std::vector`; a `std::bad_alloc` there is thrown on a worker thread with no handler = `std::terminate`.
Fix: compute the centred source rectangle that covers the box and scale only that
(`SDL_BlitSurfaceScaled(src, &src_rect, out, nullptr, …)` straight into a `bw x bh` surface); refuse sources
above a pixel budget; wrap the worker body in `try/catch`. Confidence: high (numbers measured), medium for the
`bad_alloc` path (not provoked).

### ENG-14 — medium — `CMakeLists.txt:44-46, 73`, `.github/workflows/ci.yml:10, 12, 18, 27, 29`
**The bundled-SDL build downloads four source archives without any hash, and the result runs as root.**

```cmake
44|  FetchContent_Declare(SDL3 URL https://github.com/libsdl-org/SDL/releases/download/release-3.4.10/SDL3-3.4.10.tar.gz)
45|  FetchContent_Declare(SDL3_ttf URL https://github.com/libsdl-org/SDL_ttf/releases/download/release-3.2.2/SDL3_ttf-3.2.2.tar.gz)
46|  FetchContent_Declare(SDL3_image URL https://github.com/libsdl-org/SDL_image/releases/download/release-3.4.8/SDL3_image-3.4.8.tar.gz)
73|  FetchContent_Declare(libxml2 URL https://download.gnome.org/sources/libxml2/2.13/libxml2-2.13.9.tar.xz)
```
Versions are pinned by URL only; no `URL_HASH`. This is the path of the portable glibc build
(`../scripts/build-portable.sh:17`) and of the `debian-glibc` CI job. The Alpine job pipes
`curl -fsSL …/SDL3_image-3.4.8.tar.gz | tar xz` (ci.yml:18) the same way; actions and containers are pinned by
mutable tag (`actions/checkout@v4`, `alpine:3.24`, `debian:bookworm`). libxml2 2.13.9 is pinned to an old
release line. Not run (downloads were forbidden); read only.
Fix: add `URL_HASH SHA256=…` to all four declarations, verify the tarball in ci.yml with `sha256sum -c`, pin
actions by commit SHA. Confidence: high (by reading).

### ENG-15 — low — `CMakeLists.txt:92-99` (with `src/core/app.cpp:677-890`, `tests/CMakeLists.txt:27-30`, `tests/test_core.cpp:13-14`)
**`-DFOYER_EVDEV=OFF` — and the documented fallback "libevdev not found; FOYER_EVDEV disabled" — does not build.**
Configure succeeds; `ninja` fails: `src/core/app.cpp:677: error: no declaration matches 'Foyer::Action
Foyer::App::resolve_air_action(int) const'`, the same for `update_air_grab` (:696), `proxy_release_all` (:714),
`on_airmouse` (:720), `'air_pending_' was not declared` (:767), `'on_airmouse' was not declared` (:890); and
`foyer_tests` fails to link: `undefined reference to Foyer::Airmouse::step(…)` / `sweep(…)` because
tests/CMakeLists.txt adds `airmouse.cpp` only `if (LIBEVDEV_FOUND)` while test_core.cpp uses it unconditionally
(`$S/logs/opt-noevdev-build.log`). Fix: guard the air-mouse definitions in app.cpp and the Airmouse test suite
with `#ifdef FOYER_EVDEV`, or make libevdev a hard requirement and delete the option. Confidence: high.
`-DFOYER_CEC=ON` could not be checked: libcec is not installed here and no CI job builds it (see "Unconfirmed").

### ENG-16 — low — `src/ui/engine/scroller.cpp:36-37` (with `:20-24`, `:57`; trigger `src/screens/shell.cpp:264`)
**A layout pass cancels the smooth scroll: on the Home tab rows never glide, they jump.**

```cpp
36|        if (offset_.target() > max_offset()) scroll_to(max_offset(), false);
37|        follow_focus(e, false);          // -> scroll_to(target, false) -> offset_.snap(target)
```
`tick()` starts the animation (`follow_focus(e, true)`), but `did_layout()` runs in the same frame whenever
something invalidated the layout and snaps the offset to the animation's target. On Home every focus move
changes the hero title (`hero_title_->set(info.title)`), which invalidates the layout.
Confirmed: probe `p8_scroll_snap.cpp` — offsets per frame after one key press: control `3.2 9.9 18.4 27.5 36.6
45.1 52.9 59.9 …`; with a text changed in the focus callback `100.0 100.0 100.0 …` (target 100). Real binary
(ASan, gdb breakpoint on `Scroller::scroll_to`, Home row with 12 tiles, 7 × Right): the row scroller is called
from `did_layout` while `now=9.9 target=308.0 active=1`, and is at `now=308.0 … active=0` at the next call
(`$S/logs/gdb-scroll.log`). Fix: `follow_focus(e, offset_.active())` in `did_layout`, i.e. keep an animation
that is already heading for the right place. Confidence: high.

### ENG-17 — low — `src/ui/engine/widgets.cpp:25-33` (with `:70`)
**`Image::set_path()` does not drop `pending_swap_`; a size change followed by a path change ends with the old
picture.** `set_path` resets `handle_` but keeps the queued request for the *old* path at the new size; when that
decode finishes, line 70 (`handle_ = pending_swap_`) replaces the new picture with it for good.
Confirmed: probe `p7_image_hit image`: red.png shown at 100 dp, node resized to 300 dp, `set_path(blue.png)` in
the same frame → after 600 frames `loaded=1, centre pixel rgb=(255,0,0) -> shows the OLD picture (red)`.
Needs a resize of more than 8 px and a path change within one decode time (wallpaper or weather icons during a
relayout), so it is rare. Fix: `pending_swap_.reset(); req_w_ = req_h_ = 0;` in `set_path`. Confidence: high.

### ENG-18 — low — `src/ui/engine/text.cpp:56`
**When the box is not wider than the "…" glyph, `ellipsize` returns the whole string plus "…".**
`TTF_MeasureString(f, s.c_str(), s.size(), std::max(0, max_w - dw), &mw, &fit);` — a `max_width` of 0 means
"unbounded" to SDL_ttf, so `fit` is the full length. Confirmed: probe (`$S/logs/p5-ellipsis.log`), text 211 px
wide, ellipsis 22 px: `wrap=23 -> drawn width 22 px`, `wrap=22`, `21`, `10`, `5`, `1` `-> drawn width 233 px
<-- wider than the box`. A text squeezed to (almost) nothing in a row is therefore drawn at full length over its
neighbours instead of disappearing (`wrap` is at least 1, text.cpp:206). I did not find a shipped screen that
squeezes a text that far. Fix: `if (max_w <= dw) return max_w >= dw ? dots : std::string();`. Confidence: high.

### ENG-19 — low — `src/ui/engine/node.cpp:54-55`
**The spring's end tolerance grows with the target value, so long scrolls end with a visible jump.**
`float span = std::max(1e-3f, std::fabs(target_) * 1e-3f);` — right for 0..1 values, wrong for a scroll offset
in pixels. Probe (`$S/logs/p5-spring.log`, stiffness 220 as the scroller uses): final frame jumps 0.10 px at a
target of 100 px, 0.90 px at 1000, **4.46 px at 5000**, 17.7 px at 20000, 95.9 px at 100000. Long lists (a few
screens down at 4K) end their scroll with a 2–5 px snap. Large and zero `dt` are handled (`dt` is clamped to
0.05 s and sub-stepped; settles for dt 0.016 … 3600 s; with dt = 0 it simply waits). Fix: an absolute
tolerance (e.g. 0.25 px / 1e-3) chosen by the caller, or `span` relative to the distance travelled. Confidence: high.

### ENG-20 — low — `src/ui/engine/assets.cpp:57` vs `:85` (and `src/ui/engine/widgets.cpp:76`); `src/core/app.cpp:39, 41` vs `assets.cpp:225, 245`
**Two unsynchronised accesses from the decode workers.** (a) `Asset::last_used` (plain `Uint64`) is written by
the UI thread on every cache hit and every tick, and read by a worker when it dequeues the asset. TSan, probe
`p6_assets race2`: `WARNING: ThreadSanitizer: data race … Write of size 8 … AssetCache::request
src/ui/engine/assets.cpp:57 … Previous read of size 8 by thread T1: AssetCache::worker() assets.cpp:85`. Benign
on x86-64 in practice; the worst outcome is a request wrongly skipped, which ENG-12 then makes permanent.
(b) The logger is built from `basic_lazy_file_sink_st` and `stdout_color_sink_st` (single-thread sinks, no
mutex), but `AssetCache::decode` logs warnings from worker threads while the UI thread logs too. By reading
only: spdlog is an uninstrumented shared library, TSan cannot see into it. Fix: make `last_used` a
`std::atomic<Uint64>`; use the `_mt` sinks. Confidence: high (a), medium (b).

### ENG-21 — low — `src/ui/engine/assets.cpp:222-241` (and `:39`)
**SVG decode time grows with the square of the path size and nothing bounds it; a worker is lost for that
time and `~AssetCache` waits for it.** Release build, one stroked polyline in a 24x24 viewBox decoded to 64x64
(`$S/logs/p6-svgpoints.log`): 2000 points 15 ms, 4000 56 ms, 8000 213 ms, 16000 817 ms, 32000 3.6 s,
64000 points (a 385 KiB file) 13.7 s. A 300,000-point file took 2,213,401 ms under ASan. The UI thread keeps
running; the cost is one of at most three workers, continuous repainting while `busy()`, and a blocked exit
(`for (auto &t : workers_) t.join();` — measured 0.4 s for ordinary in-flight decodes). 20 other malformed or
hostile SVG/PNG files (empty, truncated, NaN/negative/huge sizes, cyclic gradients, 20,000 nested groups,
absurd coordinates), each decoded three ways, produced either NULL or a surface, with no memory-error report
(`$S/logs/p6-broken.log`; `width='1e9'` at natural size asks for 4e18 bytes, which fails cleanly).
Fix: refuse SVG files above a size limit (e.g. 256 KiB) before parsing, or count shapes/points after
`nsvgParse` and refuse above a limit. Confidence: high.

### ENG-22 — low — `src/screens/shell.cpp:670-673` (outside my area; found through check 1)
**`strftime`'s result is not checked; with a long `clock_format` the clock shows stack garbage.**
```cpp
671|            char buf[64];
672|            strftime(buf, sizeof buf, app_.settings().clock_format.c_str(), localtime(&now));
673|            clock_->set(buf);
```
When the expansion does not fit in 64 bytes `strftime` returns 0 and leaves the array unspecified. Test program
with glibc and a format that expands to more than 64 characters: `strftime returned 0; NUL inside buf: NO` — so
`clock_->set(buf)` reads past the buffer until it meets a zero byte. Needs a user-written format in
settings.toml. Fix: `if (!strftime(...)) buf[0] = 0;` (or fall back to "%H:%M"). Confidence: high.

### ENG-23 — low — `tests/test_model.cpp:120-121, 188, 206-207, 214` and `tests/test_engine.cpp:332`
**The suite passes only in file order, and the one hit-test clipping assertion cannot fail.**
(a) "theme loading…" sets `FOYER_ISOLATED=1` and `Paths::init(<its temp dir>)` and never restores them; "legacy
import…" (line 188, `CHECK(fs::exists(cfg / "apps.d/jellyfin.toml"))`) passes only because of that leftover:
`maybe_import` skips apps that a data directory already ships (`src/core/model.cpp:691-697`). "shipped data files
parse" then points `Paths` at the source tree and unsets the variable. Result: 6 of 15 random orders fail;
`foyer_tests -tc="legacy import*"` alone passes, the same with `FOYER_DATA_DIR=<source>/data` fails — as it
will on any machine where Foyer's data is installed in `/usr/share/foyer`.
(b) `CHECK(e.hit_test(r1.x + 10, r1.y + 350) != items[3]);` is meant to prove that clipped content is not hit,
but y = 450 lies in item 4, so the check holds with or without clipping. Probe `p7_image_hit hit`: with a
`Scroller` the hit is `nullptr`, with a plain non-clipping `Node` it is `items[4]` — "PASSES" both times.
Fix: restore the environment and `Paths` in a fixture destructor (or make the legacy test set them itself);
use `r1.y + 250` and `== nullptr`. Confidence: high.

### ENG-24 — low — `src/CMakeLists.txt:39` (with `:61-62`)
**`add_library(inih external/ini.c)` has no `STATIC`: with `-DBUILD_SHARED_LIBS=ON` it becomes `libinih.so`,
which is not installed.** Configure check: `build.ninja` then builds `src/libinih.so`, and
`cmake_install.cmake` installs only the executable and `share/foyer` — an installed `foyer` would not start.
None of the three packaging scripts sets the variable, so this bites only a packager who does (some distro
macros do). Fix: `add_library(inih STATIC external/ini.c)`. Confidence: high (configure output), not run.

### ENG-25 — low — `../scripts/build-debs.sh:59`, `../scripts/build-portable.sh:19` (foyer-os, context)
**The .deb and portable builds cannot fail on a failing test.** Both run
`SDL_VIDEO_DRIVER=dummy $B/tests/foyer_tests | tail -1` under `/bin/sh -eu` (no `pipefail`): the pipeline's
status is `tail`'s. Only the APKBUILD's `check()` (`../aports/foyer/APKBUILD:32-35`) and the foyer CI run the
tests so that a failure counts — and the Alpine CI job does not get that far (ENG-10). Fix: drop the pipe
(`foyer_tests > log || { tail log; exit 1; }`). Confidence: high (by reading; scripts not executed).

## 4. Unconfirmed (worries I could not settle, and what would settle them)

1. **Loss of the GPU context / renderer.** No code handles `SDL_EVENT_RENDER_DEVICE_RESET` / `RENDER_TARGETS_RESET`
   (0 matches in `src/`). Both caches keep failures for good: a text whose texture could not be created stays
   cached with `tex == nullptr` (text.cpp:136-144), shape textures likewise (canvas.cpp:117, 133, 149), assets
   per ENG-12. After a GPU reset on the box the UI would probably stay blank or partly blank until restart.
   Settle: force a GPU reset on the box (amdgpu's `amdgpu_gpu_recover` debugfs entry) with the launcher idle.
2. **ENG-4(b) on musl.** The quick-panel use-after-free did not crash the glibc Release build in 5 runs. musl's
   allocator hands freed groups back differently; the box runs musl. Settle: the same key script
   (`--keys menu,down,accept`) with the Alpine binary, or a musl ASan build.
3. **ENG-2 with the real `foyer-ctl`.** I substituted the job duration (slow shell). Settle on the box:
   Settings → Bluetooth → Search → Back, a few times, with `FOYER_LOG_STDERR=info`.
4. **ENG-7 in the app.** The engine defect is proven; the first-weather-fetch trigger is traced by reading only.
5. **`-DFOYER_CEC=ON`.** Configure stops here at `pkg_check_modules(LIBCEC REQUIRED …)` (libcec not installed).
   `src/input/cec.cpp` exists and is wholly inside `#ifdef FOYER_CEC`; no CI job builds it. Settle: one CI job
   with `libcec-dev`.
6. **Uncaught exceptions on worker threads** (`AssetCache::worker`, assets.cpp:73-97, has no `try`): a
   `std::bad_alloc` from `blur_surface`'s vectors or from string building would call `std::terminate`. Not
   provoked. Settle: `ulimit -v` plus a large blurred request.
7. **Text cache thrash.** The cache holds 600 entries and every `Text` needs two (the measure and the paint
   width differ, text.cpp:195 vs :206); `measure` rasterises every text of a layer, visible or not. A page with
   more than about 300 text nodes would re-rasterise on every layout. Bounded growth is confirmed (20,000
   distinct strings → 600 entries), the thrash is not measured, and I found no such page.
8. **Very long strings.** A 100,000-character wrapped text took 16.7 s in the ASan probe (1,000: 4 ms; 10,000:
   182 ms). I found no input path that feeds such text to a multi-line `Text`; NWS alert text is shown ellipsized
   (12.8 ms for 100,000 characters).
9. **A `Text` with both width and height fixed never paints**: `engine_` is only set in `measure()`
   (text.cpp:182), and `measure_node` skips `measure()` when both sizes are known (node.cpp:185). By reading; I
   found no such node in the screens.
10. **Canvas shape caches** (`corner_`, `ring_`, `shadow_`) are never cleared, also not on a resolution change.
    Keys are quantised integers (radius ≤ 256, blur ≤ 64), so the set is bounded and small in practice; growth
    over weeks was not measured.
11. **Alpine CI status.** By local reproduction the `alpine-musl` job cannot compile (ENG-10); I did not check
    the project's CI history.

## 5. Checked and found sound (so nobody has to redo it)

- **LRU accounting**: `bytes` is `(size_t) w * h * 4` with the cast first (no overflow); probe with a 1 MiB
  budget: handles dropped → `max bytes 1024 KiB, final 1024 KiB in 4 entries`; 40 handles held →
  `bytes 9610 KiB in 40 entries` (entries in use are never evicted — by design the budget bounds only
  unreferenced textures; every `Image` node of a live layer pins its texture, on screen or not); after release
  `720 KiB in 3 entries`; `busy()` false afterwards. Textures are created on the UI thread only (`pump()`);
  they are destroyed where the last handle dies, which was the UI thread in every case I could construct
  (a worker drops its handle right after queuing the decoded surface, before a texture exists).
- **Shutdown while decoding**: 300 create/request/destroy cycles and 3 rounds of destroying the cache with
  decodes in flight under ASan: no report; the destructor waits for the running decodes (0.4 s).
- **Blur**: 486 size/sigma combinations incl. images smaller than the kernel: no ASan report; UBSan signed
  overflow inside the template only at sigma 1e6 (`fast_gaussian_blur_template.h:286, 292`), far outside what
  the engine passes.
- **Layout math**: 42,444 nodes in random trees (zero sizes, empty containers, nested scrollers, percent of
  unbounded parents, aspect, min/max): every frame finite. Divisions are guarded (`aspect > 0`, `grow_total > 0`,
  `shrinkable > 0`, `items.size() > 1`).
- **Focus**: empty and single-item scopes return null without touching anything; `Focus::current`, the scope and
  `Node::remembered` are cleared in `~Node`; `Scroller::last_focus_` is only compared, never dereferenced.
- **Text**: 8,955 random byte strings (45 unrenderable → null, no crash); truncation never splits a UTF-8
  sequence (text.cpp:58 backs up to a lead byte); the cache hands out `shared_ptr`s, so eviction or
  `text_.clear()` cannot free a texture that is being drawn.
- **Units**: scale 2.0 at 4K, 0.7333 at 720p, 0.6 at 480p; overscan and UI scale clamped; the tests cover this.

## 6. Test review

65 test cases, 551 assertions in one binary (`foyer_tests`), about 0.5 s. They are honest unit tests of pure
functions and of the layout/focus core; almost nothing in them can catch a lifetime bug, which is where the
defects are.

### tests/test_engine.cpp (17 cases)
- **Cannot fail / does not test what it says**: line 332, the only clipping assertion (ENG-23b). Line 394
  `AssetCache::blur_surface(s, 4.f);` has no assertion at all (only "does not crash"). Line 398 checks the height
  of a cover decode but not the width, so the crop is untested. The case is named "decode svg and png…" but
  decodes no PNG: the raster path (assets.cpp:243-255, where ENG-11 and ENG-13 live) is only reached with
  `/nonexistent.png`.
- **Weak**: line 418 `CHECK(cache.bytes() <= 64 * 1024 + 200 * 200 * 4)` allows 3.4 times the budget; it would
  catch "no eviction at all" (371,840 bytes) and nothing subtler.
- **Machine / timing dependent**: `Headless` asks for `offscreen,dummy` (line 25); with the default (offscreen)
  driver Mesa is loaded, which makes ASan/LSan and TSan runs fail on noise that is not Foyer's — set
  `SDL_VIDEO_DRIVER=dummy` in `add_test(... ENVIRONMENT)` so `ctest` and CI agree. `Headless` never checks
  `ren` (a failed renderer is a null dereference in the first test, not a message). Line 407 gives a decode 1 s
  and line 414 400 ms on a wall clock. Lines 466-477 read pixels as B,G,R,A without checking the surface format.
  Fixed path `/tmp/foyer_test.svg` (line 383): two runs at the same time collide.
- **Not covered at all**: `Text`/`TextCache`/`FontCache` (no test creates a text node), `Image`, `Canvas`
  (9-slice, clip, transform), `Engine::pop` with animation or reduce-motion, `rebuild_all`/`configure` with
  layers, `update()` while layers change, dispatch re-entrancy, failed assets, more than one worker.

### tests/test_core.cpp (21 cases)
- Solid table tests for the key maps, the air-mouse state machine and the `foyer-ctl` output parsers.
- **Machine / timing dependent**: "spawn and reap a short process" and "spawn and kill a long process" need
  `true` and `sleep` in PATH and use sleeps as synchronisation (`usleep(200000); // let the child call setsid()`,
  line 174; 1 s / 2 s polling limits) — they can fail on a loaded builder and leave a `sleep 30` behind.
- Fixed names `/tmp/bl_test_*` (line 21); the suite leaves `/tmp/bl_test_config.ini.bak` and
  `/tmp/bl_test_layout.xml.bak` behind after every run (seen in the sandbox's /tmp).
- Includes `airmouse.hpp`/`uinput_proxy.hpp` unconditionally: does not link without libevdev (ENG-15).
- `CHECK(m.dp(30) > 15.f)` (line 410) is the only assertion about the 480p scale and is loose.

### tests/test_model.cpp (8 cases)
- **Order dependence** through `FOYER_ISOLATED` and the static `Paths` (ENG-23a): the only test failure I
  could produce (6 of 15 random orders; alone with `FOYER_DATA_DIR` set).
- "shipped data files parse" is the valuable one: it pins the shipped layout (3 tabs), apps (5) and themes (3)
  against the loaders. It compiles the absolute source path into the binary (`FOYER_SOURCE_DIR`), so the binary
  only works next to its source tree. It does not check that the fonts and icons the shipped files name exist
  (I checked by hand: they do).
- `rand()` unseeded in `TmpDir` (line 16): names repeat between runs, uniqueness comes from the pid only.

### tests/test_weather.cpp (19 cases)
- **Cannot fail**: line 181 `CHECK(s.fetched > 0);` (`fetched` is `time(nullptr)`).
- **Does not test what it says**: lines 304-311, "defaults when the section is missing", saves a default
  `Settings` (which writes a `[weather]` section) and loads it back — a round trip, not a missing section.
- Fixed path `/tmp/bl_test_weather_settings.toml` (line 285).
- No test touches `WeatherService` (refresh, `in_flight_`, the generation counter, the cache file) or the widget.
- No dependence on network, time zone or locale found; the URL tests compare fixed strings.

### Ranked list: important behaviour with no test at all

1. **Layer and node lifetime under callbacks**: activate → `pop()` → callback continues (with and without
   reduce-motion); `on_adjust`/`on_activate` that rebuilds its own page; `tick()` that pops. One ASan test per
   pattern would have caught ENG-3, 4, 5. (An ASan CI job is the precondition; there is none.)
2. **Screens over their pointers**: build the real `Shell`, switch tabs, change the weather generation, tick
   (ENG-1); push a page, rebuild the shell, pop (ENG-7); Back and check `Focus::current()` (ENG-8). The
   `--keys`/`--screenshot` mode makes such tests cheap; none exists in foyer's own suite.
3. **Job callbacks after the page is gone** (ENG-2): a `JobQueue` with a fake slow command and a popped page.
4. **Font fallback** (ENG-6): `Tokens.font = "nope.ttf"`, measure one text, `set_tokens` again.
5. **Text**: measure vs paint width at the scales 0.7333 / 0.8333 / 1.1 (ENG-9), ellipsis at the limits
   (ENG-18), wrap with `max_lines`, invalid UTF-8.
6. **Raster decode**: a PNG with alpha scaled down, pixel check (ENG-11); cover of extreme aspect ratios with a
   memory bound (ENG-13); a file that appears after a failed request (ENG-12).
7. **Scroller**: offset per frame after a focus move with a layout pass in between (ENG-16); clamp when the
   content shrinks.
8. **`Image`**: `set_path` during a pending resize (ENG-17); fade-in; failed handle.
9. **Mode change** (`Engine::configure`) with layers open: focus kept by id, dying layers, caches dropped.
10. **Settings strings**: a test that every UI string is valid UTF-8 would have caught ENG-10; so does `-Werror`.

## 7. Build and CI notes (no separate finding)

- Flags: own targets get `-Wall -Wextra` (plus `-Wpedantic -Werror` with `FOYER_WERROR`); no hardening flags are
  set by the project (`_FORTIFY_SOURCE`, stack protector, `-D_GLIBCXX_ASSERTIONS`, full RELRO are left to the
  distro's defaults; the portable build gets Debian's compiler defaults only). For a root process that parses
  image and font files, `-D_GLIBCXX_ASSERTIONS -D_FORTIFY_SOURCE=2 -fstack-protector-strong` in the Release
  flags is cheap.
- Debug vs Release: `DEBUG` is defined in Debug builds (`CMakeLists.txt:9`) but no own source tests it, and
  there is no `assert` in Foyer's code — nothing is compiled out in Release. Without `CMAKE_BUILD_TYPE` the
  build is unoptimised (`-std=gnu++23 -Wall -Wextra` only); all packaging paths pass `Release`.
- CI (`.github/workflows/ci.yml`): two jobs on push to main and on pull requests — Alpine 3.24 (system SDL3,
  SDL3_image built from a downloaded tarball, `FOYER_WERROR=ON`) and Debian bookworm (`FOYER_BUNDLE_SDL=ON`);
  both build Release and run `SDL_VIDEO_DRIVER=dummy ./build/tests/foyer_tests` directly (not `ctest`), so the
  tests do run when the build succeeds. No sanitizer job, no `FOYER_CEC`/`FOYER_EVDEV=OFF` job, no run of the
  launcher itself (`--screenshot` would do).
- Versions: `project(VERSION 3.0.0)` → `lconfig.h` → "Foyer 3.0.0 ready" in the log; the snapshot is 14 commits
  past the v3.0.0 tag and the binary cannot tell (no git describe in the version); the APKBUILD says
  `pkgver=3.0.0 pkgrel=16`. Nothing disagrees, but a log from the box does not identify the build.
- Installed files: `bin/foyer` and `data/` → `share/foyer` (src/CMakeLists.txt:61-62), which matches the search
  paths in `src/core/model.cpp:109-123` and `src/render/util.cpp:177-187`.
- Stale files from the upstream project, referenced by no CMake file: `vcpkg.json` (lists `getopt`),
  `config/vcpkg.cmake` (would clone vcpkg's HEAD, unpinned, into the build directory), `config/config.ini.in`,
  `config/layout.xml.in`, `config/big-launcher.manifest.in`; unused macros in `config/config.h.in`
  (`SYSTEM_FONTS_DIR`, `SYSTEM_SOUNDS_DIR`, `SIDEBAR_FONT`, `LOG_FILENAME`, `LAYOUT_FILENAME`, `CONFIG_FILENAME`,
  `PROJECT_NAME`).
- `../aports/foyer/APKBUILD:12` has `checkdepends="font-dejavu"`; no test opens a font.

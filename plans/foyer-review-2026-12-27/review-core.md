# Foyer code review — area "core"

Snapshot: `.cache/foyer-review/snap/foyer-os` (foyer at git 31fcdd5 = v3.0.0-14), read-only.
Reviewed: `src/main.cpp`, `src/core/`, `src/platform/`, `src/jobs/` and their tests. Date: 2026-12-27.
All paths below are relative to `foyer/` unless they start with `session/`, `aports/` or `scripts/`.
Scratch directory (probes, logs, sanitizer output): `~/.hermes/cache/scratch/foyer-review-core` (called `$S`).

Seventeen findings: 1 critical, 4 high, 5 medium, 7 low. The core of each was reproduced with a
probe or a sanitizer run, except CORE-15 and CORE-16, which rest on reading. Where a part of a
finding rests on reading only (in CORE-7, 8, 9, 10, 11 and 14), the entry says which part.

| ID | Severity | Where | Title |
|---|---|---|---|
| CORE-1 | critical | src/screens/settings.cpp (callbacks), src/jobs/job_queue.cpp:167-177 | Job callbacks run on settings pages that were already destroyed (heap use-after-free on Back) |
| CORE-2 | high | src/jobs/job_queue.cpp:95-108; src/core/config.cpp:145 | `back()`/`front()` on an empty string: a reply line starting with NUL aborts the launcher (Alpine build) or reads out of bounds |
| CORE-3 | high | src/core/weather.cpp:204-210 | `parse_forecast` dereferences null for daily arrays that do not line up: crash from a network reply |
| CORE-4 | high | src/core/app.cpp:568-572 | Quick-panel command line built without quoting the app title: no quick panel for a title with `'`, words of the title run as commands |
| CORE-5 | high | src/core/model.cpp:82-101 | `write_file_atomic` reports success for a failed write and replaces the good file (and its .bak) with an empty one |
| CORE-6 | medium | src/jobs/job_queue.cpp:43-52, 62-76, 175 | JobQueue containers are accessed under two different mutexes or none: data races, lost wake-ups |
| CORE-7 | medium | src/jobs/job_queue.cpp:10-30, 58-84; src/core/app.cpp:269, 503-505, 957 | One worker, no time limit, `stop()` runs the whole queue: power-off, volume and exit wait behind any slow command |
| CORE-8 | medium | src/core/model.cpp:563-569; src/screens/settings.cpp:874-876 | Theme inheritance cycle: unbounded recursion, and the theme is saved before it is applied, so the crash repeats at every start |
| CORE-9 | medium | src/core/weather.cpp:216, 403-437 | A successful forecast wipes the stored alerts; when the NWS request then fails they are gone |
| CORE-10 | medium | src/core/model.cpp:41-50, 462-474; src/screens/editor.cpp:66, 84-86 | Ids made with `slug()` are not unique: "Add app" replaces an existing app file, tabs share an id |
| CORE-11 | low | src/core/weather.cpp:388-393; src/core/app.cpp:619-633, 958 | Weather refresh requests are dropped or postponed for 30 minutes (in flight, failed fetch, suspend); expired alerts stay |
| CORE-12 | low | src/core/model.cpp:420, 451-456, 472 | apps.d: `hidden = true` alone is ignored; the `id` key is used as a file name |
| CORE-13 | low | src/platform/process.cpp:61-75; src/core/app.cpp:655 | `Process::release()` forgets a child that is still running: zombies |
| CORE-14 | low | src/core/app.cpp:820-821 | A hotkey with an unknown key name fires on every key SDL cannot map |
| CORE-15 | low | src/core/model.cpp:223, 277-281; src/core/app.cpp:959-960 | `idle_seconds` is not clamped: 0 makes the dimmer swallow key presses |
| CORE-16 | low | src/core/app.cpp:848-850 | Gamepads are opened on every connect and never closed |
| CORE-17 | low | src/jobs/job_queue.cpp:95-130; src/core/weather.cpp:43-46; src/external/json.hpp:30-36 | No size limit on a network reply; the JSON reader needs about 88 bytes of memory per input byte |

---

## 1. What was read

Read line by line (lines per `wc -l`), all of them a second time while writing this report:

| File | Lines | File | Lines |
|---|---|---|---|
| src/main.cpp | 90 | src/platform/process.cpp | 165 |
| src/core/app.cpp | 981 | src/platform/process.hpp | 41 |
| src/core/app.hpp | 169 | src/platform/sysctl.cpp | 232 |
| src/core/config.cpp | 320 | src/platform/sysctl.hpp | 74 |
| src/core/config.hpp | 82 | src/platform/power.cpp | 20 |
| src/core/model.cpp | 712 | src/platform/power.hpp | 14 |
| src/core/model.hpp | 164 | src/jobs/job_queue.cpp | 194 |
| src/core/layout_model.cpp | 158 | src/jobs/job_queue.hpp | 74 |
| src/core/layout_model.hpp | 42 | tests/test_core.cpp | 513 |
| src/core/weather.cpp | 462 | tests/test_model.cpp | 254 |
| src/core/weather.hpp | 127 | tests/test_weather.cpp | 323 |

Also line by line: `src/external/json.hpp` (288 lines). It sits in `external/` but is Foyer's own
JSON reader and the parser of all network input of this area.

Read as context, in parts: `src/render/logger.hpp`, `src/render/basic_lazy_file_sink.hpp`,
`src/render/util.cpp` (the functions this area calls), `src/screens/settings.cpp` (every
`jobs().run` call site, the pages named in CORE-1, the weather and appearance pages),
`src/screens/settings.hpp`, `quick_panel.cpp`, `editor.cpp`, `shell.cpp` (the lines quoted below),
`src/ui/engine/engine.cpp` (push, pop, dispatch, update), `session/bin/foyer-ctl` (power, sys,
wifi, bt, audio sections and every use of a timeout or a background job), `session/bin/foyer-app`
(exit-status handling), `session/session.sh`, `session/backend_openrc.sh`,
`session/backend_systemd.sh`, `aports/foyer/APKBUILD`, `scripts/alpine.lock`, `data/settings.toml`,
`data/themes/*/theme.toml` (heads), SDL 3.4 `src/timer/unix/SDL_systimer.c` and Alpine abuild's
`default.conf` (both fetched from their public repositories).

Not read or not done:
- The rest of `src/input`, `src/render`, `src/ui`, `src/screens` (other reviewers), `toml.hpp`,
  `ini.c`, `nanosvg*.h`, `tests/test_engine.cpp`; `foyer-ctl` was not read in full (1172 lines).
- Nothing was run on the TV box, under gamescope or X11, or with real `foyer-ctl`/`foyer-app`. The
  `foyer` binary itself was not started; two probes (p11, p12) link the application objects and build `App`
  the way `--screenshot` does (software renderer, no input devices, empty config directory under
  `$S`, `FOYER_DATA_DIR` = the snapshot's data directory, no `foyer-ctl` on `PATH`).
- No network request was made by any probe (the weather probes use fixed sample text; the one that
  goes through `WeatherService::refresh` runs with an empty `PATH`, so `curl` is not found).

## 2. Checks run and results

| Check | Result |
|---|---|
| Configure + build as the brief says (Debug, `-fsanitize=address,undefined -fno-omit-frame-pointer`), GCC 16.2.1 | 58 of 58 targets, exit 0. **4 warnings**, all "hex escape sequence out of range" at `src/screens/settings.cpp:1172:15`, `1173:15`, `1289:38`, `1289:67`: in `"Fahrenheit (\xC2\xB0F, mph)"` and `"Celsius (\xC2\xB0C, km/h)"` the escapes `\xB0F` and `\xB0C` take the letter as a third hex digit, so the two unit labels are not the text they were meant to be. Other reviewer's file; reported here because the count was asked for. |
| `ctest` | 1/1 passed (0.50 s) |
| `foyer_tests` directly, `ASAN_OPTIONS=detect_leaks=1` | 65 test cases, 551 assertions, 0 failed; no ASan, UBSan or LSan output |
| `foyer_tests` started in the source root: whole suite / only `legacy import*` / `--order-by=rand` seeds 1-3 | 65 passed / **1 failed** / seeds 1 and 3: **1 failed**, seed 2: 65 passed. Started in the build directory, the same runs all pass (see test gaps) |
| ThreadSanitizer on `job_queue.cpp` (probe p2, three submit patterns) | data races at `job_queue.cpp:51`, `:67`, `:68`, `:175` (CORE-6) |
| Stall probe p8 (6000 chained jobs, no sanitizer) | 82 times a submitted job stayed in `queue_` with the worker asleep (CORE-6) |
| ASan probes: p1 (forecast), p10 (job reader), p11 (page callbacks), p3 (theme cycle) | SEGV in `parse_forecast` (CORE-3), heap-buffer-overflow at `job_queue.cpp:108` (CORE-2), heap-use-after-free on five settings pages (CORE-1), stack-overflow in `load_theme` (CORE-8) |
| Build with `-Os -D_GLIBCXX_ASSERTIONS=1` (flags of the Alpine package), probe p6 | abort in `std::string::back()` and `front()` (CORE-2) |
| Fuzz probe: 2.5 million mutated inputs to `parse_forecast`, `parse_geocode`, `parse_nws_alerts`, `snapshot_from_cache`, `parse_net_status`, `parse_display_report`, `parse_sys_stats` and the `fmt_*` helpers, ASan + UBSan (+ float-cast-overflow), with the three null checks of CORE-3 added in a scratch copy of weather.cpp | no ASan report. UBSan: signed overflow at `sysctl.cpp:125` (`a.w * a.h`), float-to-integer overflow at `sysctl.cpp:219` (see "Unconfirmed") |
| Mutation run: 10 single-expression mutants of the area, each built and run against the unchanged test suite | 9 of 10 mutants pass all 65 tests; the control mutant is caught (see test gaps) |

The test suite writes to fixed names in `/tmp` and leaves two files behind (test gaps); I removed
the two my runs left (`/tmp/bl_test_config.ini.bak`, `/tmp/bl_test_layout.xml.bak`).

---

## 3. Findings

### CORE-1 — critical — Job callbacks run on settings pages that were already destroyed

**Where:** `src/screens/settings.cpp:160, 165, 185, 193, 204, 297, 309, 317, 385, 409, 421, 434, 459, 489, 503, 523, 528, 540, 545, 561, 587, 596` (22 callbacks that capture the page's `this`); `src/jobs/job_queue.cpp:167-177` (delivery). The call sites are in the screens reviewer's file; the defect is the lifetime rule of the JobQueue, which this area owns.

**What goes wrong.** `JobQueue` calls `on_done` on the main thread whenever a job ends. It knows
nothing about who asked and has no way to cancel. The Audio, Display, Network, Bluetooth and
System pages hand it lambdas that capture `this`. A page is destroyed when the user presses Back:
`Engine::pop` moves it to `dying_` and `Engine::update` frees it when the closing animation is over
(at once with reduced motion). A result that arrives after that runs the lambda on freed memory:
it reads member pointers of the freed page and calls `clear_children()` and adds rows on nodes that
were freed with it.

**Conditions.** Back is pressed before the page's job has been delivered. That is ordinary use:
- Network → "Scan for networks": `foyer-ctl wifi scan` sleeps 2 s; "connect" polls for up to 20 s.
- Bluetooth → "Scan": 10 s (the page's own toast says "Searching for 10 seconds…"); pairing 20 s and more.
- Any of the five pages while the queue is busy: there is one worker (CORE-7), so the page's first
  job waits behind whatever runs, for example up to 12 s behind a weather fetch on a box without internet.

The strings these callbacks handle are the untrusted ones (SSIDs, Bluetooth device names).
Without a sanitizer the likely result is a double free of the page's child nodes, so a crash; it is
memory corruption in a root process either way.

**Evidence.**
```cpp
// src/screens/settings.cpp
596|        app_.jobs().run(ctl("sys", "info"), [this](const JobResult &r) {
597|            info_->clear_children();

489|        app_.jobs().run(ctl("wifi", "scan"), [this](const JobResult &r) {
490|            nets_->clear_children();

527|            app_.toast("Searching for 10 seconds\xE2\x80\xA6 put your device in pairing mode");
528|            app_.jobs().run(ctl("bt", "scan"), [this](const JobResult &r) { list(r.output); });

// src/jobs/job_queue.cpp
171|            std::unique_lock lock(job->mutex);
172|            result = job->result;
173|            on_done = job->on_done;
174|        }
175|        jobs_.erase(id);
176|        if (on_done)
177|            on_done(result);

// src/ui/engine/engine.cpp
282|        for (auto it = dying_.begin(); it != dying_.end();) {
283|            bool alive = (*it)->enter.step(dt, 300.f);
284|            tick_node(*(*it)->root, dt);
285|            if (!alive || (*it)->enter.get() < 0.02f) it = dying_.erase(it);
```
The hazard is known in the code base: `StatsPage`, `WeatherPage` and `QuickPanel` guard their
callbacks, and `src/screens/settings.hpp:108-110` says why: "Job callbacks hold a weak_ptr to this:
a sample that finishes after the page was popped (Back mid-sample) is dropped, not run on a freed
page." The other pages do not.

**Confirmed by:** sanitizer run. Probe `p11_uaf.cpp` builds the real `App` headless, queues
`sleep 1`, opens a page with `app.execute(":system")` (and `:bluetooth`, `:audio`, `:network`,
`:display`), presses Back and delivers the job results. ASan each time:
```
ERROR: AddressSanitizer: heap-use-after-free ... READ of size 8
    #0 operator() foyer/src/screens/settings.cpp:597
    #5 Foyer::JobQueue::handle_event(SDL_Event const&) foyer/src/jobs/job_queue.cpp:177
freed by thread T0 here: ... Foyer::ui::Engine::pop(bool) foyer/src/ui/engine/engine.cpp:123
```
Reports at `settings.cpp:597` (System), `:542` (Bluetooth), `:186` (Audio), `:461` (Network),
`:299` (Display). A second variant sends the real Back action (`Engine::dispatch(Action::Back)`),
runs 60 frames and then delivers: same report, freed in `Engine::update` (`engine.cpp:285`).
Controls with the same probe: Stats (guarded), Power and Appearance pages give no report.

**Fix.** Put the owner into the queue's interface so that a call site cannot forget it:
```cpp
// job_queue.hpp
uint32_t run(const std::string &command, std::weak_ptr<void> owner,
             std::function<void(const JobResult&)> on_done);
// job_queue.cpp, handle_event(), before calling on_done
if (job->has_owner && job->owner.expired()) return true;   // owner is gone: drop the result
```
Give the `Page` base class the token (`std::shared_ptr<bool> alive_`) and a helper
`job(cmd, cb)` that passes it, and change the 22 call sites to use it. A `cancel(id)` that also
ends the child process is the complete form (it also helps CORE-7).

**Confidence:** high.

---

### CORE-2 — high — `back()`/`front()` on an empty string in the job reader and in the legacy config parser

**Where:** `src/jobs/job_queue.cpp:95-108`; second site `src/core/config.cpp:144-145`.

**What goes wrong.** The reader takes the child's output with `fgets` and appends it as a C
string. A chunk that begins with a NUL byte appends nothing, so at the start of a line `line` is
empty and `line.back()` is called on an empty string.
```cpp
 95|        while (fgets(buf, sizeof(buf), fp)) {
 96|            line += buf;
 97|            if (line.size() >= sizeof(buf)) {
...
108|            else if (line.back() == '\n') {
```
- **Alpine package:** abuild's default `CXXFLAGS` carry `-D_GLIBCXX_ASSERTIONS=1`
  (`default.conf` in abuild's repository, current master; the build is pinned to Alpine v3.24,
  whose copy I did not look at), and `aports/foyer/APKBUILD` calls cmake without flags of its own.
  The assertion in `back()` fails and the process aborts: black screen, the session is started
  again, the weather fetch runs again at start. As long as the reply stays the same, that repeats.
- **Builds without the assertions:** a read one byte in front of the string's buffer.

The input is the output of any job. The ones that come from the network are the three `curl`
fetches (forecast, alerts, place search): a reply body with a line that starts with a NUL byte is
enough. (`foyer-ctl wifi scan` passes on what `wpa_cli` prints, which as far as I know escapes such
bytes; not tested.) A NUL in the middle of a line silently drops the rest of that line, including
its newline.

**Confirmed by:** sanitizer runs with a job that prints one ordinary line and then a line starting
with NUL (`printf` only, probe `p10_back.cpp`).
- ASan, `-O1`, no assertions: `heap-buffer-overflow ... READ of size 1 ... #0 Foyer::JobQueue::execute ... job_queue.cpp:108 ... is located 1 bytes before 61-byte region`.
- Debug build of the brief (GCC 16 turns the assertions on at `-O0`) and a build with
  `-Os -D_GLIBCXX_ASSERTIONS=1` (probe `p6_assert.cpp`): `basic_string.h:1476: ... back() ...: Assertion '!empty()' failed.`, exit by SIGABRT.

**Second site.** `config.cpp`:
```cpp
144|            std::string v = value;
145|            if (v.front() == '#') {
```
A line `Hotkey1=` with nothing after it in a legacy `config.ini` aborts the same way
(`basic_string.h:1452: ... front() ...: Assertion '!empty()' failed.`, probe p6). `import_legacy`
wraps the parse in `try`/`catch`, which does not catch an abort, and the import is tried again at
every start until `layout.toml` exists. The file is semi-trusted and the shipped ones carry
`Hotkey1=#1B;:quit`, so this needs a hand-edited legacy file.

**Fix.** Read with lengths instead of C strings (`getline(&ptr, &cap, fp)` or `fread` and a split
at `'\n'`), and test before `back()`:
```cpp
ssize_t n;
while ((n = getline(&buf, &cap, fp)) > 0) {
    std::string_view chunk(buf, (size_t) n);          // keeps NUL bytes, or reject the output here
    bool eol = chunk.back() == '\n';
    ...
}
```
`config.cpp:145`: `if (!v.empty() && v.front() == '#')`.

**Confidence:** high.

---

### CORE-3 — high — `parse_forecast` dereferences null for daily arrays that do not line up

**Where:** `src/core/weather.cpp:204-210`.

**What goes wrong.** The loop runs over `daily.time` and indexes the three other arrays with the
same `i`. `json::Value::at()` returns null for an index past the end and for a value that is not an
array; the result is used unchecked.
```cpp
204|            for (size_t i = 0; i < dt->size() && s.days.size() < 7; ++i) {
205|                WeatherDay day;
206|                day.date = dt->at(i)->as_string();
207|                if (day.date.size() < 10) continue;
208|                if (dc) day.code = dc->at(i)->as_int();
209|                if (dmax) day.max = dmax->at(i)->as_number_or_string();
210|                if (dmin) day.min = dmin->at(i)->as_number_or_string();
```
A reply in which `weather_code`, `temperature_2m_max` or `temperature_2m_min` is shorter than
`time`, is `null`, or is not an array kills the launcher with SIGSEGV. The fetch runs at every
start and every 30 minutes, so a reply of that shape means a restart loop. The input is the body
of the Open-Meteo reply, which the brief counts as untrusted.

**Confirmed by:** sanitizer run, probe `p1_forecast.cpp`, one case per process. Control
(well-formed) returns 1 with one day. The four malformed cases:
```
weather.cpp:208:53: runtime error: member call on null pointer of type 'const struct Value'
ERROR: AddressSanitizer: SEGV on unknown address 0x000000000000
SUMMARY: AddressSanitizer: SEGV .../external/json.hpp:63 in Foyer::json::Value::as_int(int) const
```
(`weather_code` shorter than `time`; `weather_code` a number), and the same at `weather.cpp:209`
(`temperature_2m_max` is `null`) and `weather.cpp:210` (`temperature_2m_min` shorter), both via
`json.hpp:68`.

**Fix.**
```cpp
auto elem = [i](const json::Value *arr) { return arr ? arr->at(i) : nullptr; };
if (const json::Value *v = elem(dc))   day.code = v->as_int();
if (const json::Value *v = elem(dmax)) day.max  = v->as_number_or_string();
if (const json::Value *v = elem(dmin)) day.min  = v->as_number_or_string();
```
With the same checks in a scratch copy of the file, the fuzz run (2.5 million mutated inputs over
seven parsers, about 360,000 of them forecast replies) gave no report in `weather.cpp`.

**Confidence:** high.

---

### CORE-4 — high — Quick-panel command line built without quoting the app title

**Where:** `src/core/app.cpp:568-572`.

**What goes wrong.** The overlay instance is started through `/bin/sh -c` with a string that puts
the app's title, the executable path and the config directory between single quotes without
escaping a single quote inside them:
```cpp
568|    std::string exe = (fs::path(executable_dir()) / "foyer").string();
569|    std::string cmd = "FOYER_APP_PID=" + std::to_string(app_proc_.pid()) +
570|                      " FOYER_APP_TITLE='" + app_title_ + "' '" + exe + "' --overlay -c '" + Paths::config_dir() + "'";
571|    Foyer::logger::info("Opening quick panel overlay over '{}'", app_title_);
572|    overlay_proc_ = Process::spawn(cmd);
```
`app_title_` is the app's title, or the whole command when a tile has no title (`app.cpp:524`).
- A title with one apostrophe ("Baldur's Gate 3") makes the command a syntax error. The overlay
  never starts. The failure is not shown and not written to `foyer.log` (the shell's message goes
  to the launcher's stderr; `poll_app` only reaps the child, `app.cpp:661`). While that app runs,
  Home and Menu do nothing, and "Back to Foyer" lives in that panel: the launcher offers no other
  way out of the app.
- With two quotes, words of the title are run as a command, as root.

Titles come from `apps.d/*.toml`, `layout.toml`, the legacy `layout.xml` import and the app editor.
These are semi-trusted, so this is a defect that needs one more condition to be a security
problem; the functional failure needs only an apostrophe.

**Confirmed by:** compiled probe `p4_process.cpp` (mode `quote`), which builds the string with the
expression of lines 569-570 (`/bin/echo` in place of the foyer binary) and runs it with
`Process::spawn` (output shortened to one line per title):
```
title [Jellyfin]            exit status 0,   output: --overlay -c /etc/foyer
title [Baldur's Gate 3]     exit status 2,   output: /bin/sh: -c: line 1: unexpected EOF while looking for matching `''
title [mpv 'my film.mkv']   exit status 127, output: /bin/sh: line 1: film.mkv: command not found
```

**Fix.** Use the quoting function the file already relies on elsewhere, or no shell at all:
```cpp
std::string cmd = "FOYER_APP_PID=" + std::to_string(app_proc_.pid()) +
                  " FOYER_APP_TITLE=" + shell_quote(app_title_) + " " + shell_quote(exe) +
                  " --overlay -c " + shell_quote(Paths::config_dir());
```
(`shell_quote` exists three times as a file-local function: `model.cpp:52`, `sysctl.cpp:12`,
`weather.cpp:26`; one shared copy would do.) Better: a `Process::spawn` variant that takes an
argument vector and an environment and calls `execv` directly. Also show a toast when the overlay
ends with a non-zero status within a second.

**Confidence:** high.

---

### CORE-5 — high — `write_file_atomic` reports success for a failed write and destroys the file

**Where:** `src/core/model.cpp:82-101`; callers `src/core/app.cpp:450-470` (settings, layout, apps), `src/core/weather.cpp:457-460` (cache).

**What goes wrong.**
```cpp
 89|            std::ofstream f(tmp, std::ios::binary | std::ios::trunc);
 90|            if (!f) { Foyer::logger::error("Cannot write {}", tmp.string()); return false; }
 91|            f << content;
 92|            if (!f.good()) return false;
 93|        }
 94|        if (fs::exists(target, ec)) {
 95|            fs::path bak = target; bak += ".bak";
 96|            fs::copy_file(target, bak, fs::copy_options::overwrite_existing, ec);
 97|        }
 98|        fs::rename(tmp, target, ec);
```
`good()` is tested before the stream is flushed. libstdc++ keeps everything smaller than its
buffer in memory: `basic_filebuf::xsputn` writes directly only when the size reaches
`_M_buf_size - 1`, and the buffer size is `BUFSIZ` (GCC 16 `bits/fstream.tcc:774-777`). That is
8191 bytes with glibc, where the probe below loses a 5000-byte file as well; musl defines `BUFSIZ`
as 1024, which would make it 1023 on the Alpine box (not measured there). The files Foyer writes are
that small: `settings.toml` as Foyer writes it with default values is 720 bytes (827 with a
weather place and one hotkey), the shipped `layout.toml` is 639 bytes, `apps.d` entries and
`weather.cache` are smaller. So the first real `write()` happens in the stream's destructor at
line 93, where a failure cannot be reported. The function then copies the old file to `.bak`
(result ignored), renames the empty temporary file over the target and returns `true`.

When a write fails (full disk, I/O error) while a setting is changed:
- `settings.toml` (or `layout.toml`, an app file) is replaced by an empty or cut-off file;
- "Could not save settings" (`app.cpp:452-453`) is never shown;
- at the next start the empty file parses without error: every setting is back at its default
  (theme, scale, overscan, weather place, air-mouse mapping, hotkeys), with no message;
- `.bak` is rewritten at every save, so the second save (or the first, when the copy fails for the
  same reason) removes the last good copy.

Each Left/Right step on a row such as "Idle time" saves (`settings.cpp:977`). Two smaller points
in the same function: nothing is `fsync`ed before the rename (after a power cut the result depends
on the file system's own safeguards), and the first-run seeding uses a plain `fs::copy_file`
(`app.cpp:371`).

**Confirmed by:** compiled probes with `RLIMIT_FSIZE = 0`, which makes every `write()` to a regular
file fail as a full disk does.
```
p3 (save_settings):  before: save=1/1 settings.toml=741 bytes, .bak=741 bytes
                     write fails: save_settings returned 1; settings.toml=0 bytes, .bak=0 bytes
                     reloaded: weather.place='' latitude=0 theme='default'
p15 (write_file_atomic): 700-byte content : returned 1; file is now 0 bytes (was 700)
                         5000-byte content: returned 1; file is now 0 bytes (was 5000)
```
(glibc here, so 5000 bytes is below the buffer size too.) Mutant M8, which deletes line 92, passes
the whole test suite.

**Fix.** Write through a file descriptor and check every step; keep the old version with a hard
link instead of a copy:
```cpp
int fd = ::open(tmp.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
if (fd < 0) return false;
bool ok = write_all(fd, content) && ::fsync(fd) == 0;
ok = (::close(fd) == 0) && ok;
if (!ok) { ::unlink(tmp.c_str()); return false; }
::unlink(bak.c_str()); (void) ::link(target.c_str(), bak.c_str());   // previous version, no data copied
if (::rename(tmp.c_str(), target.c_str()) != 0) return false;        // then fsync the directory
```
The smallest change that removes the wrong `true`: `f.flush();` before line 92 and
`f.close(); if (f.fail()) return false;` after it.

**Confidence:** high for the mechanism and the measured result. I did not fill a real file system.

---

### CORE-6 — medium — JobQueue containers are accessed under two different mutexes or none

**Where:** `src/jobs/job_queue.cpp:43-52, 62-76, 175`.

**What goes wrong.**
```cpp
// run_stream(), main thread: under jobs_mutex_
 44|        std::unique_lock lock(jobs_mutex_);
...
 50|        jobs_[id] = job;
 51|        queue_.push_back(id);

// worker_loop(): under queue_mutex_
 63|            std::unique_lock lock(queue_mutex_);
 64|            cv_.wait(lock, [&]{ return stop_ || !queue_.empty(); });
...
 67|            id = queue_.front();
 68|            queue_.pop_front();

// handle_event(), main thread: no lock (the worker does jobs_.find() at line 73)
175|        jobs_.erase(id);
```
1. `queue_` is written under one mutex and read under another: a data race on a `std::deque`.
2. Because the push does not hold the mutex the condition variable waits with, a wake-up can be
   lost: the worker has found the queue empty and is about to sleep, the main thread pushes and
   notifies, the worker sleeps. The job then sits in the queue until the next `run()`. In Foyer the
   next one comes within 5 s while the launcher is in front (status refresh), and only with the
   next key press while an app runs (volume keys).
3. `jobs_.erase(id)` runs without `jobs_mutex_` while the worker looks up the next job in the same
   `std::map`. That is undefined behaviour; a lookup that misses means a job that is never run and
   a callback that never comes (for the weather service: `in_flight_` stays set and no fetch
   happens until restart).

**Confirmed by:** ThreadSanitizer, probe `p2_jobq.cpp`: `data race job_queue.cpp:51 in run_stream`
against the reads at `:64`, `:67`, `:68` ("Write ... by main thread (mutexes: write M0)" /
"Previous read ... by thread T1 (mutexes: write M1)"), and `data race job_queue.cpp:175 in
handle_event` against "Previous read ... worker_loop() job_queue.cpp:73". Lost wake-ups measured
without a sanitizer, probe `p8_stall.cpp` (each job submitted when the previous result is
delivered, as chained jobs in Foyer are): `6000 jobs delivered in 35150 ms, 82 stall(s), 82 of
them with the job still sitting in queue_`. The dropped-job case of point 3 was not observed.

**Fix.** One mutex for `jobs_`, `queue_` and `stop_`; push and pop under it; erase under it:
```cpp
{ std::lock_guard lock(m_); id = next_id_++; ...; jobs_[id] = job; queue_.push_back(id); }
cv_.notify_one();
...
{ std::lock_guard lock(m_); jobs_.erase(id); }
```

**Confidence:** high (races and stalls measured); medium for how often the stall shows in real use.

---

### CORE-7 — medium — One worker, no time limit, `stop()` runs the whole queue

**Where:** `src/jobs/job_queue.cpp:10-30, 58-84`; `src/core/app.cpp:269, 503-505, 591-616, 957`.

**What goes wrong.** Every command of the launcher goes through one thread, in order, with
`popen` and no time limit, and `stop()` waits until the queue is empty:
```cpp
// job_queue.cpp
 64|            cv_.wait(lock, [&]{ return stop_ || !queue_.empty(); });
 65|            if (stop_ && queue_.empty())
 66|                break;
 84|    FILE *fp = popen(job->command.c_str(), "r");
// app.cpp
269|    if (jobs_) jobs_->stop();
503|        else if (c == "restart" || c == "reboot") jobs_->run(ctl("power", "reboot"), nullptr);
504|        else if (c == "shutdown" || c == "poweroff") jobs_->run(ctl("power", "shutdown"), nullptr);
957|        if (now - last_status_ > 5000 && !app_fg) refresh_status();
```
- **Everything waits behind the slowest command.** Shut down, Restart, Sleep, the volume keys and
  every settings page wait for the running job: up to 12 s for each weather request on a network
  that does not answer (`curl --max-time 12`, at start and every 30 minutes), 10 s for a Bluetooth
  scan, 20 s and more for pairing or a Wi-Fi connect. The power commands have no callback
  (`nullptr`), so the user gets no sign that anything was accepted, and no message when it fails.
- **A command that never returns stops all of it for good.** `curl` has a time limit, and a search
  of `foyer-ctl` and its two backends for `timeout` finds two `bluetoothctl` calls (the Wi-Fi
  connect loop is bounded by a counter). The other helpers (`wpctl`, `pactl`, `wpa_cli`, `nmcli`,
  `chronyc`, `ntpd`) are called without a limit, and `app.cpp:191-192` itself notes that the audio
  side "can block for a long time (or forever) when the PipeWire graph is unhealthy";
  `be_ntp_sync` falls back to `ntpd -q -n -p pool.ntp.org` where there is no `chronyc`, which as
  far as I know does not return before a server has answered. After that no `foyer-ctl` command
  runs any more, including power-off.
- **Quit waits too.** `~App` calls `stop()`, which runs every queued job first. SDL turns SIGTERM
  into a quit event (probe `p16_sigterm.cpp`: the process is "still running after SIGTERM" and
  receives `SDL_EVENT_QUIT`), so a plain `kill` of the launcher ends in the same wait; with a stuck
  job only SIGKILL ends the process.
- **The backlog has no bound.** `refresh_status()` queues two jobs every 5 s whether or not the
  previous two have run (no in-flight check): they pile up behind a blocked worker and are all run
  later, or all run before exit.

**Confirmed by:** compiled probe `p2_jobq.cpp` (mode `block`): `block: second job ran after 3006 ms`
(behind a `sleep 3`), `block: stop() returned after 4006 ms with 2 queued 'sleep 2' jobs`. The
durations of the real commands are read from `session/bin/foyer-ctl` and
`session/backend_openrc.sh`, not measured.

**Fix.** (1) Start the power commands with `Process::spawn`, not through the queue. (2) A second
lane, or a small pool, so that network fetches never hold up `foyer-ctl`. (3) A time limit per job:
start the child in its own process group (`fork`/`setsid`/`exec` as `Process` does, with a pipe),
`poll` the pipe with a deadline, SIGTERM then SIGKILL the group. (4) `stop()`: drop what is queued,
end the running child, then join. (5) Do not queue a status refresh while the previous one is out.

**Confidence:** high for the mechanism; medium for how often a helper blocks on the box.

---

### CORE-8 — medium — Theme inheritance cycle: unbounded recursion, and the crash repeats at every start

**Where:** `src/core/model.cpp:563-569`; `src/screens/settings.cpp:874-876`.

**What goes wrong.**
```cpp
566|                if (auto parent = (*tp)["meta"]["inherit"].value<std::string>(); parent && *parent != name) {
567|                    Settings plain; plain.accent.clear(); plain.wallpaper.clear();
568|                    k = load_theme(*parent, bp, plain, nullptr, rep);
```
Only a theme that inherits from itself is caught. `a` → `b` → `a` recurses until the stack is gone.
A cycle is easy to make with the shipped themes, because the user's directory is searched first:
a `/etc/foyer/themes/default/theme.toml` with `inherit = "oled"` closes the loop (the packaged
`oled` has `inherit = "default"`), and `default` is the theme every box starts with. The Settings
page invites it: "Drop your own into /etc/foyer/themes/".

The theme picker saves first and applies second:
```cpp
874|                app_.settings().theme = themes[i].name;
875|                app_.save_settings();
876|                app_.apply_appearance();   // rebuilds every layer live
```
so after picking such a theme the launcher crashes, starts again, loads the same theme in the
constructor and crashes again, until `settings.toml` is edited over SSH.

**Confirmed by:** sanitizer run, probe `p3_model.cpp` (mode `cycle`, two themes that name each
other): `ERROR: AddressSanitizer: stack-overflow`, the trace being `load_theme` calling itself
(235 lines of it in the log). The order save/apply is read from the lines above.

**Fix.** Carry the chain of names through the recursion and stop on a repeat or at a small depth,
with a warning in the `LoadReport`:
```cpp
if (std::find(chain.begin(), chain.end(), name) != chain.end() || chain.size() >= 8) {
    if (rep) rep->warnings.push_back("theme '" + name + "': inherit cycle");
    return ui::Tokens{};
}
```
In the picker, apply first and save after.

**Confidence:** high.

---

### CORE-9 — medium — A successful forecast wipes the stored alerts

**Where:** `src/core/weather.cpp:216` and `403-437`.

**What goes wrong.** `parse_forecast` builds a new snapshot and assigns it over the old one, which
empties `alerts`:
```cpp
216|    out = std::move(s);
```
`refresh()` calls it on the live snapshot and then asks NWS:
```cpp
406|        if (res.ok && parse_forecast(res.output, snap_)) {
...
424|        // NWS active alerts (US, or unknown/manual coords: a 400 just means
425|        // "not covered" — keep whatever we had).
...
430|            if (r2.ok && parse_nws_alerts(r2.output, alerts)) {
431|                snap_.alerts = std::move(alerts);
432|                d = true;
433|            } else {
```
When the forecast request succeeds and the NWS request fails (time-out, 5xx), "whatever we had" is
already empty: the alert strip disappears from the home screen and the cache is written without
alerts. The header promises the opposite (`weather.hpp:108`: "Failures keep the previous
snapshot").

**Confirmed by:** compiled probe `p5_weather.cpp` (mode `alerts`): `before the 30-minute refresh:
1 alert(s): Tornado Warning` / `after parse_forecast (ok=1): 0 alert(s), place=''`. The path after
that is read from lines 426-437.

**Fix.** In `refresh()`:
```cpp
auto kept = snap_.alerts;
if (res.ok && parse_forecast(res.output, snap_)) { snap_.alerts = std::move(kept); ... }
```

**Confidence:** high.

---

### CORE-10 — medium — Ids made with `slug()` are not unique

**Where:** `src/core/model.cpp:41-50` (`slug`), `462-474` (`save_app`), `346` (tab id); `src/screens/editor.cpp:66, 84-86`; `src/screens/shell.cpp:249`. The editor lines are in the screens reviewer's file.

**What goes wrong.** `slug()` keeps ASCII letters and digits only and returns `"item"` when nothing
is left. Nothing checks whether an id made that way is already taken.
```cpp
// model.cpp
 45|            if (isalnum((unsigned char) c)) out += (char) tolower((unsigned char) c);
 49|        return out.empty() ? "item" : out;
// editor.cpp
 84|                std::string id = slug(name);
 85|                AppEntry a; a.id = id; a.title = name; a.command = "foyer-app " + id;
 86|                app_.save_app(a);
```
- **"Add app" with a name whose slug exists replaces that app's file.** `save_app` writes
  `<id>.toml` from the fresh entry: title and command only. The existing definition (arguments,
  environment, icon, tile art) is gone, or a packaged app is shadowed by a bare one. One `.bak`
  remains.
- **Every title without ASCII letters or digits gets the id `item`** ("Фильмы", "映画"): the second
  such app replaces the first.
- **Tabs:** `editor.cpp:66` (`t.id = slug(name)`) and `model.cpp:346` give two tabs the same id
  the same way; `shell.cpp:249` then shows the rows of the last tab with that id for both.

**Confirmed by:** compiled probe `p14_ids.cpp`: `slug("Фильмы") = "item"`, `slug("映画") = "item"`,
`slug("jellyfin!") = "jellyfin"`; an `apps.d/jellyfin.toml` with `args`, `icon`, `tile` and `[env]`
is, after the three editor statements with the name "Jellyfin", only
`command = 'foyer-app jellyfin'` / `title = 'Jellyfin'`. The tab case is read, not run.

**Fix.** One function that makes a free id (`slug`, then `-2`, `-3`… while taken; a counter when
the slug is empty), used for apps and tabs; `save_app` gets a "create" form that refuses an
existing id.

**Confidence:** high for apps; medium for the tab display (read only).

---

### CORE-11 — low — Weather refresh requests are dropped or postponed for 30 minutes

**Where:** `src/core/weather.cpp:388-393, 412-415`; `src/core/app.cpp:619-633, 958`.

**What goes wrong.**
```cpp
// weather.cpp
390|    if (in_flight_ || !req.valid()) {
391|        if (on_done) on_done();
392|        return;
// app.cpp
621|    last_weather_ = SDL_GetTicks();
958|        if (now - last_weather_ > 30 * 60 * 1000 && !app_fg) refresh_weather();
```
1. A request that arrives while one is in flight is dropped, its `on_done` is called at once as if
   it were done, and `last_weather_` has already been moved. In Settings → Weather, picking a
   place and then changing the units within the second or two the first fetch takes leaves the
   widget on the first request for 30 minutes.
2. A fetch that fails is only logged. The next try is 30 minutes later. A box that starts before
   its network is up (Wi-Fi) shows the cached snapshot for half an hour.
3. `SDL_GetTicks()` reads `CLOCK_MONOTONIC_RAW` (SDL 3.4 `src/timer/unix/SDL_systimer.c`), which
   stands still in suspend. After a night of sleep the 30 minutes continue where they stopped.
4. Alerts carry `expires`, and nothing compares it with the clock: alerts from the cache are shown
   (`shell.cpp:423-436`) until a later NWS request succeeds.

**Confirmed by:** point 1 by compiled probe `p7_geo.cpp` (mode `drop`): `after refresh(B):
in_flight=1, B's on_done already called 1 time(s)` and no second request afterwards. Points 2 to 4
by reading (the SDL source for point 3).

**Fix.** Keep the latest request and start it when the one in flight ends; after a failure retry
with a short back-off (1, 2, 5 minutes); decide "due" from the wall clock as well
(`time(nullptr) - snapshot.fetched`); leave out alerts whose `expires` has passed.

**Confidence:** high for 1; medium for 2 to 4 (read only).

---

### CORE-12 — low — apps.d: `hidden = true` alone is ignored; the `id` key is used as a file name

**Where:** `src/core/model.cpp:420, 451-456, 472`.

```cpp
420|        get(t, "id", a.id);
...
451|                if (a.command.empty()) {
452|                    if (rep) rep->warnings.push_back(f.string() + ": no command");
453|                    continue;
454|                }
455|                if ((*tp)["hidden"].value_or(false)) { out.erase(a.id); continue; }
...
472|        return write_file_atomic((fs::path(dir) / (a.id + ".toml")).string(),
```
1. An override file that contains only `hidden = true` does not hide the packaged app: the
   "no command" test comes first. The app stays, and the warning goes to the log only. The unit
   test hides this by adding a command it does not need (`tests/test_model.cpp:96`:
   `"hidden = true\ncommand = \"x\"\n"`).
2. `id` from inside the file becomes a file name on save. An app defined in `zz-custom.toml` with
   `id = "kodi"` is saved to `kodi.toml` when edited; at the next load `zz-custom.toml` sorts later
   and wins, so the edit is lost without a message. An id with `../` writes outside `apps.d`.

**Confirmed by:** compiled probe `p3_model.cpp` (mode `appid`):
`hidden=true alone: twitch still listed: 1; warnings: 1 -> .../twitch.toml: no command`;
`edit saved=1; after reload title='Kodi' command='kodi' (source .../zz-custom.toml)`;
`loaded id='../../escaped'` / `save_app returned 1; .../escaped.toml exists: 1`.

**Fix.** Test `hidden` before `command`. Save an edited app back to the file it came from when
that file is in the user's directory; otherwise write `<id>.toml` and refuse ids that contain `/`
or start with `.`.

**Confidence:** high.

---

### CORE-13 — low — `Process::release()` forgets a child that is still running

**Where:** `src/platform/process.cpp:61-75`; `src/core/app.cpp:655`.

```cpp
// process.cpp
 66|    // If we still own a live child, reap it to avoid zombies
 67|    if (pid_ > 0 && !reaped_) {
 68|        int status;
 69|        while (waitpid(pid_, &status, WNOHANG) > 0) {
...
 74|    pid_ = -1;
// app.cpp
655|        if (overlay_proc_.alive()) { overlay_proc_.kill(SIGKILL); overlay_proc_ = Process(); }
```
`WNOHANG` returns 0 for a child that has not ended yet, and the pid is then dropped. Line 655 sends
SIGKILL and drops the object in the same statement, before the signal can have taken effect: each
time an app ends while the quick panel is open, a defunct `foyer --overlay` stays until the
launcher exits. The same holds for any `Process` destroyed while its child runs
(`platform/power.cpp:10-12` does it on purpose, but has no caller).

**Confirmed by:** compiled probe `p4_process.cpp`: `zombie: pid ... state after kill+drop: 'Z'`,
`2 s later: 'Z'`; `dtor: pid ... state 2 s after its Process object went away: 'Z'`.

**Fix.** At line 655 only send the signal; line 661 already reaps the overlay on a later pass.
In `release()`, hand a child that is still running to a small list that the main loop polls.

**Confidence:** high.

---

### CORE-14 — low — A hotkey with an unknown key name fires on every key SDL cannot map

**Where:** `src/core/app.cpp:820-821`.

```cpp
820|            for (auto &hk : settings_.hotkeys)
821|                if (SDL_GetKeyFromName(hk.key.c_str()) == k && !e.key.repeat) { execute(hk.command); return; }
```
`SDL_GetKeyFromName` returns `SDLK_UNKNOWN` (0) for a name it does not know, and 0 is also the
keycode SDL reports for a key it has no mapping for. One mistyped name in `[[hotkeys]]` binds its
command (which may be `:shutdown`) to all such keys. The legacy import can write such an entry by
itself: it stores `SDL_GetKeyName(keycode)` (`model.cpp:624`), which SDL documents as an empty
string for a key without a name (not tested).

**Confirmed by:** compiled probe `p12_hotkey.cpp` (headless `App`): `SDL_GetKeyFromName("F13x") =
0x0`, `SDL_GetKeyFromName("Volume Up") = 0x0`, `SDLK_UNKNOWN = 0x0`; a key-down event with keycode
0 runs the hotkey's command (log line `Unknown command ':probe-hotkey-fired'`, the harmless
command the probe had bound).

**Fix.** Resolve the names once at load, warn and skip those that give `SDLK_UNKNOWN`; at line 821
also require `k != SDLK_UNKNOWN`.

**Confidence:** high for the mechanism. Which buttons of the remote or of a keyboard arrive with
keycode 0 on the box was not measured.

---

### CORE-15 — low — `idle_seconds` is not clamped: 0 makes the dimmer swallow key presses

**Where:** `src/core/model.cpp:223, 277-281`; `src/core/app.cpp:786-787, 959-960`.

`load_settings` clamps `ui_scale`, `overscan`, `volume`, `dim_percent` and `forecast_days`
(lines 277-281), not `idle_seconds` (line 223). The Settings row keeps it between 60 and 3600
(`settings.cpp:975`), so only a hand-edited file or the legacy import (`model.cpp:615`,
`IdleTime=0`) brings 0. Then:
```cpp
959|        if (settings_.screensaver && !app_fg && !screensaver_ &&
960|            now - last_input_ > (Uint64) settings_.screensaver_idle_s * 1000) { screensaver_ = true; ui::invalidate(); }
787|    if (screensaver_) { screensaver_ = false; ui::invalidate(); return; }
```
the dimmer comes back at the next pass of the main loop after a key press: within a frame while
something animates, after at most 250 ms otherwise (`SDL_WaitEventTimeout`, `app.cpp:948`). The
press after that is used up to switch the dimmer off again (`app.cpp:787` returns before the
action is handled), so at a normal pace every second press, or every press, is lost. A negative
value does no harm (the cast makes it a very long time).

**Confirmed by:** reading only.

**Fix.** `s.screensaver_idle_s = std::clamp(s.screensaver_idle_s, 60, 86400);` (or treat 0 and
below as "off").

**Confidence:** medium.

---

### CORE-16 — low — Gamepads are opened on every connect and never closed

**Where:** `src/core/app.cpp:848-850`.

```cpp
848|        case SDL_EVENT_GAMEPAD_ADDED:
849|            SDL_OpenGamepad(e.gdevice.which);
850|            break;
```
There is no `SDL_CloseGamepad` and no `SDL_EVENT_GAMEPAD_REMOVED` case anywhere in `src/`. Each
reconnect of a controller (a wireless pad going to sleep and waking) leaves one more gamepad
object that nothing closes before `SDL_Quit`. Whether SDL also keeps the old device's file
descriptor open until then depends on its joystick driver; I did not measure it.

**Confirmed by:** reading only (a search of `src/` for `GAMEPAD_REMOVED` and `CloseGamepad` finds
nothing).

**Fix.**
```cpp
case SDL_EVENT_GAMEPAD_REMOVED:
    if (SDL_Gamepad *g = SDL_GetGamepadFromID(e.gdevice.which)) SDL_CloseGamepad(g);
    break;
```

**Confidence:** medium.

---

### CORE-17 — low — No size limit on a network reply; the JSON reader needs about 88 bytes per input byte

**Where:** `src/jobs/job_queue.cpp:95-130`; `src/core/weather.cpp:43-46`; `src/external/json.hpp:30-36`.

`curl -fsS --max-time 12` has no `--max-filesize`. The reader appends everything to `job->output`
(lines 100, 111), copies it to `result.output` (line 130) and once more in `handle_event`
(line 172). The JSON reader then makes one `Value` (120 bytes, plus the `shared_ptr` block) per
element. A server that sends a large array for 12 seconds can take the box's memory.

**Confirmed by:** compiled probe `p9_jsonmem.cpp`: `input 2.0 MiB (1048577 elements): parse ok=1,
peak RSS grew by 176 MiB (x88), sizeof(json::Value)=120`; 8 MiB of input: 704 MiB.

**Fix.** `--max-filesize 1048576` on the three fetches; a cap on `job->output` in the reader (end
the child and fail the job beyond it); in the JSON reader refuse documents above a size or a count
of values.

**Confidence:** high for the numbers; the attack needs a hostile or broken server.

---

## 4. Unconfirmed

Things that worried me and that I could not settle, with what would settle each.

1. **Single-threaded log sinks used from several threads.** `app.cpp:39-41` creates
   `basic_lazy_file_sink_st` and `stdout_color_sink_st`; the queue's worker logs through them
   (`job_queue.cpp:134`), as do the sound thread (`app.cpp:196`) and the input threads. I expect a
   torn time stamp or mixed lines at worst. A ThreadSanitizer run of the real application would settle it.
2. **`fs::directory_iterator` in a range-for** (`model.cpp:444`, `483`): the increment throws on a
   read error; nothing catches it before `main`. Needs a directory that fails while being read.
3. **UBSan reports from the fuzz run:** `sysctl.cpp:125` (`a.w * a.h` overflows `int` for modes
   above 46340 × 46340) and `sysctl.cpp:219` (`(long long) secs` for absurd uptimes). I see no way
   for real hardware to make `foyer-ctl` print such values.
4. **`/tmp/foyer` as the fallback for log, state and app-log directories** (`app.cpp:36, 69`;
   `weather.cpp:56`) and **F12 screenshots to `/tmp/foyer-<time>.png`** (`app.cpp:823`): root writes
   to predictable names in a world-writable directory. `session.sh` always exports
   `XDG_STATE_HOME`, and the appliance has no unprivileged users; it would matter on a shared machine.
5. **Exit with a stuck audio backend** (`app.cpp:271-276`): the sound thread is detached and later
   writes members of the destroyed `App`. Only at exit; not reproduced.
6. **`power_sheet_`** (`app.hpp:142`, `app.cpp:577-587`) keeps the address of a sheet that was
   closed with Back; a later layer at the same address makes `open_power_menu()` return early. Not reproduced.
7. **Exit status 137 counts as "we closed it"** (`app.cpp:643`), but I found nothing that sends
   SIGKILL to an app: `close_app` sends SIGTERM only (`app.cpp:544`), as do the quick panel
   (`quick_panel.cpp:70`) and `foyer-ctl sys kill`. An app killed by the kernel for lack of memory
   returns to the launcher without a message, and an app that ignores SIGTERM cannot be closed from
   the launcher. A question for the owner, not a measured defect.
8. **Invalid UTF-8 from the JSON reader.** Raw bytes pass unchecked, and a lone high surrogate is
   encoded as a three-byte surrogate (`json.hpp:195-201`). Place names then come back from
   `settings.toml` changed (probe p7: `Z\xFCrich` → `Z\xC3\xBCrich`), but the file stays valid.
   What the text renderer does with such strings is in the other reviewers' area.
9. **`--max-time 12`** bounds a fetch only if the installed curl applies it to name resolution too.
10. **Raw NUL bytes from `foyer-ctl`** (EDID strings, Bluetooth names) would reach CORE-2. The Wi-Fi
    scan passes on `wpa_cli` output, which as far as I know is escaped; I did not read the other
    producers in full.
11. **Snapshot age and the wall clock.** The age shown in the widget is the wall clock minus the
    time stamp in the cache (`weather.cpp:353-363`, `shell.cpp:409-411`). Probe p5 (mode `cache`):
    a stamp of 1 gives "20814 d ago", a stamp in the future gives "just now". It would show on a
    box whose clock is wrong at start and is set later. A PC such as the EliteDesk normally has a
    battery-backed clock, so I did not pursue it.

## 5. Test gaps

**Behaviour without a test** (mutation run, `$S/mut/results.txt`: each line is one changed
expression; "passes" means all 65 test cases still pass):

| Mutant | Change | Suite |
|---|---|---|
| M1 | `Process::kill` signals the leader's pid, not the group (`process.cpp:157`) | passes |
| M2 | child is not put in its own session (`process.cpp:90`) | passes |
| M3 | death by signal reported as exit status 0 (`process.cpp:145`) | passes |
| M4 | `ctl()` no longer quotes its arguments (`sysctl.cpp:34`) | passes |
| M5 | a `'` inside an app argument is not escaped (`model.cpp:57`) | passes |
| M6 | cache writer keeps `\|`, `=` and newlines (`weather.cpp:71`) | passes |
| M7 | every job reported as successful (`job_queue.cpp:128`) | passes |
| M8 | `write_file_atomic` ignores a failed write (`model.cpp:92`) | passes |
| M9 | no upper bound on forecast days (`weather.cpp:204`) | passes |
| M10 | control: alert sort order reversed | **fails**, as it should |

- No test mentions `JobQueue`, `ctl(`, `write_file_atomic` or `WeatherService` at all: the thread
  hand-over, the quoting of SSIDs and passphrases, the writer of every config file and the
  refresh state machine are untested.
- `Process` tests (`tests/test_core.cpp:159-181`) check exit status 0 and that the leader is gone
  after `kill()`. Nothing checks that the group is signalled or what a signal death reports, which
  is the launcher's central promise about apps.
- `parse_forecast` has no case with daily arrays of different length or type (CORE-3); the cache
  round trip has no string with a separator in it.

**Tests that do not test what they say.**
- **"legacy import: layout.xml + config.ini -> TOML"** (`tests/test_model.cpp:150-192`) depends on
  the directory it is started from and on the test that ran before it. The test binary never sets
  the executable directory, so `executable_dir()` is "." (`src/render/util.cpp:22`). Started in the
  source root, `Paths::data_dirs()` therefore finds the packaged `data/apps.d/jellyfin.toml`, and
  `maybe_import` rightly writes no second copy (`model.cpp:692-697`); line 188 expects one. In file
  order the test passes all the same, because the test before it leaves `FOYER_ISOLATED=1` set
  (`test_model.cpp:120`, not unset there), which hides the data directories. Measured: run alone
  from the source root, which is the directory `aports/foyer/APKBUILD` runs the suite from, it fails with
  `test_model.cpp:188: ERROR: CHECK( fs::exists(cfg / "apps.d/jellyfin.toml") ) is NOT correct!`;
  with `--order-by=rand` from there, seeds 1 and 3 fail the same way and seed 2 passes. Started in
  the build directory it passes alone and in all three orders.
- **"apps.d: override order, args/env quoting, hidden, art resolution"** adds `command = "x"` to
  the hide file (`test_model.cpp:96`), which hides CORE-12.
- **"ini round-trip preserves values"** (`test_core.cpp:28-71`) has no hotkey in it. `Config::write`
  cuts every hotkey command to fit a 16-byte buffer (`config.cpp:271-273`); probe `p13_ini.cpp`:
  `Hotkey1=#4000003A;:settings` is written as `Hotkey1=#4000003A;:sett`. In this snapshot only the
  tests call `Config::write`, `Config::set`/`get` and `LayoutModel::write`; `platform/power.cpp`
  has no caller at all.
- **"layout.xml round-trip"** checks, after the write, two counts and one title.

**Test hygiene.** `tests/test_core.cpp:19-23` builds fixed names `/tmp/bl_test_*`: `TMPDIR` is
ignored, two runs on one machine share the files, and each run leaves
`/tmp/bl_test_config.ini.bak` and `/tmp/bl_test_layout.xml.bak` behind (the writers make a `.bak`
that the tests do not remove).

## 6. Checked and found sound

- **Shell quoting of data:** `ctl()` (`sysctl.cpp:12-36`), app arguments and environment values
  (`model.cpp:52-68`) and the curl URL (`weather.cpp:26-46`) use the single-quote rule correctly;
  group and command are literals at every call site; URL parts are numbers or percent-encoded.
  CORE-4 is the one place that does not use it.
- **`Process::spawn`:** between `fork` and `exec` the child makes system calls only (`setsid`,
  `open`, `dup2`, `execvp` of an absolute path, `_exit`), nothing that allocates or takes a lock;
  own session; the kill-before-`setsid` race is handled (`process.cpp:158-160`); pidfd with a
  `waitpid` fallback; a command that cannot be started gives 127 and a toast.
- **Descriptors:** the input nodes, inotify and the pidfd are close-on-exec. The `popen` pipe and
  the log file are inherited by children; I found no consequence. The background jobs that
  `foyer-ctl` starts send their output to `/dev/null`, so none of them keeps a job's pipe open.
- **JSON reader** (`json.hpp`): bounds, the depth limit of 100, escapes and surrogate pairs read
  correct, and 2.5 million mutated documents gave no memory error.
- **`snapshot_from_cache`, `parse_net_status`, `parse_display_report`, `parse_sys_stats`:** no
  out-of-bounds access found by reading or fuzzing.
- **Locale:** nothing in `src/` calls `setlocale`, so `strtod`/`snprintf` stay in "C" as far as
  Foyer's own code goes.
- **Exceptions:** `logger::critical` throws, `main` catches; `import_legacy` wraps both legacy
  parsers. A TOML syntax error gives defaults and a "Config problem: file:line" toast.
- **Defaults:** `data/settings.toml` agrees with `model.hpp`.

## 7. Scratch artefacts

Under `$S`: `build/` (the sanitizer build), `build.log`, `ctest.log`, `foyer_tests.log`;
`probes/p1_forecast.cpp` … `p16_sigterm.cpp` with their `*.log` files, `probes/build.sh` and
`probes/build_app.py` (how each probe is linked); `mut/run.py`, `mut/results.txt`;
`fuzz/fuzz.cpp`, `fuzz/weather_fixed.cpp` (the scratch copy with the CORE-3 fix), `fuzz/*.log`.

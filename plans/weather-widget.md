# Weather widget on the Foyer home screen

Status: ready for review. All placement/content/location/units decisions
confirmed by the user (2026-12-06); API endpoints verified live.

## Context

We want a weather widget on the Foyer home screen of foyer-os, configurable
from the GUI (location, units, on/off). It must use a **free weather API with
no signup friction** (the appliance has no account system, and asking the user
to register for an API key on a TV with an on-screen keyboard is hostile).

## API choice: Open-Meteo (no API key, no signup)

Verified live 2026-12-06 (note: variables are `temperature_2m` — 2 **metres**
up, not "2d"):

- Forecast (exact call that works):
  `https://api.open-meteo.com/v1/forecast?latitude=52.01&longitude=4.36&current=temperature_2m,apparent_temperature,weather_code,relative_humidity_2m,wind_speed_10m&daily=weather_code,temperature_2m_max,temperature_2m_min&forecast_days=3&timezone=auto&temperature_unit=celsius&wind_speed_unit=kmh`
  → `{current:{time,temperature_2m,apparent_temperature,weather_code,relative_humidity_2m,wind_speed_10m}, daily:{time[],weather_code[],temperature_2m_max[],temperature_2m_min[]}, utc_offset_seconds, timezone}`
  (units are parameterised: `temperature_unit=celsius|fahrenheit`,
  `wind_speed_unit=kmh|mph`; `timezone=auto` resolves from coordinates.)
- Geocoding for the GUI location search (verified — "delft" returns Delft NL
  first): `https://geocoding-api.open-meteo.com/v1/search?name=<query>&count=6&format=json`
  → `{results:[{name,latitude,longitude,country_code,admin1,country,timezone,population,feature_code}]}`
- **NWS emergency alerts** (verified 2026-12-06, US-only): 
  `https://api.weather.gov/alerts/active?point=<lat>,<lon>` **requires a
  `User-Agent` header** (identify the app) → GeoJSON
  `{features:[{properties:{event,severity,certainty,onset,expires,sent,headline}}]}`.
  Non-US points return HTTP 400 `point is invalid: out of bounds` — so the
  alerts fetch runs **only for US coordinates** (geocoded `country_code=="US"`;
  for manual lat/lon just tolerate the 400/empty). Free, no key. Live check:
  NYC currently returns 2 active features (e.g. "Coastal Flood Statement",
  severity Minor).
- No key, no registration; fair-use ~10k req/day (we need ~48/day at 30-min
  refresh). Free for non-commercial use — this is a personal appliance.
  Attribution: small "Weather by Open-Meteo" credit line on the settings page.
- Alternatives rejected: OpenWeatherMap (registration + API key + quota
  sign-up), wttr.in (unofficial, aggressive rate limits), MET Norway (no
  search API, forecast quality varies outside the Nordics).
- WMO weather codes in the response map cleanly to ~10 condition labels/icons
  we can ship ourselves (no icon service needed).

## Codebase facts (verified while exploring)

- **No HTTP/JSON layer today.** Foyer never fetches anything itself; all
  system data goes through `foyer-ctl` (POSIX sh, flat `key=value` output) via
  `JobQueue` (`src/jobs/job_queue.hpp`) and is parsed in C++
  (`src/platform/sysctl.cpp/hpp`). Only `src/external/toml.hpp` for config.
- **curl is already a device dependency**: `foyer-session` depends on `curl`,
  `ca-certificates`, `tzdata` (aports/foyer-session/APKBUILD); foyer-update
  already uses curl. So fetching = `curl -fsS --max-time 10 '<url>'` through
  the existing JobQueue — no new package deps, no foyer-os changes required.
- **Settings**: `Settings` struct in `src/core/model.hpp`, `[...]` TOML
  sections parsed/written in `src/core/model.cpp`
  (`load_settings`/`save_settings`, atomic write with .bak). `AirmouseSettings`
  is the pattern for a nested settings struct. Defaults in `data/settings.toml`.
- **Settings GUI**: hub categories in `src/screens/settings.cpp`
  (`kCategories[]` + `open_settings_page()`); pages derive from `Page`
  (`src/screens/kit.hpp`, `row()` buttons, `fill()`); `StatsPage` shows the
  job-driven page pattern (refresh via `tick()` + JobQueue).
- **On-screen keyboard exists**: `KeyboardSheet` (`src/screens/keyboard.hpp`) —
  D-pad/remote-driven text input, used by the layout editor. Perfect for a
  location search field (air mouse can't type).
- **Home screen**: `Shell::build_home()` in `src/screens/shell.cpp` builds the
  hero area + app rows from layout.toml; top bar has a status cluster
  (net icon/text, volume, clock) fed by `App::refresh_status()` every 5 s
  (`src/core/app.cpp`), icons resolved via `app_.icon(name)` from
  `data/icons/*.svg` (tinted).
- **State dir**: `XDG_STATE_HOME=/var/lib/foyer/state` (session.sh) →
  Foyer uses `$XDG_STATE_HOME/foyer/` for state; a JSON cache belongs there.
- **Tests**: doctest in `tests/` (test_core.cpp covers sysctl parsing) —
  JSON parsing + WMO code mapping are unit-testable there.

## Approach

All changes in the **foyer** submodule (launcher). No foyer-os package changes
needed (curl/ca-certs/tzdata already ship; only APKBUILD pkgrel/asset bump for
new icons if data/ files change → `foyer` APKBUILD rebuild).

1. **`src/external/json.hpp`** — minimal read-only JSON value parser
   (~150–250 lines, no deps; we only need object/array/string/number lookup on
   Open-Meteo's flat-ish responses). Unit-tested. (Alternative: vendor
   nlohmann/json — heavier for one use case.)
2. **`src/core/weather.hpp/cpp`** — WeatherService:
   - builds forecast + geocoding URLs from settings,
   - `fetch()` via `JobQueue` + curl (shell-quote like sysctl.cpp);
     the NWS call adds `-H 'User-Agent: foyer-os/...'`,
   - parse current + daily into a `WeatherSnapshot` (temp, apparent, code,
     humidity, wind, daily high/low ×N, fetched_at),
   - **alerts**: when the stored location is US (`country_code=="US"` from
     geocoding; manual lat/lon → try and treat 400/empty as "no alerts"),
     fetch NWS active alerts in the same cycle and keep
     `vector<Alert>{event, severity, expires}` in the snapshot; sort by
     severity (Extreme > Severe > Moderate > Minor), cap display at 2,
   - cache snapshot to `$XDG_STATE_HOME/foyer/weather.json`
     (`write_file_atomic`), load cache at startup → instant display,
   - refresh: at startup, then every 30 min while on home (skip while an app
     is running, like StatsPage), "Refresh now" from the settings page;
     on failure keep last cache (mark stale age).
   - WMO code → `{label, icon name}` table (pure function, unit-tested).
3. **`Settings`** — add `WeatherSettings { enabled, place, latitude, longitude,
   units (celsius|fahrenheit), forecast_days (3) }` to `model.hpp`; parse/save
   `[weather]` in `model.cpp`; defaults in `data/settings.toml`.
4. **Widget on the home screen** (`shell.cpp`) — pending placement decision
   (see questions). Rendering reuses existing primitives: `Box`/`TileCard`-style
   card, `Text` roles, tinted `Image` icons.
5. **Condition icons** — add monochrome SVGs to `data/icons/ui/`
   (`weather-sun`, `weather-moon`, `weather-cloud`, `weather-partly-day`,
   `weather-partly-night`, `weather-fog`, `weather-drizzle`, `weather-rain`,
   `weather-snow`, `weather-thunder`, `weather-alert` ⚠) tinted like the
   other status icons, plus `weather.svg` for the settings-hub category tile. WMO code ranges:
   0 clear · 1-3 partly → mostly cloudy · 45/48 fog · 51-57 drizzle ·
   61-67 rain · 71-77 snow · 80-82 showers · 85/86 snow showers · 95-99
   thunder. Day/night split uses the API's `current.time` vs `daily.time` /
   `is_day` if requested; keep it simple: current icon from code, daily icons
   from the daily code.
6. **Widget behaviour details** (decisions confirmed):
   - Card is the **first element of the first home row**'s horizontal scroller
     (same height language as tiles, one tile-width + a bit); if the layout
     has no rows, it renders standalone above the row area. Hidden entirely
     when `enabled=false`, when no location is set, or when there is no data
     at all (no cache, fetch failed).
   - **Active NWS alerts** render as a strip at the top of the card:
     ⚠ icon + event name + severity, tinted with the `danger` token for
     Severe/Extreme (`accent` for Moderate/Minor); max 2 lines, oldest
     expiry first. No alerts → no strip (card unchanged).
   - The card is **focusable**; OK opens Settings → Weather (10-foot-UI
     consistency: every focusable thing does something).
   - Data older than 3 h: show it but dim the sub-line with "updated Xh ago";
     fetch failures never block the UI (JobQueue) and never toast.
   - Refresh triggers: at startup (cache first → instant paint), every 30 min
     while the home tab is visible and no app is running, and on "Refresh now"
     from the settings page.
7. **Settings GUI** — new hub category `{"weather", "Weather", "Home-screen
   widget", "weather"}` + `WeatherPage`:
   - Enable/disable row (toggle),
   - Location row → `KeyboardSheet` search → results list (name, admin,
     country, lat/lon) → pick → save + refresh,
   - Manual lat/lon entry (same keyboard, numeric),
   - Units row (°C / °F — wind follows: km/h ↔ mph), refresh row
     ("Refresh now" + last-updated),
   - "Weather data by Open-Meteo · alerts by NWS" credit line.

## Files to modify

foyer submodule:
- `src/external/json.hpp` (new) + `tests/` (JSON + weather parse tests)
- `src/core/weather.hpp`, `src/core/weather.cpp` (new)
- `src/core/model.hpp`, `src/core/model.cpp` (WeatherSettings + [weather] TOML)
- `src/screens/settings.hpp`, `src/screens/settings.cpp` (hub entry + WeatherPage)
- `src/screens/shell.cpp` (+ shell.hpp) (widget on home)
- `src/core/app.hpp`, `src/core/app.cpp` (own WeatherService, tick/refresh)
- `data/settings.toml` (defaults), `data/icons/ui/weather-*.svg` (new)
- `CMakeLists.txt` / `src/CMakeLists.txt` if new .cpp needs listing

foyer-os: only `aports/foyer/APKBUILD` pkgrel bump (new binary + icons ship in
the foyer package). No new package deps — curl/ca-certificates/tzdata are
already in every image (foyer-session depends).

## Reuse

- `JobQueue` (`src/jobs/job_queue.hpp`) — async curl fetch, never blocks UI.
- `shell_quote()` pattern in `src/platform/sysctl.cpp` for safe URLs.
- `write_file_atomic()` (`src/core/model.cpp`) for the cache file.
- `KeyboardSheet` (`src/screens/keyboard.hpp`) for location input.
- `Page::row()` + `StatsPage` job-refresh pattern (`settings.cpp`) for the GUI.
- `kit::RowButton`, `ChoiceSheet` (`kit.hpp`) for the search-results list.
- Top-bar status cluster + `app_.icon()` (`shell.cpp`, `app.cpp`) if we add a
  compact top-bar chip as well.

## Steps

- [x] 1. Minimal JSON reader + tests
- [x] 2. WeatherSettings + [weather] TOML round-trip + tests
- [x] 3. WeatherService (fetch/parse/cache/refresh + NWS alerts for US
         coords) + WMO table + tests (JSON, settings round-trip, WMO,
         NWS parse incl. 400-handling)
- [x] 4. Weather SVG icons (conditions + hub tile)
- [x] 5. Home-screen weather card (first row element, focusable → settings)
- [x] 6. Settings → Weather page (enable, search, lat/lon, units, refresh)
- [ ] 7. Bump foyer APKBUILD pkgrel, build APK, provision to the box
- [ ] 8. Docs: README + AGENTS.md (feature + attribution note)

## Verification

- Unit: `ctest` in build dir (JSON parse, settings round-trip, WMO mapping,
  URL building).
- On the box: `foyer-ctl`-free smoke — run foyer under gamescope or plain
  XWayland session; check widget appears with cached data within seconds of
  boot, "Refresh now" updates it, killing network shows stale data (dimmed /
  age label), settings page search finds a US city with the on-screen
  keyboard + air mouse.
- Alerts: with a US location (e.g. New York — active alerts right now) the
  ⚠ strip shows event + severity; a non-US/manual-EU location shows no strip
  and no error toast; expiry handling (alert disappears after `expires`).
- Offline cold boot (no cache): widget hidden or shows "No data" — decide per
  placement answer.

## Decisions (confirmed by user, 2026-12-06)

1. **Placement:** home-screen card (first element of the first app row), not a
   top-bar chip.
2. **Content:** current conditions + 3-day mini forecast (icon + high/low).
3. **Location:** name search via on-screen keyboard (geocoding) **and** manual
   lat/lon entry as fallback.
4. **Units:** GUI toggle, metric default (°C, km/h).
5. **Alerts (reviewer feedback 2026-12-06):** NWS active alerts for US
   locations, in this feature. User confirmed **US-only for now**; EU/other
   regions (CAP feeds) deferred — no verified free public source yet.
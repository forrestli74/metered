# metered

A free, native take on TripMode: one menu bar item that shows what is eating your metered
connection — and (next) lets you stop background apps from spending it.

No Dock icon. No extra windows. All data stays on the Mac.

<img src="docs/native-today.jpg" width="380" alt="metered panel, today view">

## Status: v0.2, fake data

A working menu bar app is in `Sources/metered`. Seeded history covers the 29 days **before**
today; today starts empty and is filled only by the recorder. Recording is elapsed-time based:
about 35 KB/s with rare bursts (roughly 55 KB/s average, which matches the ~1.5 GB seeded days),
always added to the real current hour. Nothing is measured yet and nothing is blocked.

Measured on the test build:

| | |
| --- | --- |
| Binary | 507 KB (bundle ~1 MB) |
| Idle CPU | 0.0 % |
| Memory footprint | ~19 MB, 3 threads |

## Run it

```sh
./scripts/build-app.sh
open build/metered.app --args --open
```

Or just `./scripts/run.sh` to rebuild and relaunch. Quit with `pkill -f metered.app`.

The app is `LSUIElement`: no Dock icon. Click the bar-chart glyph in the menu bar to open the
panel; click anywhere else or press Esc to close.

## What works

- **Menu bar only.** One status item, no Dock presence, no windows in the app switcher.
- **Dropdown under the item.** Right-aligned to the glyph, clamped to the screen, closes on
  outside click.
- **Today / 30 days.** 24 hourly bars or 30 daily bars, with total and ↓/↑ split following.
- **Hover.** Each bar has a hit target; hovering shows a guide line, a dot and a tooltip with
  the window and split. Hours that have not happened yet are empty.
- **Click a bar.** With no app selected, clicking an hour/day scopes the total and the app list
  to that bucket; the selected bar gets an underline. App rows are inert while a bucket is
  selected — click the bar again or the chip to clear it.
- **App list.** The apps actually running on the Mac, with their real icons (up to 20, plus a
  System Services row), re-enumerated every time the panel opens. Only the byte counts are
  synthetic. The list shows 8 rows and scrolls beyond that. Sorted by usage or name, each row
  tinted by its share. With no bucket selected, click a row and the chart, total and split become
  that app's; click the chip to clear.

## The demo

`demo/index.html` is the original standalone interaction demo (vanilla HTML/CSS/JS, no deps,
no network). It remains the reference for the design:

| State | Link |
| --- | --- |
| Open, today | `demo/index.html` |
| Last 30 days | `demo/index.html#range=30d` |
| One app | `demo/index.html#app=chrome` |
| Closed | `demo/index.html#closed` |

## How it will work for real

- **Metered detection** — `NWPathMonitor`'s `isExpensive` / `isConstrained`; macOS already sets
  these for personal hotspots and Low Data Mode. Event-driven, no polling.
- **Per-app usage** — sample `nettop -P -l 1` (per-process byte counters, no root) every 5–15 s,
  keep 30-day rollups in SQLite, derive hourly/daily buckets from deltas.
- **Enforcement v1** — `SIGSTOP` / `SIGCONT` for apps that are not allowed. No privileges, no
  entitlements; freezing is crude but works.
- **Enforcement v2** — privileged helper (`SMAppService`) + `pf` redirect into a loopback
  transparent proxy with socket→PID attribution. True per-app blocking without any Apple-granted
  Network Extension entitlement.

The Network Extension route (`NEFilterDataProvider`, what TripMode and LuLu use) needs an
entitlement Apple has to grant. Cleanest design, wrong thing to block v1 on.

## Layout

```
Sources/metered/
  main.swift            entry point, --open / --render
  StatusController.swift  status item + panel + click-away
  PanelView.swift       the panel UI (SwiftUI)
  FakeData.swift        seeded synthetic traffic
  Design.swift          palette, byte formatting
  Render.swift          offscreen PNG of the panel for review
scripts/
  build-app.sh          build + ad-hoc sign the .app
  run.sh                rebuild and relaunch
  Info.plist            LSUIElement bundle metadata
demo/index.html         reference interaction demo
```

`./.build/release/metered --render /tmp/panel.png [--month] [--focus chrome]` renders the panel
offscreen at 2x, useful for checking UI changes without screen capture.

## Next

1. Replace `FakeData` with the `nettop` sampler and SQLite history.
2. Wire `NWPathMonitor` for the real "metered" state and rate display.
3. `SIGSTOP` enforcement with safety rails (never self, never root/launchd; resume everything on
   quit and after a crash).
4. Settings: allowlist, pause-on-hotspot switch, per-app thresholds.

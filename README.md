# metered

A free, native take on TripMode: one menu bar item that shows what is eating your metered
connection — and (next) lets you stop background apps from spending it.

No Dock icon. No extra windows. All data stays on the Mac.

<img src="docs/native-today.jpg" width="380" alt="metered panel, today view">

## Status: v0.3, real recording

Today is recorded for real: a cheap `getifaddrs` interface-counter check runs every second and
only when bytes actually moved is a short-lived `nettop -P -l 1` snapshot taken (~6 ms), diffed
and charged to the app that owns each process — walking the ancestry so shell commands and
helpers land on their app. Idle machines cost almost nothing; active ones sample once a second. Today's hourly buckets persist to
`~/Library/Application Support/metered/today.json` and are restored on launch. Seeded history
covers the 29 days **before** today only.

Measured on the test build:

| | |
| --- | --- |
| Binary | 707 KB (bundle ~1 MB) |
| Idle CPU | ~1 % (one short `nettop` snapshot per second) |
| Memory footprint | ~19 MB |

## Run it

```sh
./scripts/build-app.sh
open build/metered.app --args --open
```

Or just `./scripts/run.sh` to rebuild and relaunch. Quit with `pkill -f metered.app`.

The app is `LSUIElement`: no Dock icon. Click the capped-bars glyph in the menu bar to open the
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
- **App list.** The apps actually running on the Mac, with their real icons (up to 20),
  re-enumerated every time the panel opens. Byte counts are recorded, not simulated. Each
  process is charged to the app that launched it by walking the ancestry: a helper folds into
  its app (Chrome Helper → Chrome), and `curl`, `node` or anything else run from a terminal
  folds into that terminal. Only processes owned by launchd — the proxy, `mDNSResponder`,
  `rapportd` — keep their own row named after the process. The list shows 8 rows and scrolls
  beyond that. Sorted by usage or name, each
  row tinted by its share. With no bucket selected, click a row and the chart, total and split
  become that app's; click the chip to clear.
- **Launch at login.** An installed copy (in `/Applications`) registers itself as a login item
  on first launch. Switch it off in Settings or in System Settings → Login Items.
- **Selection sticks.** Range, focused app, bucket and sort order live outside the panel, so
  closing and reopening the dropdown returns you to the same view.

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
- **Per-app usage** — done: one persistent `nettop -P -x -l 0 -s 1` child, deltas per PID,
  attributed by bundle id, rolled into hourly buckets and persisted as JSON.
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

## Known limits

- Processes shorter than one sampling interval can be missed entirely. Polling cannot fix
  this: per-process counters vanish when the process exits. Complete capture needs a Network
  Extension (Apple entitlement) or a root BPF helper.
- Loopback is excluded (`nettop -t external`). LAN traffic — NAS, AirDrop, a local server on
  `192.168.x.x` — is still counted on the regular interface; excluding private ranges would need
  per-connection sampling.
- Per-app attribution through a proxy works only with Clash Verge / mihomo, whose connection
  list is matched to apps by source port. Other proxies and VPNs keep the bytes on their own row,
  as do root-owned processes and connections that open and close between two samples.
- No SSID or per-network grouping: macOS gates the Wi-Fi name behind Location permission, and
  usage is not bucketed per network yet. The footer only knows interface type + metered flag.
- Day rollover is not handled yet: the recorder keeps writing into today's buckets.
- The seeded history for past days is still synthetic.

## Next

1. Persist the 30-day rollup and handle day rollover.
2. Wire `NWPathMonitor` for the real "metered" state and a live rate display.
3. `SIGSTOP` enforcement with safety rails (never self, never root/launchd; resume everything on
   quit and after a crash).
4. Settings: allowlist, pause-on-hotspot switch, per-app thresholds.

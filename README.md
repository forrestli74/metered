# metered

A free, native take on TripMode: one menu bar item that shows what is eating your metered
connection — and lets you stop background apps from spending it.

No Dock icon. No extra windows. All data stays on the Mac.

<img src="docs/m-today.jpg" width="420" alt="metered dropdown, today view">

## Status: interaction demo

The app is not built yet. The design lives in a single self-contained HTML file:

```
demo/index.html
```

Open it in any browser — no build step, no dependencies, no network calls.

| State | Link |
| --- | --- |
| Open, today | `demo/index.html` |
| Open, last 30 days | `demo/index.html#range=30d` |
| Filtered to one app | `demo/index.html#app=chrome` |
| Menu closed | `demo/index.html#closed` |

The demo is interactive: click the menu bar glyph to open/close, switch Today ↔ 30 days,
hover any bar for its exact value, click an app row to isolate it, click the chip to go back.

<p>
<img src="docs/m-30d.jpg" width="260" alt="30 day view">
<img src="docs/m-app.jpg" width="260" alt="single app view">
<img src="docs/m-tip2.jpg" width="260" alt="hover tooltip">
</p>

## The interface

- **One status item.** A small bar-chart glyph; clicking it drops down the panel. No floating
  windows, no Dock presence.
- **Today / 30 days.** Two ranges, one control. The big total, the Δ upload/download split and
  the chart all follow it.
- **Per hour, per day.** Today is 24 hourly bars; 30 days is 30 daily bars. The current hour is
  marked; hours that have not happened yet are simply absent.
- **Hover anything.** Each bar has a dot and a tooltip with the exact window and the up/down
  split. A hovered column lights up behind the bar.
- **The app list is the point.** Sorted by usage (or name), each row shows its share as a tinted
  bar. Click a row and the chart, the total and the split become that app's; click the chip to
  return to everything.
- **Footer.** Connection state on the left, how many apps are currently paused on the right.

## The app (planned)

Native Swift/AppKit, a single small binary. Not Electron, not a web view.

### Footprint targets

| | Target |
| --- | --- |
| Cold start | < 150 ms |
| Resident memory | < 40 MB |
| Binary | < 2 MB |
| CPU idle | ~0% |
| CPU while sampling | < 1% |

### How it will work

- **Metered detection** — `NWPathMonitor`'s `isExpensive` / `isConstrained`, which macOS already
  sets for personal hotspots and Low Data Mode. Event-driven; no polling, no CPU cost.
- **Per-app usage** — sample `nettop -P -l 1` (per-process byte counters, no root needed) every
  5–15 s, keep a 30-day rollup in SQLite, and derive hourly/daily buckets from deltas.
- **Enforcement, v1** — `SIGSTOP` / `SIGCONT` on apps that are not on the allowlist. No
  privileges, no entitlements, ships immediately; freezing is crude but effective.
- **Enforcement, v2** — a privileged helper (`SMAppService`) installing `pf` redirect rules into a
  loopback transparent proxy, with socket→PID attribution. True per-app blocking without any
  Apple-granted Network Extension entitlement.

The Network Extension route (`NEFilterDataProvider`, what TripMode and LuLu use) needs an
entitlement Apple has to grant. It is the cleanest design and the wrong thing to block v1 on.

## Layout

```
demo/index.html   interaction demo (vanilla HTML/CSS/JS, no deps)
docs/             demo screenshots
```

## Next

1. Swift package scaffold + menu bar item + popover shell.
2. `nettop` sampler, byte deltas, SQLite history, hourly/daily rollups.
3. Popover UI matching the demo.
4. `SIGSTOP` enforcement with safety rails (never signal self, launchd-owned or root processes;
   resume everything on quit and on crash recovery).

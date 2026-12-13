# metered

A free, native menu bar app for macOS that shows which apps are using your data — built for
metered connections like phone hotspots. Meter only: it never blocks or slows anything.

<img src="docs/native-today.jpg" width="380" alt="metered panel, today view">
<img src="docs/native-month.jpg" width="380" alt="metered panel, billing cycle view">

- One menu bar item, no Dock icon, no windows.
- Per-app usage for today (hourly), the current billing cycle (daily) and monthly history.
- Billing-cycle start day, optional "count only metered networks" mode, launch at login.
- All data stays on your Mac. No network calls, no telemetry, no account.

Requires macOS 14+.

## Install

Release build (unsigned — the script avoids the Gatekeeper prompt):

```sh
curl -fsSL https://raw.githubusercontent.com/forrestli74/metered/main/scripts/install.sh | bash
```

From source (needs Xcode or the Swift toolchain):

```sh
git clone https://github.com/forrestli74/metered && cd metered
./scripts/install.sh --build
```

If you download `metered.zip` from the Releases page in a browser instead, macOS will refuse to
open it. Clear the quarantine flag once: `xattr -dr com.apple.quarantine /Applications/metered.app`.

Quit with `pkill -x metered`. Uninstall by deleting `/Applications/metered.app` and
`~/Library/Application Support/metered`.

## How it works

- **Usage:** every second a cheap interface-counter check runs; only when bytes moved does it
  take a short `nettop` snapshot (~6 ms) and charge the delta to the owning app. Helpers fold into
  their app (Chrome Helper → Chrome); `curl` or `node` run from a terminal fold into that terminal.
- **Metered state:** `NWPathMonitor` (`isExpensive` / `isConstrained`) — macOS sets these for
  personal hotspots and Low Data Mode.
- **Proxy / TUN traffic:** if Clash Verge / mihomo is running, its connection list is matched to
  apps by source port so proxied traffic is charged to the real app.
- **Storage:** `~/Library/Application Support/metered/usage.json`. If it ever fails to parse, the
  file is copied to `usage.corrupt-<time>.json` before anything is overwritten.

## Privacy

metered makes no network requests of its own. It reads: the process list and `nettop` output,
running-app icons, and — only to attribute proxy traffic — Clash Verge's local controller socket
and config (including its API secret, used on localhost only). Nothing leaves your machine.

## Known limits

- Processes that start and exit between two samples can be missed; per-process counters vanish
  when the process exits. Totals are a floor, not an exact bill.
- Loopback is excluded, but LAN traffic (NAS, AirDrop) is counted.
- Proxy attribution works only with Clash Verge / mihomo. Other proxies and VPNs keep their bytes
  on their own row, as do root-owned processes.
- "Metered" is whatever macOS reports; there is no per-network (SSID) tracking.
- Relies on `/usr/bin/nettop`'s output format, which Apple does not guarantee.

## Development

```sh
swift test                 # calendar / billing-cycle tests
./scripts/run.sh           # rebuild and relaunch
.build/release/metered --render /tmp/panel.png [--month] [--focus <app>]   # offscreen panel PNG
```

Layout: `Sources/metered/` — `NetSampler` (nettop), `MihomoSampler` (Clash), `UsageModel`
(recording, cycles, storage), `PanelView` / `SettingsView` (SwiftUI), `StatusController` (menu bar).
Releases: push a `v*` tag; CI builds and attaches `metered.zip`.

## License

MIT

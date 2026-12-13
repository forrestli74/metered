<p align="center"><img src="docs/icon.png" width="96" alt="metered app icon"></p>

# metered

A free, native menu bar app for macOS that shows which apps are using your data — built for
metered connections like phone hotspots. Meter only: it never blocks or slows anything.

<img src="docs/native-today.jpg" width="380" alt="metered panel, today view, with the menu bar icon above it">
<img src="docs/native-month.jpg" width="380" alt="metered panel, billing cycle view">

- One menu bar item, no Dock icon, no windows.
- Per-app usage for today (hourly), the current billing cycle (daily) and monthly history.
- Billing-cycle start day, optional "count only metered networks" mode, launch at login.
- All data stays on your Mac. No network calls, no telemetry, no account.

Requires macOS 14+.

## Install

1. Download `metered.dmg` from the [latest release](https://github.com/forrestli74/metered/releases/latest).
2. Open it and drag **metered** onto **Applications**.
3. Open **metered** from Applications. macOS says it can't verify the app — the app is not
   signed with a paid Apple Developer ID. Click **Done**.
4. Allow it once:
   - **macOS 15 and later:** System Settings → Privacy & Security → scroll down to
     "metered was blocked" → **Open Anyway** → confirm with your password or Touch ID → **Open**.
   - **macOS 14:** right-click metered in Applications → **Open** → **Open**.

macOS remembers the choice; you won't be asked again. The icon appears in the menu bar.

Quit by right-clicking the menu bar icon → **Quit metered**. Uninstall by deleting
`/Applications/metered.app` and `~/Library/Application Support/metered`.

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

Needs Xcode or the Swift toolchain.

```sh
swift test                 # calendar / billing-cycle tests
./scripts/run.sh           # build and relaunch the menu bar app
./scripts/make-dmg.sh      # build/metered.dmg, same as a release
.build/release/metered --render /tmp/panel.png [--month] [--menubar] [--focus <app>]   # offscreen panel PNG
```

Layout: `Sources/metered/` — `NetSampler` (nettop), `MihomoSampler` (Clash), `UsageModel`
(recording, cycles, storage), `PanelView` / `SettingsView` (SwiftUI), `StatusController` (menu bar).

**CI:** every PR and push to `main` runs `swift test` and builds the dmg.
**Release:** bump `CFBundleShortVersionString` in `scripts/Info.plist`, merge, then
`git tag vX.Y.Z && git push --tags`. The release workflow checks the tag matches the version,
tests, builds `metered.dmg` and publishes it. Run the workflow manually to get the dmg as an
artifact without publishing.

## License

MIT

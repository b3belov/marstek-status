<p align="center">
  <img src="assets/MarstekStatus.png" alt="" width="112">
</p>

<h1 align="center">Marstek Status</h1>

<p align="center">
  Monitor your Marstek battery natively from the macOS menu bar over your local network.
</p>

<p align="center">
  <a href="https://github.com/b3belov/marstek-status/releases/latest">Download for macOS</a>
  ·
  <a href="https://github.com/b3belov/marstek-status/actions/workflows/ci.yml">Builds</a>
</p>

Marstek Status is a native macOS menu bar app for monitoring a Marstek battery (such as the Venus E 3.0) over LAN. It shows state of charge, live net battery power, and optional battery temperature in the menu bar, and opens a popover with live telemetry, estimated charge or discharge time, a 24-hour history chart, and daily energy totals.

| Surface | What it shows | Controls |
| --- | --- | --- |
| **Menu Bar** | Battery SOC (`Icon`, `Text`, or `Hidden`), net power (`W` or `kW`), optional battery temp (`°C`) | Left-click for popover · Right-click for Refresh, Settings, Quit |
| **Dashboard** | SOC & remaining kWh, charge/discharge ETA, grid power, backup load, temperature, Wi-Fi RSSI, 24h dual-axis chart, daily totals | Manual refresh, day navigation, hover inspector, series toggles |
| **Settings** | Automatic LAN discovery, Scan LAN, manual host & UDP port, poll interval (`10s`–`60s`), reserve SOC, power polarity | Status bar layout, charge/discharge notifications, Test Connection, Launch at Login |
| **Diagnostics** | Raw `ES.GetStatus` & `Bat.GetStatus` JSON, connection log, 90-day history folder, nearby Venus E 3.0 Bluetooth event log | Copy JSON, Open History Folder, Find Bluetooth Devices |

<p align="center">
  <img src="assets/screenshot-dashboard.png" width="380" alt="Marstek Status dashboard popover">
</p>

## Battery setup

1. Connect your Marstek battery and Mac to the same local network.
2. Open the battery’s settings in the Marstek mobile app, enable **Local API**, and keep the default UDP port **30000** (or note the port you configured).
3. Open **Marstek Status → Settings** and enable **Automatic Discovery**. The app adds a single detected battery and follows its IP address when it changes. If several batteries respond, choose yours — or use **Scan LAN** or enter the host and UDP port manually.
4. Allow local network access when macOS prompts so the app can discover and query the battery.

## Install

Marstek Status requires macOS 14 or later (universal build for Apple silicon and Intel).

1. Download the universal **DMG** or **ZIP** from the [latest release](https://github.com/b3belov/marstek-status/releases/latest).
2. Open the DMG and drag **MarstekStatus.app** to **Applications** (or extract the ZIP and move it to **Applications**).
3. Launch **Marstek Status** and click its menu bar item to open the dashboard and configure your battery.
4. To start at sign-in, enable **Launch at Login** in **Settings** (macOS may ask you to approve it under **System Settings → General → Login Items**).

The downloadable build is ad-hoc signed and has no Apple notarization, so macOS may block its first launch. Open **MarstekStatus.app** once, dismiss the warning, then open **System Settings → Privacy & Security** and click **Open Anyway** (see [Apple’s guidance on opening downloaded apps](https://support.apple.com/en-us/102445)), or remove the browser quarantine flag in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/MarstekStatus.app
open /Applications/MarstekStatus.app
```

To verify a download, save `SHA256SUMS.txt` beside the DMG or ZIP and run `shasum -a 256 -c SHA256SUMS.txt` in that directory.

## How it works

- Queries your battery locally using the read-only commands in the [Marstek Device Local API, Rev. 3.1.2](https://static-eu.marstekcloud.com/ems/resource/agreement/MarstekDeviceOpenApi.pdf) — no cloud account required and zero third-party dependencies.
- Reuses a persistent UDP socket per port with 16-bit request IDs, spaced retries, and 3-failure hysteresis to avoid offline flapping across transient packet drops. Automatically refreshes on wake and network changes.
- Stores up to 90 days of local JSONL telemetry under `~/Library/Application Support/MarstekStatus/history` to drive the 24-hour power/SOC chart and daily charged, discharged, and backup energy totals.
- Open **Diagnostics** (waveform button next to **Settings**) to inspect raw JSON responses, recent connection events, and the history folder, or choose **Find Bluetooth Devices** to read the hardware event log from a nearby Venus E 3.0 using the protocol documented by [Marstek Venus E Battery Monitor](https://github.com/rweijnen/marstek-venus-monitor).
- Sends optional macOS notifications whenever charging or discharging starts (configurable in **Settings**), showing battery percentage, live power, and estimated time; clicking a notification opens the dashboard.
- Checks for stable GitHub releases at launch and every 24 hours, showing newer versions in the popover footer and optionally posting a macOS notification.

## Build from source

Install the Xcode Command Line Tools on macOS 14 or later (Swift 6, Apple system frameworks only). From the repository root, run

```sh
TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/clang-modcache swift test --disable-sandbox
./scripts/build-app.sh
open dist/MarstekStatus.app
```

The build script creates and ad-hoc signs `dist/MarstekStatus.app` without a browser quarantine flag. It reads the latest version from [CHANGELOG.md](CHANGELOG.md) by default and honors `APP_VERSION` for release builds. Run `./scripts/package-release.sh` (or `BUILD_ARCH=universal ./scripts/package-release.sh`) to build a DMG, ZIP, and `SHA256SUMS.txt` in `dist/`.

## Releases

GitHub Actions tests the app and publishes a universal DMG, ZIP, and `SHA256SUMS.txt` on `v*` tags and manual runs via [Release](https://github.com/b3belov/marstek-status/actions/workflows/release.yml). To publish a release, add a versioned entry to [CHANGELOG.md](CHANGELOG.md), commit and push, then push a matching tag:

```sh
git tag v1.2.2 && git push origin v1.2.2
```

To release manually from GitHub, go to **Actions → Release → Run workflow**, choose the branch, and enter the version (with optional prerelease or draft flags; versions containing a hyphen are automatically marked as prereleases).

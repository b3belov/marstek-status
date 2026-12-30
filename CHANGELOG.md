# Changelog

All notable changes to Marstek Status are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [1.3.1] - 2026-12-30

### Changed

- Updated the macOS app icon to a Space-Gray battery capsule with sky-blue energy cells on a white macOS squircle.

## [1.3.0] - 2026-12-30

### Added

- Optional macOS notifications when the battery starts charging or discharging, controlled by a **Notify on charging or discharging** toggle in **Settings**; clicking a notification opens the dashboard.
- Stacked uppercase metric labels (`BAT`, `PWR`, `TEMP`) rendered above menu bar readings.

### Changed

- Replaced the app icon with a macOS white squircle and centered green lightning bolt generated via `scripts/generate-icon.swift`.
- Popover now wraps its content height dynamically across Dashboard, Settings, and Diagnostics instead of using a fixed 700pt height.
- Refreshed `README.md` layout and documentation.

## [1.2.1] - 2026-12-14

### Fixed

- Prevent the app from falsely reporting the battery as offline after several days of polling by keeping UDP request IDs within the battery’s 16-bit range.

## [1.2.0] - 2026-12-04

### Added

- Automatic LAN discovery can add a battery and reconnect to the same device after its IP address changes.
- New-version notices for stable GitHub releases appear in the footer and can be delivered as macOS notifications.
- A dedicated Diagnostics view exposes raw responses, recent connection events, and an on-demand Bluetooth reader for the Venus E 3.0 event log.
- An info card explains when **Always show Watts in status bar** keeps the reading in watts.

### Changed

- The popover is taller and keeps the version, GitHub link, and Quit button visible across Dashboard, Settings, and Diagnostics.

### Fixed

- Local builds use the latest changelog version by default, and release archive names match the version in the app bundle.

### Removed

- Demo Mode and simulated battery telemetry.

## [1.1.0] - 2026-12-04

### Added

- Status bar battery display selector (**Icon**, **Text**, or **Hidden**) with a compact fallback icon when all elements are hidden.
- Toggles to show or hide load (charge/discharge power) and battery temperature (`°C`) in the status bar.
- Pinned Settings footer showing the app version, clickable GitHub repository link with Octocat icon, and **Quit**.

## [1.0.1] - 2026-12-04

### Fixed

- Prevent intermittent offline flapping across transient UDP packet drops (requires 3 consecutive failures before switching offline when telemetry is present).
- Reuse a persistent UDP socket per port and drain stale buffered datagrams before each request exchange.
- Space consecutive UDP requests by 1.0s, increase RPC retries to 3 attempts (3.5s timeout with 750ms and 1500ms backoffs), and stagger secondary battery, mode, and Wi-Fi queries across polling ticks.

### Changed

- Offline banner for configured devices now offers **Retry Now** and **Settings**.
- Settings → **Diagnostics** displays the last transient UDP timeout while remaining online.
- Updated `README.md` with dashboard/settings screenshots and expanded macOS Gatekeeper instructions.

## [1.0.0] - 2026-12-04

### Added

- Menu bar battery icon with state of charge and live net battery power.
- Read-only local UDP client for the Marstek Venus E 3.0 with LAN discovery.
- 24-hour dual-axis canvas chart for power and state of charge.
- 90-day local JSONL telemetry history and daily energy totals.
- Settings with draft validation, Demo Mode, Launch at Login, and standard Edit shortcuts.

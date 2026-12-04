<img src="assets/icon.svg" width="64" height="64" alt="">

# Marstek Status

Marstek Status is a native macOS menu bar app for monitoring a Marstek battery over the local network. It shows state of charge and live net battery power in the menu bar. The popover adds live telemetry, estimated charge or discharge time, a daily history chart, and energy totals. Right-click the menu bar item for Refresh Now, Settings, and Quit.

<p align="left">
  <img src="assets/screenshot-dashboard.png" width="380" alt="Marstek Status dashboard popover">
</p>

## Download & Install

Download the universal build for macOS 14 or later from [GitHub Releases](https://github.com/b3belov/marstek-status/releases).

- **DMG** — Open the disk image and drag `MarstekStatus.app` into **Applications**.
- **ZIP** — Extract the archive and move `MarstekStatus.app` into **Applications**.

### Allowing the app in macOS (Gatekeeper)

GitHub Release builds are **ad-hoc signed** and are not notarized with an Apple Developer ID certificate. Because browsers attach a `com.apple.quarantine` flag to downloaded files, macOS will block the app on first launch. To allow it:

1. **Via System Settings (recommended):**
   - Double-click **MarstekStatus.app** in **Applications** once and dismiss the warning.
   - Open **System Settings → Privacy & Security**, scroll to the **Security** section, and click **Open Anyway** next to *MarstekStatus*.
   - Confirm when prompted.
2. **Or via Terminal (removes the download quarantine flag):**
   ```sh
   xattr -dr com.apple.quarantine /Applications/MarstekStatus.app
   open /Applications/MarstekStatus.app
   ```

> More details: [Apple’s Gatekeeper instructions](https://support.apple.com/en-us/102445). Local builds produced with `./scripts/build-app.sh` do not carry a browser quarantine flag.

## Connect a battery

1. Connect your battery and Mac to the same local network.
2. Open the battery’s settings in the Marstek mobile app. Enable **Local API** and keep the default UDP port, **30000**, or note the port you configured.
3. Open Marstek Status → **Settings** and enable **Automatic Discovery**. The app adds a single detected battery and follows its IP address when it changes. If several batteries respond during setup, select yours. Use **Scan LAN** for a one-time search, or enter the device host and UDP port manually.
4. If macOS asks for local network access, allow it so the app can discover and query the battery.

The app uses the read-only queries in the [Marstek Device Local API, Rev. 3.1.2](https://static-eu.marstekcloud.com/ems/resource/agreement/MarstekDeviceOpenApi.pdf). It stores real telemetry locally for 90 days under `~/Library/Application Support/MarstekStatus/history`. Open **Diagnostics** with the waveform button next to **Settings** to see raw responses, recent connection events recorded by the app, and the history folder.

To read the battery's own event log, choose **Find Bluetooth Devices** in **Diagnostics**, allow Bluetooth access when macOS asks, then select the nearby Venus E 3.0. The device reports event timestamps and raw flags. The Bluetooth reader uses the protocol documented by the [Marstek Venus E Battery Monitor](https://github.com/rweijnen/marstek-venus-monitor).

## Build and run

The app targets macOS 14 or later. It uses the macOS Command Line Tools, Swift 6, and Apple system frameworks. The package has zero third-party dependencies.

```sh
TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/clang-modcache swift test --disable-sandbox
./scripts/build-app.sh
open dist/MarstekStatus.app
```

The build script creates and ad-hoc signs `dist/MarstekStatus.app`. The bundle uses the latest version in `CHANGELOG.md` by default and honors `APP_VERSION` for release builds. **Launch at Login** is available when running the app bundle. macOS may require approval under System Settings → General → Login Items.

## Releases

The app checks for stable GitHub releases at launch and daily while running. A newer release appears in the popover footer and can trigger a macOS notification after you grant permission.

Add a versioned entry to [CHANGELOG.md](CHANGELOG.md) and push the release commit. From that commit, tag the version and push the tag.

```sh
git tag v1.0.0 && git push origin v1.0.0
```

To publish from GitHub, go to **Actions → Release → Run workflow**, select the branch to release, and enter the version. Choose the prerelease or draft option as needed. A version containing a hyphen is automatically marked as a prerelease when created.

The workflow tests the app and attaches a universal DMG, ZIP, and SHA-256 checksums to the GitHub Release.

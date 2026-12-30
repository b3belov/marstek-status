#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="${APP_VERSION:-$(awk -F '[][]' '/^## \[[0-9]+\.[0-9]+\.[0-9]+/ { print $2; exit }' CHANGELOG.md)}"
VERSION="${VERSION#v}"
if [[ -z "$VERSION" ]]; then
    printf 'Set APP_VERSION or add a versioned entry to CHANGELOG.md.\n' >&2
    exit 1
fi
APP_BUILD="${APP_BUILD:-1}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"

build_flags=(-c release --disable-sandbox)
case "${BUILD_ARCH:-host}" in
    universal) build_flags+=(--arch arm64 --arch x86_64) ;;
    arm64|x86_64) build_flags+=(--arch "$BUILD_ARCH") ;;
    host) ;;
    *)
        printf 'Unsupported BUILD_ARCH: %s\n' "$BUILD_ARCH" >&2
        exit 1
        ;;
esac

export TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/clang-modcache
swift build "${build_flags[@]}"
BIN_DIR=$(swift build "${build_flags[@]}" --show-bin-path | tail -n 1)
binary="$BIN_DIR/MarstekStatus"
if [[ ! -x "$binary" ]]; then
    for binary in .build/apple/Products/Release/MarstekStatus .build/release/MarstekStatus; do
        if [[ -x "$binary" ]]; then
            break
        fi
    done
fi
if [[ ! -x "$binary" ]]; then
    printf 'Could not find the MarstekStatus executable in %s or the SwiftPM release directories.\n' "$BIN_DIR" >&2
    exit 1
fi

app=dist/MarstekStatus.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$binary" "$app/Contents/MacOS/MarstekStatus"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.marstekstatus.app</string>
    <key>CFBundleName</key>
    <string>Marstek Status</string>
    <key>CFBundleExecutable</key>
    <string>MarstekStatus</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Marstek Status uses your local network to discover and read telemetry from your Marstek device.</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>Marstek Status uses Bluetooth when you choose to read the event log from a nearby Marstek battery.</string>
</dict>
</plist>
PLIST
plutil -insert CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
plutil -insert CFBundleVersion -string "$APP_BUILD" "$app/Contents/Info.plist"

make_icon() {
    local directory="$1"
    mkdir -p "$directory/MarstekStatus.iconset" || return 1
    swift -module-cache-path "${CLANG_MODULE_CACHE_PATH:-/tmp/clang-modcache}" \
        scripts/generate-icon.swift "$directory/MarstekStatus.iconset" || return 1
    iconutil -c icns "$directory/MarstekStatus.iconset" -o "$directory/MarstekStatus.icns" || return 1
    install -m 644 "$directory/MarstekStatus.icns" "$app/Contents/Resources/MarstekStatus.icns" || return 1
    /usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string MarstekStatus.icns' "$app/Contents/Info.plist"
}

if command -v swift >/dev/null && command -v iconutil >/dev/null &&
    icon_directory=$(mktemp -d /tmp/marstek-status-icon.XXXXXX); then
    trap 'rm -rf "$icon_directory"' EXIT
    if ! make_icon "$icon_directory"; then
        echo 'App icon generation failed. Continuing with the default icon.' >&2
    fi
fi

plutil -lint "$app/Contents/Info.plist"
if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$app"
else
    codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$app"
fi
codesign --verify --deep --strict "$app"
echo "Built and verified $app"

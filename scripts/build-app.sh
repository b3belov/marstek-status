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
    local directory="$1" size
    mkdir -p "$directory/MarstekStatus.iconset" || return 1
    python3 - "$directory/icon.png" <<'PY' || return 1
import math
import struct
import sys
import zlib


def coverage(x, y, left, top, right, bottom, radius):
    edge_x = max(left + radius - x, x - (right - radius), 0)
    edge_y = max(top + radius - y, y - (bottom - radius), 0)
    return min(1, max(0, radius + 0.5 - math.hypot(edge_x, edge_y)))


def blend(background, foreground, alpha):
    return tuple(round(base + (top - base) * alpha) for base, top in zip(background, foreground))


size = 1024
pixels = bytearray()
for y in range(size):
    pixels.append(0)
    for x in range(size):
        alpha = coverage(x, y, 54, 54, 969, 969, 220)
        if not alpha:
            pixels.extend((0, 0, 0, 0))
            continue
        color = (11, round(43 + 27 * (1 - y / size)), round(52 + 28 * (1 - y / size)))
        shell = coverage(x, y, 214, 333, 765, 691, 91)
        inset = coverage(x, y, 245, 364, 734, 660, 60)
        terminal = coverage(x, y, 788, 449, 830, 575, 16)
        if shell or terminal:
            color = blend(color, (226, 248, 243), max(shell * (1 - inset), terminal))
        fill = coverage(x, y, 271, 390, 625, 634, 38)
        if fill:
            color = blend(color, (45, 212, 191), fill)
        pixels.extend((*color, round(alpha * 255)))


def chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))


with open(sys.argv[1], 'wb') as file:
    file.write(b'\x89PNG\r\n\x1a\n')
    file.write(chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)))
    file.write(chunk(b'IDAT', zlib.compress(pixels)))
    file.write(chunk(b'IEND', b''))
PY
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$directory/icon.png" \
            --out "$directory/MarstekStatus.iconset/icon_${size}x${size}.png" >/dev/null || return 1
        sips -z "$((size * 2))" "$((size * 2))" "$directory/icon.png" \
            --out "$directory/MarstekStatus.iconset/icon_${size}x${size}@2x.png" >/dev/null || return 1
    done
    iconutil -c icns "$directory/MarstekStatus.iconset" -o "$directory/MarstekStatus.icns" || return 1
    install -m 644 "$directory/MarstekStatus.icns" "$app/Contents/Resources/MarstekStatus.icns" || return 1
    /usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string MarstekStatus.icns' "$app/Contents/Info.plist"
}

if command -v python3 >/dev/null && command -v sips >/dev/null && command -v iconutil >/dev/null &&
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

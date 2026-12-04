#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

case "${BUILD_ARCH:-host}" in
    universal|arm64|x86_64) ARCH_LABEL="macos-$BUILD_ARCH" ;;
    host) ARCH_LABEL="macos-$(uname -m)" ;;
    *)
        printf 'Unsupported BUILD_ARCH: %s\n' "$BUILD_ARCH" >&2
        exit 1
        ;;
esac

./scripts/build-app.sh

app=dist/MarstekStatus.app
VERSION=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
slices=$(lipo -info "$app/Contents/MacOS/MarstekStatus")
printf '%s\n' "$slices"
if [[ "${BUILD_ARCH:-host}" == universal ]]; then
    if [[ " $slices " != *" arm64 "* || " $slices " != *" x86_64 "* ]]; then
        printf 'Universal packaging requires both arm64 and x86_64 slices.\n' >&2
        exit 1
    fi
elif [[ " $slices " != *" ${ARCH_LABEL#macos-} "* ]]; then
    printf 'Packaging for %s requires the %s slice.\n' "$ARCH_LABEL" "${ARCH_LABEL#macos-}" >&2
    exit 1
fi

ZIP_PATH="dist/MarstekStatus-${VERSION}-${ARCH_LABEL}.zip"
DMG_PATH="dist/MarstekStatus-${VERSION}-${ARCH_LABEL}.dmg"
rm -f "$ZIP_PATH" "$DMG_PATH"
ditto -c -k --sequesterRsrc --keepParent "$app" "$ZIP_PATH"

STAGING_DIR=$(mktemp -d "${TMPDIR:-/tmp}/marstek-status-release.XXXXXX")
trap 'rm -rf "$STAGING_DIR"' EXIT
ditto "$app" "$STAGING_DIR/MarstekStatus.app"
ln -s /Applications "$STAGING_DIR/Applications"
hdiutil create -volname "Marstek Status ${VERSION}" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"

(cd dist && shasum -a 256 "$(basename "$DMG_PATH")" "$(basename "$ZIP_PATH")" > SHA256SUMS.txt)
du -h "$DMG_PATH" "$ZIP_PATH" dist/SHA256SUMS.txt

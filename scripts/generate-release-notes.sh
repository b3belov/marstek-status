#!/bin/bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 || -z "$1" ]]; then
    printf 'Usage: %s <tag> [checksums_file]\n' "$0" >&2
    exit 1
fi

TAG="$1"
VERSION="${TAG#v}"
checksums_file="${2:-}"
repo_dir=$(cd "$(dirname "$0")/.." && pwd)

PREV_TAG=$(git -C "$repo_dir" tag --list 'v*' --sort=-v:refname |
    awk -v tag="$TAG" '$0 != tag && !found { print; found = 1 }')

if release_notes=$(awk -v heading="## [$VERSION]" '
    /^## \[/ {
        if (found) exit
        found = ($0 == heading || index($0, heading " ") == 1)
        next
    }
    found { print }
    END { if (!found) exit 1 }
' "$repo_dir/CHANGELOG.md"); then
    printf '%s\n' "$release_notes"
else
    log_range=HEAD
    if [[ -n "$PREV_TAG" ]]; then
        log_range="$PREV_TAG..HEAD"
    fi
    git -C "$repo_dir" log --format='%h %s' "$log_range" | awk '
        {
            hash = $1
            sub(/^[^ ]+ /, "")
            entry = "- " $0 " (" hash ")\n"
            if (/^feat(\([^)]*\))?!?:/) added = added entry
            else if (/^fix(\([^)]*\))?!?:/) fixed = fixed entry
            else changed = changed entry
        }
        END {
            if (added != "") printf "### Added\n\n%s\n", added
            if (fixed != "") printf "### Fixed\n\n%s\n", fixed
            if (changed != "") printf "### Changed\n\n%s\n", changed
        }
    '
fi

if [[ -n "${GITHUB_REPOSITORY:-}" && -n "$PREV_TAG" ]]; then
    printf '\n**Full Changelog**: [%s...%s](https://github.com/%s/compare/%s...%s)\n' \
        "$PREV_TAG" "$TAG" "$GITHUB_REPOSITORY" "$PREV_TAG" "$TAG"
fi

cat <<'NOTES'

### Installation (macOS 14+)

Open the `.dmg` and drag `MarstekStatus.app` into **Applications**. You can also extract the `.zip` and move the app to **Applications**.

GitHub Release builds are **ad-hoc signed** (not notarized with an Apple Developer ID certificate), so macOS Gatekeeper blocks downloaded copies on first launch because of the browser `com.apple.quarantine` attribute:

1. **System Settings:** Try opening **MarstekStatus.app** once, dismiss the warning, then open **System Settings → Privacy & Security** and click **Open Anyway** under **Security**.
2. **Terminal:** Clear the download quarantine attribute directly:
   ```sh
   xattr -dr com.apple.quarantine /Applications/MarstekStatus.app
   open /Applications/MarstekStatus.app
   ```
NOTES

if [[ -n "$checksums_file" && -s "$checksums_file" ]]; then
    printf '\n### SHA-256 Checksums\n\n```text\n'
    cat "$checksums_file"
    printf '\n```\n'
fi

#!/bin/zsh
# Usage: scripts/render-limits.sh [out-prefix] [width] [fresh]
# Renders the Limits tab for Claude and for Codex to <out-prefix>-claude.png and <out-prefix>-codex.png, for checking
# layout without clicking through the app. Width defaults to 880, the dashboard's minimum window width. "fresh" reads
# the logs now instead of the cached history.
set -eu -o pipefail
cd "$(dirname "$0")/.."
mkdir -p build
rm -f build/render-limits
swiftc -Onone -target arm64-apple-macos13.0 -module-cache-path build/module-cache \
  -import-objc-header Vendor/zstd/EJAJ-Bridging.h \
  scripts/render-limits.swift Sources/Models.swift Sources/Plan.swift Sources/Update.swift Sources/Views.swift Vendor/zstd/libzstd.a \
  -o build/render-limits 2>&1 | grep "error:" && exit 1
build/render-limits "${1:-build/limits}" "${2:-880}" "${@:3}" 2>&1 | grep -v "^Charts:"

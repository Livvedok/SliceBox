#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${SLICEBOX_SKIP_BUILD:-${PRINTBOX_SKIP_BUILD:-0}}" != 1 ]; then bash scripts/build.sh; fi
stage=$(mktemp -d /private/tmp/slicebox-release.XXXXXX)
trap 'rm -rf "$stage"' EXIT
# Stage outside Documents because a File Provider can attach FinderInfo to .app roots.
ditto --norsrc dist/SliceBox.app "$stage/SliceBox.app"
xattr -cr "$stage/SliceBox.app"
codesign --verify --deep --strict --verbose=2 "$stage/SliceBox.app"
ditto -c -k --norsrc --keepParent "$stage/SliceBox.app" dist/SliceBox-macOS-universal.zip
shasum -a 256 dist/SliceBox-macOS-universal.zip > dist/SliceBox-macOS-universal.zip.sha256
echo "Packaged: $(pwd)/dist/SliceBox-macOS-universal.zip"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bin=build/macos/Build/Products/Release/Memento.app/Contents/MacOS/Memento
tool/check_universal.sh "$bin"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
for arch in arm64 x86_64; do
  lipo "$bin" -thin "$arch" -output "$tmp/$arch"
  if tool/check_universal.sh "$bin" "$tmp/$arch" 2>/dev/null; then
    echo "Accepted a single-architecture binary" >&2
    exit 1
  fi
done

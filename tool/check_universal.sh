#!/bin/bash
set -euo pipefail
test "$#" -gt 0
for file in "$@"; do
  archs="$(lipo -archs "$file")"
  for arch in arm64 x86_64; do
    if [[ " $archs " != *" $arch "* ]]; then
      echo "$file is missing $arch" >&2
      exit 1
    fi
  done
done

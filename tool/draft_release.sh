#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/macos/Build/Products/Release/Memento.app"
version="$(awk '/^version:/ {print $2}' pubspec.yaml)"
tag="v${version%+*}"
archive="Memento-${tag}-macOS.zip"
target="$(git rev-parse HEAD)"
test -z "$(git status --porcelain)" || { echo "Commit changes first"; exit 1; }
test "$target" = "$(git ls-remote origin refs/heads/main | cut -f1)"
test "$version" = "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")+$("/usr/libexec/PlistBuddy" -c 'Print CFBundleVersion' "$app/Contents/Info.plist")"
codesign --verify --deep --strict --all-architectures "$app"
for file in "$app/Contents/MacOS/Memento" "$app/Contents/Frameworks/App.framework/App"; do
  lipo "$file" -verify_arch arm64 x86_64
done
mkdir -p build/releases
awk -v v="$tag" '/^## / {enabled=($2==v);next} enabled {print}' CHANGELOG.md > "build/releases/$tag.md"
test -s "build/releases/$tag.md"
cd build/releases
ditto -c -k --keepParent --norsrc --noextattr "$app" "$archive"
unzip -tq "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
printf '\nДля macOS на Apple Silicon и Intel. Локальная подпись ad hoc, без нотариального заверения Apple. Gatekeeper может заблокировать запуск.\n' >> "$tag.md"
gh release create "$tag" "$archive" "$archive.sha256" --draft --target "$target" --title "Memento $tag" --notes-file "$tag.md"

#!/bin/bash
set -euo pipefail
src="$PROJECT_DIR/Lua"
out="$DERIVED_FILE_DIR/lua"
mkdir -p "$out"
cd "$src"
echo '1c4b4068d67061f2a2231ad2b5422e77acea1487ea9890f6320af614f4373dce  lua-5.5.1.tar.gz' | shasum -a 256 -c -
tar -xzf lua-5.5.1.tar.gz -C "$out" lua-5.5.1/src
cd "$out/lua-5.5.1/src"
libs=()
for arch in $ARCHS; do
  obj="$out/$arch"
  mkdir -p "$obj"
  files=()
  for f in *.c; do
    case "$f" in
      lua.c|luac.c|linit.c|liolib.c|ldblib.c|loslib.c|loadlib.c|lcorolib.c|lstrlib.c|ltablib.c|lutf8lib.c|lbaselib.c) continue;;
    esac
    files+=("$PWD/$f")
  done
  (cd "$obj"
   xcrun clang -O2 -arch "$arch" -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -isysroot "$SDKROOT" -I"$out/lua-5.5.1/src" -c "${files[@]}" "$src/widget.c"
   xcrun libtool -static -o "liblua.a" *.o)
  libs+=("$obj/liblua.a")
done
xcrun lipo -create "${libs[@]}" -output "$DERIVED_FILE_DIR/libmementolua.a"

#!/bin/sh
# Builds x87sidecar, its fork for Age of Empires II and the library that starts them (Shim/x87.c) into the folder given as $1.
# The upstream project uses CMake; its few steps are repeated here to need only the Command Line Tools.
set -eu
cd "$(dirname "$0")/.."
TARGET="-arch arm64 -mmacosx-version-min=15.0 -O3 -flto"
SDK=$(xcrun --sdk macosx --show-sdk-path)

# build <source folder> <program>
build() {
  SRC=$1 OUT=.build/$2
  STAMP=$(cat scripts/x87.sh $(find "$SRC" -type f | sort) | shasum | cut -d' ' -f1)
  [ "$(cat "$OUT/stamp" 2>/dev/null)" != "$STAMP" ] || return 0
  rm -rf "$OUT"; mkdir -p "$OUT"
  xcrun mig -arch arm64 -isysroot "$SDK" -server "$OUT/mach_excServer.c" -sheader "$OUT/mach_excServer.h" \
    -user /dev/null -header /dev/null "$SDK/usr/include/mach/mach_exc.defs"
  clang $TARGET -c "$OUT/mach_excServer.c" -o "$OUT/mach_excServer.o"
  for f in "$SRC"/rosetta_core/src/*.cpp "$SRC"/rosetta_loader/src/*.cpp; do echo "$f"; done |
    TARGET="$TARGET" SRC="$SRC" OUT="$OUT" xargs -P 8 -n 1 sh -c \
      'clang++ $TARGET -std=c++23 -w -I"$SRC/rosetta_core/include" -I"$SRC/rosetta_core/src" -I"$SRC/rosetta_loader/src" -I"$OUT" -c "$0" -o "$OUT/$(basename "$0").o"'
  clang++ $TARGET "$OUT"/*.o -framework Security -o "$OUT/$2"
  strip -x "$OUT/$2"
  echo "$STAMP" > "$OUT/stamp"
}
build Vendor/x87sidecar-softfault softfault
cp .build/softfault/softfault "$1/softfault"
build Vendor/x87sidecar x87sidecar
cp "$OUT/x87sidecar" "$1/x87sidecar"
# Shim/x87.c calls the handshake itself, at the right moment.
sed 's/^__attribute__((constructor)) static void x87_coop_handshake/void x87_coop_handshake/' "$SRC/coop_handshake.c" > "$OUT/handshake.c"
grep -q '^void x87_coop_handshake' "$OUT/handshake.c"
clang -arch x86_64 -mmacosx-version-min=15.0 -O2 -dynamiclib -install_name x87.dylib -I"$SRC/rosetta_loader/src" \
  Shim/x87.c Shim/plugins.c "$OUT/handshake.c" -o "$1/x87.dylib"

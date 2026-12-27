#!/bin/sh
# Builds dist/<name>.app and dist/<name>-<version>.dmg. Needs only the Command Line Tools.
# Set SIGN_IDENTITY to a "Developer ID Application" certificate to sign for distribution,
# and NOTARY_PROFILE (see `xcrun notarytool store-credentials`) to notarize as well.
set -eu
cd "$(dirname "$0")/.."
. scripts/brand.env

grep -q "\"$BUNDLE_ID\"" Sources/LauncherKit/Brand.swift || { echo "brand.env and Brand.swift disagree" >&2; exit 1; }

swift build -c release --arch arm64
BIN=$(swift build -c release --arch arm64 --show-bin-path)
APP="dist/$APP_NAME.app"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$BIN/Launcher" "$APP/Contents/MacOS/$APP_NAME"
cp "$BIN/Cleaner" "$APP/Contents/Helpers/cleaner"
# Wine is Intel code, so what is loaded into it has to be as well.
shim() { clang -arch x86_64 -mmacosx-version-min=15.0 -O2 -dynamiclib -install_name "$1.dylib" "Shim/$1.c" -framework "$2" -o "$APP/Contents/Helpers/$1.dylib"; }
shim capture AudioToolbox
shim glsl OpenGL
sh scripts/x87.sh "$APP/Contents/Helpers"
# x87sidecar is an Arm program and gets the same libraries on its way, so each needs an Arm half. It is empty.
echo 'static int nothing __attribute__((unused));' > dist/empty.c
clang -arch arm64 -mmacosx-version-min=15.0 -dynamiclib dist/empty.c -o dist/empty.dylib
for s in capture glsl x87; do
  lipo -create "$APP/Contents/Helpers/$s.dylib" dist/empty.dylib -output dist/both.dylib
  mv dist/both.dylib "$APP/Contents/Helpers/$s.dylib"
done
rm dist/empty.c dist/empty.dylib
mkdir "$APP/Contents/Resources/engine-fixes"
cp -R Vendor/engine-fixes/x64 Vendor/engine-fixes/x32 Vendor/engine-fixes/ntdll.* Vendor/engine-fixes/patches Vendor/engine-fixes/*.txt Vendor/engine-fixes/ORIGIN.md "$APP/Contents/Resources/engine-fixes/"
strip -x "$APP/Contents/MacOS/$APP_NAME" "$APP/Contents/Helpers/cleaner"
cp -R Resources/Fonts Resources/scenes Resources/*.lproj Resources/mascot.png LICENSE THIRD-PARTY.md "$APP/Contents/Resources/"
cp Vendor/x87sidecar/LICENSE "$APP/Contents/Resources/x87sidecar-LICENSE.txt"

ICONSET=dist/AppIcon.iconset
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/art/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d Resources/art/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ru</string></array>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  <key>NSMicrophoneUsageDescription</key><string>Games use the microphone for voice chat.</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

if [ -n "${SIGN_IDENTITY:-}" ]; then
  set -- --options runtime --timestamp --sign "$SIGN_IDENTITY"
else
  set -- --sign -
fi
codesign --force "$@" "$APP/Contents/Helpers/cleaner"
codesign --force "$@" "$APP/Contents/Helpers/capture.dylib" "$APP/Contents/Helpers/glsl.dylib" "$APP/Contents/Helpers/x87.dylib"
codesign --force "$@" --entitlements scripts/x87.plist "$APP/Contents/Helpers/x87sidecar"
codesign --force "$@" --entitlements scripts/x87.plist "$APP/Contents/Helpers/softfault"
codesign --force "$@" "$APP/Contents/Resources/engine-fixes/ntdll.so"
codesign --force "$@" --entitlements scripts/entitlements.plist "$APP"
codesign --verify --strict "$APP"
if [ -n "${NOTARY_PROFILE:-}" ]; then
  # The app carries its own ticket, so its first start needs no internet connection.
  ditto -c -k --keepParent "$APP" dist/app.zip
  xcrun notarytool submit dist/app.zip --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm dist/app.zip
fi

# dmgbuild writes the window layout (background, icon positions) without driving Finder.
TOOLS=.build/dmgbuild
[ -x "$TOOLS/bin/dmgbuild" ] || { python3 -m venv "$TOOLS" && "$TOOLS/bin/pip" install -q "dmgbuild==2.0.0"; }
DMG="dist/$APP_NAME-$VERSION.dmg"
"$TOOLS/bin/dmgbuild" -s scripts/dmg.py -D "app=$APP" -D "name=$APP_NAME" "$APP_NAME" "$DMG" >/dev/null
if [ -n "${NOTARY_PROFILE:-}" ]; then
  codesign --timestamp --sign "$SIGN_IDENTITY" "$DMG"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi
# A second copy of the app on this Mac would make the clean-up watcher think the
# installed one was only moved. Keep it with KEEP_APP=1.
[ -n "${KEEP_APP:-}" ] || rm -rf "$APP"
echo "$DMG"

#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/.build/release"
DIST_DIR="$ROOT_DIR/dist"
FINAL_APP_DIR="$DIST_DIR/KotobaCore.app"
STAGING_DIR="$(mktemp -d /tmp/kotobacore-package.XXXXXX)"
APP_DIR="$STAGING_DIR/KotobaCore.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

trap 'rm -rf "$STAGING_DIR"' EXIT

swift build -c release --package-path "$ROOT_DIR"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BUILD_DIR/KotobaCore" "$MACOS_DIR/KotobaCore"
# Remove debug symbol paths before signing the distributable app. Release
# diagnostics can use separately retained symbols from the build directory.
strip -S "$MACOS_DIR/KotobaCore"
cp "$ROOT_DIR/Packaging/Info.plist" "$CONTENTS_DIR/Info.plist"

RESOURCE_BUNDLE="$BUILD_DIR/KotobaCore_KotobaCoreApp.bundle"
if [ -d "$RESOURCE_BUNDLE" ]; then
  cp -R "$RESOURCE_BUNDLE" "$RESOURCES_DIR/"
else
  echo "error: SwiftPM resource bundle was not produced" >&2
  exit 1
fi

if [ -d "$ROOT_DIR/Sources/KotobaCoreApp/Resources/ru.lproj" ]; then
  cp -R "$ROOT_DIR/Sources/KotobaCoreApp/Resources/ru.lproj" "$RESOURCES_DIR/"
fi

if [ -d "$ROOT_DIR/Sources/KotobaCoreApp/Resources/en.lproj" ]; then
  cp -R "$ROOT_DIR/Sources/KotobaCoreApp/Resources/en.lproj" "$RESOURCES_DIR/"
fi

if [ -f "$ROOT_DIR/Packaging/AppIcon.icns" ]; then
  cp "$ROOT_DIR/Packaging/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

chmod +x "$MACOS_DIR/KotobaCore"

if [ ! -f "$RESOURCES_DIR/KotobaCore_KotobaCoreApp.bundle/Contents/Resources/en.lproj/Localizable.strings" ] ||
   [ ! -f "$RESOURCES_DIR/KotobaCore_KotobaCoreApp.bundle/Contents/Resources/ru.lproj/Localizable.strings" ]; then
  echo "error: packaged app is missing localization resources" >&2
  exit 1
fi

# SwiftPM signs the executable before the .app resources exist. Sign the
# completed bundle so the added resources do not invalidate that signature.
xattr -cr "$APP_DIR"
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

mkdir -p "$DIST_DIR"
rm -rf "$FINAL_APP_DIR"
ditto --noextattr --noqtn "$APP_DIR" "$FINAL_APP_DIR"
codesign --verify --deep --strict "$FINAL_APP_DIR"

echo "$FINAL_APP_DIR"

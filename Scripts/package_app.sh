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

# Discard the unused SwiftPM-generated resource accessor and its build path.
swift build -c release --package-path "$ROOT_DIR" -Xlinker -dead_strip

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

# SwiftPM can emit either a flat resource bundle or a macOS-style bundle
# with Contents/Resources, depending on the toolchain.
PACKAGED_RESOURCE_BUNDLE="$RESOURCES_DIR/KotobaCore_KotobaCoreApp.bundle"
for language in en ru; do
  if [ ! -s "$PACKAGED_RESOURCE_BUNDLE/$language.lproj/Localizable.strings" ] &&
     [ ! -s "$PACKAGED_RESOURCE_BUNDLE/Contents/Resources/$language.lproj/Localizable.strings" ]; then
    echo "error: packaged resource bundle is missing $language localization" >&2
    exit 1
  fi
  if [ ! -s "$RESOURCES_DIR/$language.lproj/Localizable.strings" ]; then
    echo "error: app is missing $language localization" >&2
    exit 1
  fi
done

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

# Packaging

This directory contains the app bundle metadata, icon and asset catalog used by
the SwiftPM packaging script and Xcode project.

- Minimum macOS: 14.0
- Bundle identifier: `com.example.KotobaCore` (placeholder for local builds)
- Icon source: `Scripts/generate_app_icon.swift`
- Local app bundle: `Scripts/package_app.sh`
- Xcode project generator: `Scripts/generate_xcode_project.swift`

The icon is drawn using AppKit geometry without external artwork or fonts.
The local SwiftPM package has an ad-hoc signature. For distribution, choose a
bundle identifier under your control and configure your own signing and
notarization; do not commit personal signing credentials.

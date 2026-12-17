# KotobaCore

KotobaCore is a local-first Japanese learning app for macOS, built with SwiftUI. It combines spaced repetition (SRS), a personal dictionary, and structured reference material in one offline workspace.

## Who it is for

- Beginners learning hiragana, katakana, and their first words and kanji.
- JLPT learners from N5 to N1 who want a structured vocabulary and kanji review routine.
- Independent learners who prefer managing their own cards and studying without an account or internet connection.

## Features

- Spaced repetition for vocabulary and kanji, with scheduled reviews and progress tracking.
- 525 built-in starter vocabulary cards (125 for N5, 100 each for N4–N1), plus kanji cards and detailed readings, meanings, and examples.
- Searchable dictionary with custom entries, editing, filters, and archive support.
- Grammar reference, kana practice, and bilingual Japanese learning reference materials.
- English and Russian interface and learning content.
- Study statistics and session history.
- CSV import and export, local SQLite storage, and validated backup and restore.
- Offline use: no account, cloud service, or telemetry required.

The JLPT level assignments are unofficial study aids, not an official syllabus or a complete exam preparation course.

## Getting started

1. Install Xcode with a Swift 6 toolchain on macOS 14 or later.
2. Clone or download this repository from GitHub and open Terminal in the repository directory.
3. Run `swift run KotobaCore` to launch the app directly from source, or use `Scripts/package_app.sh` to create a local app bundle.
4. After packaging, open `dist/KotobaCore.app` in Finder. You can copy it to your Applications folder for future launches. The locally built bundle is ad-hoc signed, not notarized for external distribution.
5. Open the app, choose your study section and level, study new cards, and return regularly for scheduled reviews.

The default language setting is **System**: the interface and learning content use Russian on a Russian system and English otherwise. Choose **English** or **Русский** explicitly in Settings to override it.

No separate dictionary download or account registration is needed. The bundled learning content is installed locally on first launch.

## License and content

Project-authored code is licensed under the [MIT License](LICENSE). Learning
content uses separately licensed sources; see [third-party notices](THIRD_PARTY_NOTICES.md)
for attribution, licence terms and modifications.
The project-created app icon and two answer feedback tones are also available
under the MIT License. The icon is drawn by [generate_app_icon.swift](Scripts/generate_app_icon.swift)
without external images or fonts; the tones are synthesized by
[generate_feedback_sounds.py](Scripts/generate_feedback_sounds.py) without
recorded samples.

See [CONTRIBUTING.md](CONTRIBUTING.md) for development and checks.

## Requirements

- macOS 14+
- Swift Package Manager
- Xcode toolchain for building the SwiftUI app

Core checks run through the executable test runner.

## Build And Run

```sh
swift build
swift run KotobaCore
swift run KotobaCoreCoreTestRunner
```

To produce a local `.app` bundle from the SwiftPM release executable, signed
with an ad-hoc signature for local verification:

```sh
Scripts/package_app.sh
```

This is not a Developer ID signature or notarization for distribution. The
bundle is written to:

```text
dist/KotobaCore.app
```

The repository also contains a generated Xcode project:

```sh
swift Scripts/generate_xcode_project.swift
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project KotobaCore.xcodeproj \
  -scheme KotobaCore \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath /tmp/KotobaCoreXcodeReleaseBuild \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY= \
  build
```

The Xcode project has separate `KotobaCore` app and `KotobaCoreCore` framework targets.
It embeds `KotobaCoreCore.framework`, uses `Packaging/Info.plist`, and includes
`Packaging/AppIcon.icns`.

## Data Locations

Runtime data is stored under the user Application Support directory:

```text
~/Library/Application Support/KotobaCore/KotobaCore.sqlite
~/Library/Application Support/KotobaCore/Backups/
```

The MVP is local-only. It does not require network access and should not add telemetry or analytics.

## CSV

CSV export/import uses UTF-8 and an RFC4180-safe parser. The strict header is:

```csv
id,kanji,hiragana,translation,definition,level,part_of_speech,example_jp,example_ru,tags,card_type,is_user_added,source,status,review_count,correct_count,wrong_count,last_reviewed_at,next_review_at,ease_factor,interval_days,last_interval_days,lapses,streak,created_at,updated_at,is_archived
```

Import modes:

- User import: can add/update user records; cannot create new built-in records.
- Full restore CSV: can restore built-in/user records from a full export.

UI import flow is always: choose CSV, dry-run preview, confirm importing the same file. Real import creates an automatic backup first.

## Backup

Backup files are zip archives with extension:

```text
.kotobacore-backup.zip
```

Payload:

- `metadata.json`
- `database.sqlite`
- `resources_manifest.json`

Restore flow validates format version, schema compatibility, checksums, and SQLite readability before asking for confirmation. Restore creates a safety backup of the current database before replacing it.

## Built-In Dictionaries

The production dictionary resource must be:

```text
Sources/KotobaCoreApp/Resources/BuiltinDictionaries/builtin_dictionary.json
```

The vocabulary payload contains 125 N5 cards and 100 each for N4–N1. It is a starter selection, not an exhaustive JLPT list. The
app also installs the paired kanji cards and detail resources. Their sources,
licences and attribution are documented in [third-party notices](THIRD_PARTY_NOTICES.md).
See the [built-in dictionary notes](Sources/KotobaCoreApp/Resources/BuiltinDictionaries/README.md)
for resource details.

Validate the production dictionary before bundling it:

```sh
swift run KotobaCoreDictionaryTool validate Sources/KotobaCoreApp/Resources/BuiltinDictionaries/builtin_dictionary.json
CLANG_MODULE_CACHE_PATH=/tmp/KotobaCoreModuleCache swift Scripts/check_learning_data.swift
```

The content check verifies selected structural and consistency rules. Review
language quality and source rights when changing learning resources.

On launch, KotobaCore installs the bundled payload when `dictionaryVersion` differs from the value stored in SQLite metadata. Existing SRS progress, archive state, user words, sessions, answers, and overrides are preserved.

## Dev Seed

Debug builds expose a settings action that inserts a few user-added sample cards
for UI development. These records are tagged with `dev` and must not be treated
as the production JLPT dictionary.

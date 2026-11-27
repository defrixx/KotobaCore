# Contributing

KotobaCore is a local-first Japanese study app. macOS 14 or later and a Swift 6
toolchain with the macOS SDK are required. An Xcode installation is recommended
for the SwiftUI app.

Build and run the core checks before submitting changes:

```sh
swift build
swift run KotobaCoreCoreTestRunner
swift run KotobaCoreDictionaryTool validate Sources/KotobaCoreApp/Resources/BuiltinDictionaries/builtin_dictionary.json
swift Scripts/check_learning_data.swift
```

Run `swift run KotobaCore` to launch the app. The README describes packaging.
The core runner is an executable rather than an XCTest target.

Keep scheduling, persistence, CSV, import, and backup rules outside SwiftUI.
Add focused core checks when changing those behaviors. Preserve user data,
stable identifiers, migrations, and backup compatibility.

Do not submit personal study data, database files, credentials, or content
without a documented right to redistribute it. See THIRD_PARTY_NOTICES.md for the sources and licences of the bundled
learning content. Describe user-visible changes and checks in your pull request.

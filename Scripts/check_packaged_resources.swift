import Foundation

// Validate the SwiftPM-produced application without launching it or touching
// Application Support. The real app's resource resolver also uses Bundle.
let path = CommandLine.arguments.dropFirst().first ?? "dist/KotobaCore.app"
guard let app = Bundle(path: URL(fileURLWithPath: path).standardizedFileURL.path),
      let resourceURL = app.resourceURL,
      let resources = Bundle(url: resourceURL.appendingPathComponent("KotobaCore_KotobaCoreApp.bundle")) else {
    fatalError("Cannot locate packaged application or its SwiftPM resource bundle")
}
guard let executableURL = app.executableURL,
      let executable = try? Data(contentsOf: executableURL) else {
    fatalError("Cannot read packaged executable")
}
for prefix in ["/Users/", "/private/tmp/", "/tmp/"] {
    if executable.range(of: Data(prefix.utf8)) != nil {
        fatalError("Packaged executable contains an absolute build path prefix requiring review")
    }
}
let jsonNames = ["builtin_dictionary", "resources_manifest", "grammar_points", "kanji_cards", "kanji_details", "reference_ru", "reference_en"]
for name in jsonNames {
    guard let url = resources.url(forResource: name, withExtension: "json"),
          let data = try? Data(contentsOf: url),
          (try? JSONSerialization.jsonObject(with: data)) != nil else {
        fatalError("Missing or invalid JSON resource: \(name)")
    }
}
let licenseNames = ["EDRDG-license", "JMdict-DTD-documentation", "KANJIDIC2-DTD-documentation", "KANJIDIC2-overview", "THIRD_PARTY_NOTICES", "CC-BY-SA-4.0", "KotobaCore-MIT"]
for name in licenseNames {
    guard let url = resources.url(forResource: name, withExtension: "txt"),
          let data = try? Data(contentsOf: url), !data.isEmpty else {
        fatalError("Missing or empty licence document: \(name)")
    }
}
for language in ["ru", "en"] {
    guard let url = resources.url(forResource: language, withExtension: "lproj"),
          let localized = Bundle(url: url) else {
        fatalError("Missing localization: \(language)")
    }
    let value = localized.localizedString(forKey: "loading.starting", value: nil, table: nil)
    guard !value.isEmpty, value != "loading.starting" else {
        fatalError("Missing loading text in localization: \(language)")
    }
}
print("PASS packaged resource bundle: 7 JSON files, 7 licence documents, ru/en localization")

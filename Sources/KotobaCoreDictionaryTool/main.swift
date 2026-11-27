import Foundation
import KotobaCoreCore

enum DictionaryTool {
    static func main() -> Int32 {
        let arguments = CommandLine.arguments.dropFirst()
        guard let command = arguments.first else {
            printUsage()
            return 0
        }

        switch command {
        case "help", "--help", "-h":
            printUsage()
            return 0
        case "validate":
            guard arguments.count == 2, let path = arguments.dropFirst().first else {
                printUsage()
                return 2
            }
            return validate(path: path)
        default:
            printUsage()
            return 2
        }
    }

    private static func validate(path: String) -> Int32 {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let payload = try BuiltinDictionaryLoader.loadPayload(from: data)
            print("OK builtin dictionary \(payload.dictionaryVersion)")
            print("created_at: \(DateCoding.string(from: payload.createdAt))")
            for level in JLPTLevel.allCases {
                let count = payload.words.filter { $0.level == level }.count
                print("\(level.rawValue): \(count)")
            }
            return 0
        } catch {
            print("Invalid built-in dictionary: \(error)")
            return 1
        }
    }

    private static func printUsage() {
        print("Usage: swift run KotobaCoreDictionaryTool validate <builtin_dictionary.json>")
    }
}

exit(DictionaryTool.main())

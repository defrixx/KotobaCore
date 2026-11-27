import Foundation

public enum CSVError: Error, CustomStringConvertible, Equatable {
    case unterminatedQuotedField
    case invalidQuote(row: Int, column: Int)
    case emptyInput

    public var description: String {
        switch self {
        case .unterminatedQuotedField:
            "Unterminated quoted field."
        case let .invalidQuote(row, column):
            "Invalid quote at row \(row), column \(column)."
        case .emptyInput:
            "CSV is empty."
        }
    }
}

public enum CSVParser {
    public static func parse(_ input: String) throws -> [[String]] {
        guard !input.isEmpty else { throw CSVError.emptyInput }

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var isQuoted = false
        var rowIndex = 1
        var columnIndex = 1
        var index = input.startIndex

        while index < input.endIndex {
            let character = input[index]

            if isQuoted {
                if character == "\"" {
                    let next = input.index(after: index)
                    if next < input.endIndex, input[next] == "\"" {
                        field.append("\"")
                        index = input.index(after: next)
                        continue
                    } else {
                        isQuoted = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"":
                    if field.isEmpty {
                        isQuoted = true
                    } else {
                        throw CSVError.invalidQuote(row: rowIndex, column: columnIndex)
                    }
                case ",":
                    row.append(field)
                    field = ""
                    columnIndex += 1
                case "\n":
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                    rowIndex += 1
                    columnIndex = 1
                case "\r":
                    let next = input.index(after: index)
                    if next < input.endIndex, input[next] == "\n" {
                        row.append(field)
                        rows.append(row)
                        row = []
                        field = ""
                        rowIndex += 1
                        columnIndex = 1
                        index = next
                    } else {
                        row.append(field)
                        rows.append(row)
                        row = []
                        field = ""
                        rowIndex += 1
                        columnIndex = 1
                    }
                default:
                    field.append(character)
                }
            }

            index = input.index(after: index)
        }

        guard !isQuoted else { throw CSVError.unterminatedQuotedField }

        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }

        return rows
    }

    public static func write(rows: [[String]]) -> String {
        rows
            .map { row in row.map(escape).joined(separator: ",") }
            .joined(separator: "\n")
    }

    private static func escape(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }
}

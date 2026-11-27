import Foundation

public enum DateCoding {
    public static func string(from date: Date) -> String {
        makeFormatter().string(from: date)
    }

    public static func date(from string: String) -> Date? {
        makeFormatter().date(from: string)
    }

    private static func makeFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}

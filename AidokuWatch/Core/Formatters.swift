import Foundation

enum Format {
    static func relativeDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    static func bytes(_ value: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useMB, .useGB, .useKB]
        return formatter.string(fromByteCount: value)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds > 0 else { return "0m" }
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m" }
        return "<1m"
    }

    static func chapter(_ number: Float?) -> String {
        guard let number = number else { return "Chapter" }
        if number == number.rounded() { return "Chapter \(Int(number))" }
        return String(format: "Chapter %.1f", number)
    }

    static func page(_ page: Int, of total: Int) -> String {
        guard total > 0 else { return "Page \(page + 1)" }
        return "\(page + 1) / \(total)"
    }
}

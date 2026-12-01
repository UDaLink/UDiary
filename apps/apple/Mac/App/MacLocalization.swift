import Foundation

/// Localization helper shared by the macOS views. The macOS target reuses the
/// same Localizable.strings files as iOS.
func mLocalized(_ key: String, _ fallback: String) -> String {
    let value = String(localized: String.LocalizationValue(key))
    return value == key ? fallback : value
}

enum MacDateText {
    static func list(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("MMMdEEE")
        return formatter.string(from: date)
    }

    static func full(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }

    static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = .current
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func trashRemaining(_ deletedAt: Date, retention: Int = 30) -> Int {
        let days = retention - Calendar.current.dateComponents([.day], from: deletedAt, to: Date()).day!
        return max(0, days)
    }
}

enum MacAppInfo {
    static var version: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

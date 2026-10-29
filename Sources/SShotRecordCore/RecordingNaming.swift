import Foundation

public enum RecordingFormat: String, Sendable {
    case mp4
    case gif

    public var fileExtension: String { rawValue }
}

public enum RecordingFileNamer {
    /// Same `S-Shot yyyy-MM-dd HH.mm.ss` stem and ` (n)` collision suffix as screenshots (FR-13).
    public static func fileName(date: Date, format: RecordingFormat, existing: Set<String>,
                                timeZone: TimeZone = .current) -> String {
        let stem = "S-Shot " + date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            timeZone: timeZone, calendar: Calendar(identifier: .gregorian)))
        let ext = format.fileExtension
        var candidate = "\(stem).\(ext)"
        var n = 2
        while existing.contains(candidate) {
            candidate = "\(stem) (\(n)).\(ext)"
            n += 1
        }
        return candidate
    }
}

public enum RecordingText {
    /// Card badge: `mm:ss`, or `h:mm:ss` from one hour.
    public static func duration(_ seconds: Double) -> String {
        let total = seconds.isFinite && seconds > 0 ? Int(seconds.rounded()) : 0
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

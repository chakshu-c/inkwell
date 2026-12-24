import Foundation

public enum CSVExport {
    /// One row per session, ready for Numbers, Excel or Google Sheets.
    public static func text(
        sessions: [StudySession],
        subjectName: (UUID) -> String,
        timeZone: TimeZone = .current
    ) -> String {
        let date = formatter("yyyy-MM-dd", timeZone)
        let time = formatter("HH:mm", timeZone)
        var rows = ["Date,Start,End,Subject,Working on,How it went,Minutes,Planned minutes,Added by hand"]
        for session in sessions {
            rows.append([
                date.string(from: session.start),
                time.string(from: session.start),
                time.string(from: session.end),
                field(subjectName(session.subjectID)),
                field(session.aim ?? ""),
                session.outcome.map(word) ?? "",
                minutes(session.seconds),
                session.plannedSeconds.map(minutes) ?? "",
                session.addedByHand ? "yes" : "no",
            ].joined(separator: ","))
        }
        return rows.joined(separator: "\r\n") + "\r\n"
    }

    private static func word(_ outcome: Outcome) -> String {
        switch outcome {
        case .done: return "done"
        case .partly: return "some of it"
        case .notYet: return "not yet"
        }
    }

    private static func minutes(_ seconds: TimeInterval) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), seconds / 60)
    }

    private static func field(_ text: String) -> String {
        // A leading =, +, - or @ would be run as a formula by spreadsheets.
        let safe = text.first.map { "=+-@\t\r".contains($0) } == true ? "'" + text : text
        guard safe.contains(where: { ",\"\r\n".contains($0) }) else { return safe }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func formatter(_ format: String, _ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}

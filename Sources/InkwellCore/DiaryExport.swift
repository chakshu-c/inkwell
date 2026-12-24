import Foundation

public enum DiaryExport {
    /// The diary as plain text, a day at a time, oldest first.
    public static func text(days: [DiaryDay], subjectName: (UUID) -> String, timeZone: TimeZone = .current) -> String {
        let date = formatter(.full, .none, timeZone), time = formatter(.none, .short, timeZone)
        return days.filter { !$0.entries.isEmpty || !$0.note.isEmpty }.map { day in
            var lines = [date.string(from: day.day)]
            for entry in day.entries {
                let subject = subjectName(entry.subjectID), length = TimeText.amount(entry.seconds)
                let what = entry.aim.map { "\($0) (\(subject), \(length))" } ?? "\(subject) (\(length))"
                lines.append("\(time.string(from: entry.start))  \(what)" + (entry.outcome.map { ": \(word($0))" } ?? ""))
            }
            if !day.note.isEmpty { lines += ["", day.note] }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n\n") + "\n"
    }

    private static func word(_ outcome: Outcome) -> String {
        switch outcome {
        case .done: return "done"
        case .partly: return "some of it"
        case .notYet: return "not yet"
        }
    }

    private static func formatter(_ date: DateFormatter.Style, _ time: DateFormatter.Style, _ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = date
        formatter.timeStyle = time
        formatter.timeZone = timeZone
        return formatter
    }
}

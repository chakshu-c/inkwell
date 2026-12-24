import Foundation

/// Times written the way the app shows them.
public enum TimeText {
    /// 24:59, or 1:24:59 from an hour up.
    public static func clock(_ seconds: Int) -> String {
        let (h, m, s) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 1h 40m, 25m, 2h, or 0m.
    public static func amount(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.down))
        let (h, m) = (minutes / 60, minutes % 60)
        if h == 0 { return minutes == 0 && seconds >= 1 ? "under 1m" : "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// "1 hour 40 minutes", for VoiceOver.
    public static func spoken(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = seconds < 60 ? [.second] : [.hour, .minute]
        return formatter.string(from: seconds) ?? amount(seconds)
    }
}

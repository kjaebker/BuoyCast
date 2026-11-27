import Foundation

/// Number formats matching the dashboard (dashboard/src/lib/format.ts).
enum Format {
    /// Seconds per 500 m as M:SS, or "--:--".
    static func pace(_ seconds: Double?) -> String {
        guard let s = seconds, s.isFinite, s > 0, s < 3600 else { return "--:--" }
        let whole = Int(s.rounded())
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    /// Elapsed time as M:SS or H:MM:SS.
    static func time(_ seconds: Int?) -> String {
        guard let s = seconds, s >= 0 else { return "--:--" }
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// Whole metres with a thousands separator: "1,842".
    static func meters(_ m: Double?) -> String {
        guard let m, m.isFinite, m >= 0 else { return "--" }
        return Int(m.rounded(.down)).formatted(.number.grouping(.automatic))
    }

    static func whole(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "--" }
        return String(Int(v.rounded()))
    }

    static func whole(_ v: Int?) -> String { v.map(String.init) ?? "--" }
}

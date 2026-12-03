import Foundation

/// One uninterrupted stretch of battery drain.
struct Session: Codable {
    var start: Date, end: Date
    var startLevel: Int, endLevel: Int
    var mode: Int?

    var hours: Double { end.timeIntervalSince(start) / 3600 }
    var drop: Int { startLevel - endLevel }
    /// Short or flat sessions are too noisy to count.
    var counts: Bool { hours >= 1.0 / 6 && drop >= 3 }
}

struct History {
    private(set) var sessions: [Session] = []
    /// False once a session is finished, so the next reading starts a new one.
    private var open = false
    let file: URL

    init(file: URL) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode([Session].self, from: data) {
            sessions = saved
        } else {
            // Keep an unreadable file instead of overwriting it.
            try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable"))
        }
    }

    mutating func record(level: Int, mode: Int?, now: Date = Date()) {
        // Charging, a mode change or a gap (sleep) ends the session.
        if open, let last = sessions.last, level <= last.endLevel, mode == last.mode, now.timeIntervalSince(last.end) <= 300 {
            sessions[sessions.count - 1].end = now
            sessions[sessions.count - 1].endLevel = level
        } else {
            finish()
            sessions.append(Session(start: now, end: now, startLevel: level, endLevel: level, mode: mode))
            open = true
        }
        save()
    }

    mutating func finish() {
        if open, let last = sessions.last, !last.counts { sessions.removeLast() }
        open = false
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(sessions).write(to: file, options: .atomic)
    }

    /// Listening hours a full charge would last at the drain seen in these sessions.
    static func fullChargeHours(_ sessions: [Session]) -> Double? {
        let used = sessions.filter(\.counts)
        let drop = used.reduce(0) { $0 + $1.drop }
        guard drop > 0 else { return nil }
        return used.reduce(0) { $0 + $1.hours } / Double(drop) * 100
    }

    /// Minutes left at this level, going by past sessions in the same noise mode.
    func minutesLeft(level: Int, mode: Int?) -> Int? {
        let recent = sessions.filter { $0.mode == mode && $0.counts }.suffix(20)
        return Self.fullChargeHours(Array(recent)).map { Int($0 * 60 * Double(level) / 100) }
    }

    /// One value per day that has data, oldest first, for the last `count` such days.
    func daily(count: Int = 14, calendar: Calendar = .current) -> [(day: Date, hours: Double)] {
        let days = Dictionary(grouping: sessions.filter(\.counts)) { calendar.startOfDay(for: $0.start) }
        return days.keys.sorted().suffix(count).compactMap { day in
            Self.fullChargeHours(days[day] ?? []).map { (day, $0) }
        }
    }

    /// Last 7 days against everything before.
    func trend(now: Date = Date()) -> (week: Double?, earlier: Double?) {
        let cutoff = now.addingTimeInterval(-7 * 86400)
        return (Self.fullChargeHours(sessions.filter { $0.start >= cutoff }),
                Self.fullChargeHours(sessions.filter { $0.start < cutoff }))
    }
}

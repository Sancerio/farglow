import Foundation

/// How much of today's free time is left. Only time spent connected counts.
struct FreeTime: Codable, Equatable {
    static let daily: TimeInterval = 30 * 60
    static let extra: TimeInterval = 5 * 60

    private(set) var day: String
    private(set) var used: TimeInterval = 0
    private(set) var hasTakenExtra = false

    init(on date: Date, calendar: Calendar = .current) {
        day = Self.day(of: date, in: calendar)
    }

    var remaining: TimeInterval { max(Self.daily + (hasTakenExtra ? Self.extra : 0) - used, 0) }
    var isOver: Bool { remaining <= 0 }

    /// Starts again when the date changes, in either direction, so a clock that was
    /// wrong for a moment can't lock anyone out for longer than a day.
    mutating func refresh(on date: Date, calendar: Calendar = .current) {
        if day != Self.day(of: date, in: calendar) { self = FreeTime(on: date, calendar: calendar) }
    }

    mutating func use(_ seconds: TimeInterval) {
        used += max(seconds, 0)
    }

    /// Time to finish what you were doing, once a day unless `again` is set.
    mutating func takeExtra(again: Bool = false) {
        guard !hasTakenExtra || again, isOver else { return }
        hasTakenExtra = true
        used = min(used, Self.daily)
    }

    private static func day(of date: Date, in calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}

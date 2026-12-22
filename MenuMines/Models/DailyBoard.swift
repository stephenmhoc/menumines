import Foundation

extension Calendar {
    /// The calendar every puzzle day is counted in, so all players share one day boundary.
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}

/// Computes a deterministic seed from a date using UTC timezone.
/// Formula: year * 10000 + month * 100 + day
/// Example: 2024-03-15 -> 20240315
func seedFromDate(_ date: Date) -> Int64 {
    let calendar = Calendar.utc
    let year = calendar.component(.year, from: date)
    let month = calendar.component(.month, from: date)
    let day = calendar.component(.day, from: date)
    return Int64(year * 10000 + month * 100 + day)
}

/// Converts a deterministic seed (YYYYMMDD) into a UTC date at the start of day.
func dateFromSeed(_ seed: Int64) -> Date? {
    let components = DateComponents(
        year: Int(seed / 10000),
        month: Int((seed / 100) % 100),
        day: Int(seed % 100)
    )
    return Calendar.utc.date(from: components)
}

import Foundation

/// Offline moon phase for the Peat Block (#70, D24): no network, accurate to about a day (mean synodic month).
enum MoonPhase {
    /// A mean new moon (2000-01-06 14:24 UTC) and the mean synodic month.
    private static let referenceNewMoon = 947_182_440.0
    private static let synodicMonth = 29.530_588_861 * 86_400

    /// Days from the mean full moon to `date`'s local noon (negative before it).
    private static func daysFromFullMoon(onDayOf date: Date, calendar: Calendar) -> Double {
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        var age = (noon.timeIntervalSince1970 - referenceNewMoon).truncatingRemainder(dividingBy: synodicMonth)
        if age < 0 { age += synodicMonth }
        return (age - synodicMonth / 2) / 86_400
    }

    /// The local date is the full-moon date or the day before or after it (3 days), and the local hour is 18...05.
    static func isFullMoonNight(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        guard hour >= 18 || hour < 6 else { return false }
        return abs(daysFromFullMoon(onDayOf: date, calendar: calendar)) <= 1.5
    }
}

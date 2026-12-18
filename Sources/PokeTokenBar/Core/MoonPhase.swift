import Foundation

/// Offline full moon for the Peat Block (#70, D24): no network. The instant of each full moon is Meeus' algorithm
/// (Astronomical Algorithms ch. 49, main periodic terms; the planetary terms are left out, so the error stays within a few minutes).
enum MoonPhase {
    private static func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }

    /// The full moon with lunation number `k + 0.5` (k = 0 is the one in January 2000), as a Date (UTC instant).
    static func fullMoon(k n: Int) -> Date {
        let k = Double(n) + 0.5
        let t = k / 1236.85
        let jde = 2_451_550.097_66 + 29.530_588_861 * k + 0.000_154_37 * t * t - 0.000_000_150 * t * t * t + 0.000_000_000_73 * t * t * t * t
        let e = 1 - 0.002_516 * t - 0.000_007_4 * t * t
        let m = rad(2.5534 + 29.105_356_70 * k - 0.000_001_4 * t * t - 0.000_000_11 * t * t * t)
        let mp = rad(201.5643 + 385.816_935_28 * k + 0.010_758_2 * t * t + 0.000_012_38 * t * t * t - 0.000_000_058 * t * t * t * t)
        let f = rad(160.7108 + 390.670_502_84 * k - 0.001_611_8 * t * t - 0.000_002_27 * t * t * t + 0.000_000_011 * t * t * t * t)
        let om = rad(124.7746 - 1.563_755_88 * k + 0.002_067_2 * t * t + 0.000_002_15 * t * t * t)
        let corr = -0.40614 * sin(mp) + 0.17302 * e * sin(m) + 0.01614 * sin(2 * mp) + 0.01043 * sin(2 * f)
            + 0.00734 * e * sin(mp - m) - 0.00515 * e * sin(mp + m) + 0.00209 * e * e * sin(2 * m)
            - 0.00111 * sin(mp - 2 * f) - 0.00057 * sin(mp + 2 * f) + 0.00056 * e * sin(2 * mp + m)
            - 0.00042 * sin(3 * mp) + 0.00042 * e * sin(m + 2 * f) + 0.00038 * e * sin(m - 2 * f)
            - 0.00024 * e * sin(2 * mp - m) - 0.00017 * sin(om) - 0.00007 * sin(mp + 2 * m)
            + 0.00004 * sin(2 * mp - 2 * f) + 0.00004 * sin(3 * m) + 0.00003 * sin(mp + m - 2 * f)
            + 0.00003 * sin(2 * mp + 2 * f) - 0.00003 * sin(mp + m + 2 * f) + 0.00003 * sin(mp - m + 2 * f)
            - 0.00002 * sin(mp - m - 2 * f) - 0.00002 * sin(3 * mp + m) + 0.00002 * sin(4 * mp)
        let year = 2000 + k / 12.3685
        let deltaT = 62.92 + 0.322_17 * (year - 2000) + 0.005_589 * (year - 2000) * (year - 2000)   // TT - UT in seconds, valid ~2005-2050
        return Date(timeIntervalSince1970: (jde + corr - 2_440_587.5) * 86_400 - deltaT)
    }

    /// The local date is the true full-moon date or the day before or after it (3 days), and the local hour is 18...05.
    static func isFullMoonNight(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        guard hour >= 18 || hour < 6 else { return false }
        let center = Int(((date.timeIntervalSince1970 - 946_728_000) / (365.25 * 86_400) * 12.3685).rounded())
        let today = calendar.startOfDay(for: date)
        return (center - 2...center + 2).contains { n in
            let day = calendar.startOfDay(for: fullMoon(k: n))
            return abs(calendar.dateComponents([.day], from: day, to: today).day ?? 99) <= 1
        }
    }
}

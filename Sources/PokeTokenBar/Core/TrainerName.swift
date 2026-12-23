import Foundation

/// The player's trainer name (#100, D52): shown to nearby Macs and stored as the original trainer of what they trade away.
/// Lives in the app settings (like the trade device ID), not in the save.
enum TrainerName {
    static let maxLength = 24
    private static let key = "trainerName"

    /// The Mac's name, looked up once per process: `Host.current()` can stall, so no render path may call it repeatedly.
    static let hostName: String = {
        let name = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        return name.isEmpty ? "Mac" : name
    }()

    /// Trimmed and cut to `maxLength` characters; empty or nil gives `fallback`.
    static func normalized(_ raw: String?, fallback: String) -> String {
        let trimmed = String((raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
        return trimmed.isEmpty ? fallback : trimmed
    }

    static func current(defaults: UserDefaults, hostName: String) -> String {
        normalized(defaults.string(forKey: key), fallback: hostName)
    }

    /// The saved name as typed (normalized), "" when none: what the settings field shows, so an unset name keeps following the Mac name.
    static func stored(defaults: UserDefaults) -> String {
        normalized(defaults.string(forKey: key), fallback: "")
    }

    static func set(_ raw: String, defaults: UserDefaults) {
        defaults.set(normalized(raw, fallback: ""), forKey: key)
    }
}

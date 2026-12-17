/// The six main-series experience groups, reduced to what the game needs: how many tokens one level costs.
/// Totals to Lv.100 come from the decided per-level amounts (D21), not from the main-series curves.
enum ExperienceGroup: String, CaseIterable, Sendable {
    case erratic, fast, mediumFast, mediumSlow, slow, fluctuating

    /// Tokens per level at difficulty 1.0 and no repeat boost.
    var tokensPerLevel: Int {
        switch self {
        case .erratic:     return 22_000_000
        case .fast:        return 29_000_000
        case .mediumFast:  return 37_000_000
        case .mediumSlow:  return 39_000_000
        case .slow:        return 46_000_000
        case .fluctuating: return 60_000_000
        }
    }
}

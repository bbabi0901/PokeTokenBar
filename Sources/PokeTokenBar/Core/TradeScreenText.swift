import Foundation

/// What the trade screen's result page shows (#102). `received.species` = what it is now (nil = egg);
/// `evolvedFrom` = the species before the arrival evolution.
enum TradeScreenResult: Equatable, Sendable {
    case received(id: String, species: Int?, evolvedFrom: Int?)
    case cancelled(TradeCancelReason)
    /// The link died after this side journaled its commit.
    case interrupted
    case recovered(applied: Bool)

    /// `name` = the received individual's shown name (ignored by the other cases).
    func title(in l: L, name: String) -> String {
        switch self {
        case .received(_, _, let from): from == nil ? l.tradeReceivedTitle(name) : l.tradeEvolvedTitle(name)
        case .cancelled: l.tradeCancelledTitle
        case .interrupted: l.tradeInterruptedTitle
        case .recovered(let applied): applied ? l.tradeRecoveredTitle : l.tradeSettledTitle
        }
    }

    /// `fromName` = the received individual's species name before the arrival evolution.
    func detail(in l: L, name: String, fromName: String? = nil) -> String? {
        switch self {
        case .received(_, _, let from): from == nil ? nil : fromName.map { l.tradeEvolvedDetail(name, from: $0) } ?? l.tradeEvolvedDetail(name)
        case .cancelled(let reason): l.tradeCancelReason(reason)
        case .interrupted: l.tradeInterruptedDetail
        case .recovered(let applied): applied ? l.tradeRecoveredDetail : l.tradeSettledDetail
        }
    }
}

/// A one-line note on the list after a request that did not lead to a table.
enum TradeScreenNotice: Equatable, Sendable {
    case declined, connectionFailed

    func text(in l: L) -> String {
        switch self {
        case .declined: l.tradeDeclinedNotice
        case .connectionFailed: l.tradeConnectionFailedNotice
        }
    }
}

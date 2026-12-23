import SwiftUI

/// The trade screen that replaces the Box tab's content (#102, D53): the lobby, the table or the result, by `model.phase`.
@MainActor
struct TradeScreenView: View {
    let store: CompanionStore
    let model: TradeScreenModel
    var spriteStore: SpriteStore = .shared
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch model.phase {
            case .table, .trading: TradeTableView(store: store, model: model, spriteStore: spriteStore, onBack: onBack)
            case .result(let result): TradeResultView(store: store, model: model, result: result, spriteStore: spriteStore)
            default: TradeLobbyView(store: store, model: model, onBack: onBack)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 520, alignment: .top)
    }
}

/// Screen title row (28pt, same height as the box header): optional back chevron, title, a trailing caption.
@MainActor
struct TradeTitleRow: View {
    let title: String
    var trailing: String?
    var onBack: (() -> Void)?
    var backLabel = ""

    var body: some View {
        HStack(spacing: 6) {
            if let onBack {
                Button(action: onBack) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                        Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(backLabel)
            } else {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let trailing { Text(trailing).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
        }
        .frame(height: 28)
    }
}

/// The nearby list: request banner, record notice, peers (or the empty hint).
@MainActor
struct TradeLobbyView: View {
    let store: CompanionStore
    let model: TradeScreenModel
    let onBack: () -> Void

    var body: some View {
        let l = store.l
        VStack(alignment: .leading, spacing: 10) {
            TradeTitleRow(title: l.tradeTitle, trailing: model.trainerName, onBack: onBack, backLabel: l.back)
            if case .incoming(let peer) = model.phase { requestBanner(peer, l) }
            if model.localNetworkDenied { deniedBanner(l) }
            if model.hasPendingTrade { journalBanner(l) }
            if let notice = model.notice {
                Text(notice.text(in: l)).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(l.tradeSearching).font(.caption).foregroundStyle(.secondary)
            }
            if model.peers.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "desktopcomputer.trianglebadge.exclamationmark").font(.system(size: 28)).foregroundStyle(.tertiary)
                    Text(l.tradeNoPeers).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
                    Text(l.tradeNoPeersHint).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 28)
            } else {
                VStack(spacing: 4) { ForEach(model.peers) { peerRow($0, l) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func peerRow(_ peer: TradePeer, _ l: L) -> some View {
        let waiting = model.phase == .requesting(peer)
        return HStack(spacing: 8) {
            Image(systemName: "desktopcomputer").font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(peer.displayName).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                if waiting { Text(l.tradeWaitingAccept).font(.caption2).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 4)
            if waiting {
                ProgressView().controlSize(.small)
                Button(l.cancel) { model.cancelRequest() }.buttonStyle(.bordered).controlSize(.small).fixedSize()
            } else {
                Button(l.tradeRequest) { model.request(peer) }
                    .buttonStyle(.bordered).controlSize(.small).fixedSize().disabled(!model.canRequest(peer))
            }
        }
        .padding(.horizontal, 8).frame(height: 44)
        .background(Color.secondary.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func requestBanner(_ peer: TradePeer, _ l: L) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(l.tradeIncoming(peer.displayName)).font(.caption).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button(l.tradeDecline) { model.decline() }.buttonStyle(.bordered).controlSize(.small)
                Button(l.tradeAccept) { model.accept() }.buttonStyle(.borderedProminent).controlSize(.small)
            }
        }
        .padding(8).background(Color.accentColor.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func deniedBanner(_ l: L) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                Text(l.localNetworkDeniedNotice).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(l.localNetworkOpenSettings) { NSWorkspace.shared.open(TradeScreenModel.localNetworkSettingsURL) }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(8).background(Color.orange.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func journalBanner(_ l: L) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                Text(model.isConfirmingClear ? l.tradeClearAsk : l.tradeJournalNotice).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer()
                if model.isConfirmingClear {
                    Button(l.cancel) { model.cancelClearPendingTrade() }.buttonStyle(.bordered).controlSize(.small)
                    Button { model.clearPendingTrade() } label: { Text(l.tradeClearYes).foregroundStyle(.red) }
                        .buttonStyle(.bordered).controlSize(.small)
                } else {
                    Button { model.askClearPendingTrade() } label: { Text(l.tradeClearRecord).foregroundStyle(.red) }
                        .buttonStyle(.bordered).controlSize(.small)
                }
            }
        }
        .padding(8).background(Color.orange.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

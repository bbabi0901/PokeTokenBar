import SwiftUI

extension ItemIconView {
    /// The icon of a holdable entry (an evolution item or a Mega Stone).
    init(held entry: ShopEntry, size: CGFloat) {
        switch entry {
        case .evolutionItem(let item): self.init(item: item, size: size)
        case .megaStone(let stone): self.init(spriteName: stone.spriteName, fallbackEmoji: "💎", size: size)
        default: self.init(spriteName: nil, fallbackEmoji: "💎", size: size)
        }
    }
}

/// The held item's small icon on a sprite's bottom right corner. With an action it opens the window.
@MainActor
struct HeldItemBadge: View {
    let entry: ShopEntry
    let name: String
    var action: (() -> Void)? = nil

    var body: some View {
        if let action {
            Button(action: action) { icon }
                .buttonStyle(.plain)
                .help(name)
                .accessibilityLabel(name)
        } else {
            // Without an action the click belongs to the cell underneath.
            icon.allowsHitTesting(false).accessibilityElement().accessibilityLabel(name)
        }
    }

    private var icon: some View {
        ItemIconView(held: entry, size: 13)
            .id(entry)   // the icon view keeps its loaded image
            .frame(width: 17, height: 17)
            .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(Circle().strokeBorder(Color.secondary.opacity(0.4), lineWidth: 0.5))
            .contentShape(Circle())
    }
}

/// The held-item window of one individual (D66): what it holds, its switches, give and take back.
@MainActor
struct HeldItemWindowView: View {
    let store: CompanionStore
    let instanceID: String
    let onClose: () -> Void
    @State private var choosing = false

    var body: some View {
        if let window = HeldItemWindow(store: store, instanceID: instanceID) {
            card(window)
        }
    }

    private func card(_ window: HeldItemWindow) -> some View {
        let l = store.l
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.individualLabel(instanceID)).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l.close)
            }
            HStack(alignment: .top, spacing: 8) {
                if let item = window.item { ItemIconView(held: item, size: 36).id(item) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(window.title).font(.callout.weight(.semibold))
                    if let detail = window.detail {
                        Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let mega = window.mega {
                switchRow(mega.title, isOn: mega.isOn) { on in
                    if on { store.megaEvolve(instanceID, to: mega.entry) } else { store.revertMega(instanceID) }
                }
            }
            if let soup = window.maxSoup { soupRow(soup) }
            if choosing {
                picker(window)
            } else if !window.isPromised {
                HStack {
                    Button(window.giveTitle) { choosing = true }
                    Spacer(minLength: 4)
                    if let takeBack = window.takeBackTitle {
                        Button(takeBack) { store.takeBackItem(from: instanceID) }
                    }
                }
                .buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 280)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(radius: 10)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .task(id: window.item) {
            if case .evolutionItem(let item) = window.item { await store.loadItemText(itemName: item.rawValue) }
        }
    }

    private func switchRow(_ title: String, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        HStack {
            Text(title).font(.callout)
            Spacer()
            Toggle(title, isOn: Binding(get: { isOn }, set: set))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }

    @ViewBuilder
    private func soupRow(_ soup: HeldItemWindow.MaxSoup) -> some View {
        switch soup {
        case .feed(let button):
            HStack(spacing: 6) {
                ItemIconView(spriteName: Gigantamax.soupSpriteName, fallbackEmoji: "🍲", size: 22)
                Text(store.shopEntryName(.maxSoup)).font(.callout)
                Spacer()
                Button(button) { store.feedMaxSoup(to: instanceID) }.buttonStyle(.bordered).controlSize(.small)
            }
        case .gigantamax(let isOn):
            switchRow(store.l.partyGigantamax, isOn: isOn) { on in
                if !on {
                    store.revertGigantamax(instanceID)
                } else if let entry = store.state.gigantamaxOption(forIndividual: instanceID) {
                    store.gigantamax(instanceID, to: entry)
                }
            }
        case .unavailable(let note):
            Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func picker(_ window: HeldItemWindow) -> some View {
        HStack(alignment: .top) {
            if let nothing = window.nothingToGive {
                Text(nothing).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(store.l.cancel) { choosing = false }.buttonStyle(.borderless).controlSize(.small)
        }
        if !window.holdable.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(window.holdable, id: \.self) { entry in
                        Button { give(entry) } label: {
                            HStack(spacing: 6) {
                                ItemIconView(held: entry, size: 16)
                                Text(store.shopEntryName(entry)).font(.caption).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }
                }
                .reservesScrollerLane()
            }
            .frame(height: min(150, CGFloat(window.holdable.count) * 26))
        }
    }

    private func give(_ entry: ShopEntry) {
        choosing = false
        switch entry {
        case .evolutionItem(let item): store.giveItem(item, to: instanceID)
        case .megaStone(let stone): store.giveMegaStone(stone, to: instanceID)
        default: break
        }
    }
}

// MARK: hosting

/// A screen asks for the window; the popover draws it over everything, so the layout underneath never moves.
struct HeldItemWindowRequest: Equatable, Sendable {
    let instanceID: String
    let close: @MainActor @Sendable () -> Void
    static func == (a: Self, b: Self) -> Bool { a.instanceID == b.instanceID }
}

private struct HeldItemWindowKey: PreferenceKey {
    static let defaultValue: HeldItemWindowRequest? = nil
    static func reduce(value: inout HeldItemWindowRequest?, nextValue: () -> HeldItemWindowRequest?) {
        value = value ?? nextValue()
    }
}

extension View {
    func heldItemWindow(_ instanceID: String?, close: @escaping @MainActor @Sendable () -> Void) -> some View {
        preference(key: HeldItemWindowKey.self, value: instanceID.map { HeldItemWindowRequest(instanceID: $0, close: close) })
    }

    /// A click outside the window or Esc closes it; the popover stays.
    func hostsHeldItemWindow(store: CompanionStore) -> some View {
        overlayPreferenceValue(HeldItemWindowKey.self) { request in
            if let request, store.state.individual(id: request.instanceID) != nil {
                ZStack {
                    Color.black.opacity(0.2)
                        .contentShape(Rectangle())
                        .onTapGesture { request.close() }
                        .accessibilityHidden(true)
                    HeldItemWindowView(store: store, instanceID: request.instanceID, onClose: request.close)
                        .id(request.instanceID)
                    Button("") { request.close() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
                }
            }
        }
    }
}

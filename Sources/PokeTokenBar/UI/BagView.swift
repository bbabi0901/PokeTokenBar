import SwiftUI

/// 가방(인벤토리) — 소유 아이템 카드. 빈 상태는 움직이는 잠만보(컬렉션의 피카츄 패턴).
@MainActor
struct BagView: View {
    let store: CompanionStore
    let nav: PopoverNavigation
    @State private var search: ShopSearchState
    @State private var resultRows: BagRowState
    private let initialExpanded: EvolutionItem?
    private let initialChoosing: EvolutionItem?

    init(store: CompanionStore, nav: PopoverNavigation, initialTab: ShopTab = .basic,
         initialExpanded: EvolutionItem? = nil, initialChoosing: EvolutionItem? = nil, initialQuery: String = "") {
        self.store = store
        self.nav = nav
        self.initialExpanded = initialExpanded
        self.initialChoosing = initialChoosing
        _search = State(initialValue: ShopSearchState(tab: initialTab, query: initialQuery))
        _resultRows = State(initialValue: BagRowState(expanded: initialExpanded, choosing: initialChoosing))
    }

    var body: some View {
        // 고정 높이 — 컬렉션과 동일(팝오버 재오픈 시 fitting size 축소 방지).
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                SearchField(placeholder: store.l.shopSearchPlaceholder, clearLabel: store.l.clearFilters, text: $search.query)
                if search.isSearching {
                    let results = store.bagSearchResults(search.query)
                    if results.isEmpty { ShopSearchNoResult(l: store.l) }
                    ForEach(results, id: \.self) { resultRow($0) }
                } else {
                    ShopTabPicker(language: store.language, tab: $search.tab)
                    if search.tab == .basic {
                        if store.ownedItems.isEmpty {
                            if store.bagEvolutionSections().isEmpty && store.bagMegaStones.isEmpty && store.maxSoupCount == 0 { emptyState } else {
                                Text(store.l.bagBasicEmpty).font(.callout).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity).padding(.vertical, 28)
                            }
                        }
                        ForEach(store.ownedItems, id: \.kind) { item in
                            ItemCard(store: store, kind: item.kind)
                        }
                    } else {
                        BagEvolutionList(store: store, initialExpanded: initialExpanded, initialChoosing: initialChoosing)
                    }
                }
            }
            .reservesScrollerLane()
        }
        .frame(height: 520)
    }

    @ViewBuilder
    private func resultRow(_ entry: ShopEntry) -> some View {
        switch entry {
        case .item(let kind): ItemCard(store: store, kind: kind)
        case .evolutionItem(let item): EvolutionItemCard(store: store, item: item, rows: $resultRows)
        case .megaStone(let stone): BagMegaStoneRow(store: store, stone: stone)
        case .maxSoup: BagMaxSoupRow(store: store, count: store.maxSoupCount)
        case .egg, .extraBox: EmptyView()   // never in the bag
        }
    }

    /// 빈 가방 — 움직이는 잠만보(143) + 안내(특정 아이템명 미언급, 확장 대비).
    private var emptyState: some View {
        VStack(spacing: 10) {
            SpriteView(speciesID: 143, size: 96, animated: true)   // 잠만보(움직임)
            Text(store.l.bagEmptyTitle)
                .font(.callout.weight(.semibold))
            Button(store.l.shop) { nav.tab = .shop }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

/// 아이템 1장 — 아이콘·이름·설명 + 상시 효과 표시. 지금 가방에 남는 건 보유형(이로치 부적)뿐이라 사용 버튼이 없다.
@MainActor
private struct ItemCard: View {
    let store: CompanionStore
    let kind: ItemKind

    var body: some View {
        let l = store.l
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                ItemIconView(kind: kind, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.shopEntryName(.item(kind))).font(.callout.weight(.semibold))
                    Text(store.itemDescription(kind))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .task(id: kind) { await store.loadItemText(itemName: kind.apiName) }
                }
            }
            if kind == .expShare {
                Toggle(isOn: Binding(get: { store.isExpShareEnabled }, set: { store.setExpShareEnabled($0) })) {
                    Text(store.isExpShareEnabled ? l.expShareOn : l.expShareOff).font(.caption2.weight(.semibold))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").font(.caption2).foregroundStyle(.green)
                    Text(l.shinyCharmEffectHint).font(.caption2.weight(.semibold)).foregroundStyle(.green)
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// 진화 도구 한 줄 — 아이콘·이름 ×개수·[쓰기]/[지니게 하기]. 줄을 누르면 설명이 펼쳐지고, 펼친 줄 안에
/// 인라인 대상 목록(파티 → 박스, 알 제외, 못 쓰는 개체는 비활성)과 지닌 개체마다 한 줄 + [회수]가 있다.
/// .sheet/.alert 금지(ShopView 주석의 결함 회피).
@MainActor
struct EvolutionItemCard: View {
    let store: CompanionStore
    let item: EvolutionItem
    @Binding var rows: BagRowState

    init(store: CompanionStore, item: EvolutionItem, rows: Binding<BagRowState>) {
        self.store = store
        self.item = item
        _rows = rows
    }

    var body: some View {
        let l = store.l
        let count = store.itemCount(item)
        let choosing = rows.isChoosing(item)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    ItemIconView(item: item, size: 22)
                    Text(count > 0 ? "\(store.shopEntryName(.evolutionItem(item))) ×\(count)" : store.shopEntryName(.evolutionItem(item))).font(.callout.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture { rows.tap(item) }
                if count > 0 && !choosing {
                    Button(item.role == .use ? l.bagUseItem : l.bagGiveItem) { rows.startChoosing(item) }
                        .buttonStyle(.bordered).controlSize(.small)
                }
            }
            if rows.isExpanded(item) {
                Text(store.evolutionItemDescription(item)).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .task(id: item) { await store.loadItemText(itemName: item.rawValue) }
                if count > 0 && choosing { actions(l) }
            }
            HolderLines(store: store, holders: store.holders(of: item))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .onChange(of: count) { _, newCount in if newCount == 0 { rows.cancelChoosing() } }   // a re-bought item opens closed
    }

    private func actions(_ l: L) -> some View {
        ItemTargetList(store: store, prompt: item.role == .use ? l.bagPickUseTarget : l.bagPickGiveTarget,
                       targets: store.itemTargets(for: item), cancel: { rows.cancelChoosing() }, pick: pick)
    }

    private func pick(_ id: String) {
        rows.cancelChoosing()
        if item.role == .use { Task { _ = await store.useItem(item, on: id) } } else { _ = store.giveItem(item, to: id) }
    }
}

/// The inline target list of a bag card (party then box); individuals the item cannot go to are disabled.
@MainActor
struct ItemTargetList: View {
    let store: CompanionStore
    let prompt: String
    let targets: [ItemTarget]
    let cancel: () -> Void
    let pick: (String) -> Void

    var body: some View {
        HStack {
            Text(prompt).font(.caption2).foregroundStyle(.secondary)
            Spacer()
            Button(store.l.cancel, action: cancel).buttonStyle(.borderless).controlSize(.small)
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(targets, id: \.instanceID) { target in
                    Button { pick(target.instanceID) } label: {
                        Text(store.individualLabel(target.instanceID)).font(.caption).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                    .disabled(!target.isEligible)
                }
            }
            .reservesScrollerLane()
        }
        .frame(maxHeight: 150)
    }
}

/// One "held by" line with [Take back] per individual holding the card's item.
@MainActor
struct HolderLines: View {
    let store: CompanionStore
    let holders: [String]

    var body: some View {
        ForEach(holders, id: \.self) { id in
            HStack(spacing: 6) {
                Text(store.l.bagHeldBy(store.individualLabel(id))).font(.caption2.weight(.semibold)).lineLimit(1)
                Spacer()
                Button(store.l.bagTakeBack) { _ = store.takeBackItem(from: id) }
                    .buttonStyle(.bordered).controlSize(.small)
                    .disabled(store.isPromisedInTrade(id))
            }
        }
    }
}

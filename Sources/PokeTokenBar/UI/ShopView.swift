import SwiftUI

/// 상점 — 사용한 토큰(재화 = usedSinceInstall − spentTokens)으로 알·이로치 부적·추가 박스를 산다.
/// 인라인 확인(버튼 morph) — .sheet/.alert 금지(BagView 주석과 동일: transient 팝오버가 닫힐 때
/// 고아 시트가 이후 클릭을 먹통내는 결함 회피).
@MainActor
struct ShopView: View {
    let store: CompanionStore
    let nav: PopoverNavigation
    @State private var search: ShopSearchState
    @State private var resultRows: ExpandedItemRow
    private let initialExpanded: EvolutionItem?

    init(store: CompanionStore, nav: PopoverNavigation, initialTab: ShopTab = .basic, initialExpanded: EvolutionItem? = nil,
         initialQuery: String = "") {
        self.store = store
        self.nav = nav
        self.initialExpanded = initialExpanded
        _search = State(initialValue: ShopSearchState(tab: initialTab, query: initialQuery))
        _resultRows = State(initialValue: ExpandedItemRow(expanded: initialExpanded))
    }

    var body: some View {
        let l = store.l
        // 고정 높이 — 컬렉션/가방과 동일(팝오버 재오픈 시 fitting size 축소 방지).
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                walletHeader(l)
                SearchField(placeholder: l.shopSearchPlaceholder, clearLabel: l.clearFilters, text: $search.query)
                if search.isSearching {
                    let results = store.shopSearchResults(search.query)
                    if results.isEmpty { ShopSearchNoResult(l: l) }
                    ForEach(results, id: \.self) { entryRow($0) }
                } else {
                    ShopTabPicker(language: store.language, tab: $search.tab)
                    if search.tab == .basic {
                        // shopEntries = 알 · 이로치 부적(미보유) · 추가 박스(10개 미만)를 가격 오름차순으로 병합한 단일 목록.
                        // 알은 항상 포함되고(즉시 액션이라 ItemKind 가 아님), 살 수 없을 때는
                        // EggCard 가 사유를 보여주고 구매 버튼만 비활성으로 둔다.
                        ForEach(store.shopEntries(for: .basic), id: \.self) { entryRow($0) }
                    } else {
                        ShopEvolutionList(store: store, initialExpanded: initialExpanded)
                    }
                }
            }
            .reservesScrollerLane()
        }
        .frame(height: 520)
    }

    @ViewBuilder
    private func entryRow(_ entry: ShopEntry) -> some View {
        let l = store.l
        switch entry {
        case .item(let kind):
            ShopItemCard(store: store, icon: ItemIconView(kind: kind, size: 30), name: store.shopEntryName(entry),
                         description: l.itemDescription(kind), price: store.price(of: kind) ?? 0,
                         canBuy: store.canBuy(kind)) { _ = store.buy(kind) }
        case .evolutionItem(let item):
            ShopEvolutionRow(store: store, item: item, isExpanded: resultRows.expanded == item) { resultRows.tap(item) }
        case .megaStone(let stone):
            MegaStoneShopRow(store: store, stone: stone)
        case .maxSoup:
            MaxSoupShopRow(store: store)
        case .egg(let tier):
            EggCard(store: store, nav: nav, tier: tier)
        case .extraBox:
            ExtraBoxCard(store: store)
        }
    }

    private func walletHeader(_ l: L) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l.spendableTokens)
                .font(.caption).foregroundStyle(.secondary)
            Text(TokenFormatter.compact(store.availableTokens))
                .font(.system(size: 24, weight: .bold)).monospacedDigit()
            Text(l.shopHint)
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// 상점 아이템 1장 — 아이콘·이름·설명 + 가격/구매(인라인 확인). 보유형(부적·학습장치)과 진화 도구가 함께 쓴다.
/// 수량 선택은 없다(한 번에 하나). 보유형은 사면 목록에서 빠지고(`shopEntries`), 진화 도구는 계속 남아 여러 개를 살 수 있다.
@MainActor
private struct ShopItemCard: View {
    let store: CompanionStore
    let icon: ItemIconView
    let name: String
    let description: String
    let price: Int
    let canBuy: Bool
    let buy: () -> Void
    @State private var confirming = false

    var body: some View {
        let l = store.l
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.callout.weight(.semibold))
                    Text(description)
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            PurchaseRow(l: l, price: price, canBuy: canBuy, confirmText: l.buyConfirm(name), confirming: $confirming, action: buy)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// 추가 박스 카드 — 보유 박스 수와 다음 박스 가격. 구매 = 빈 박스 하나 추가(인라인 확인 한 번).
/// 10개가 되면 `shopEntries` 에서 빠지므로 이 카드는 항상 살 수 있는 다음 박스가 있다(잔액이 모자랄 수는 있다).
@MainActor
struct ExtraBoxCard: View {
    let store: CompanionStore
    @State private var confirming = false

    var body: some View {
        let l = store.l
        let boxes = store.state.boxes.count
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "shippingbox.fill").font(.system(size: 22)).foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.shopEntryName(.extraBox)).font(.callout.weight(.semibold))
                    Text(l.extraBoxDescription(boxes))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            PurchaseRow(l: l, price: store.extraBoxPrice ?? 0, canBuy: store.canBuyExtraBox,
                        confirmText: l.extraBoxBuyConfirm(boxes), confirming: $confirming) { _ = store.buyExtraBox() }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// 카드 아래 한 줄 — 가격과 [구매] → 인라인 확인(.sheet/.alert 금지: 팝오버가 닫힐 때 고아 시트가 클릭을 먹통내는 결함 회피).
@MainActor
private struct PurchaseRow: View {
    let l: L
    let price: Int
    let canBuy: Bool
    let confirmText: String
    @Binding var confirming: Bool
    let action: () -> Void

    var body: some View {
        if confirming {
            HStack(spacing: 8) {
                Text(confirmText).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button(l.buy) { confirming = false; action() }
                    .buttonStyle(.borderedProminent).controlSize(.small)
                Button(l.cancel) { confirming = false }
                    .buttonStyle(.borderless).controlSize(.small)
            }
        } else {
            HStack {
                Text("\(l.shopPriceLabel) \(TokenFormatter.compact(price))")
                    .font(.caption2).foregroundStyle(.tertiary).monospacedDigit()
                Spacer()
                if canBuy {
                    Button(l.buy) { confirming = true }
                        .buttonStyle(.bordered).controlSize(.small)
                } else {
                    Text(l.notEnoughTokens).font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }
}

/// 알 카드 — 구매 = 새 알 한 칸 추가(파티 끝, 가득이면 박스). 아무것도 놓아주지 않는다. `tier` 는 보증 등급 하한(nil = 보증 없는 기본 알).
/// 인라인 확인은 한 번뿐이다. 성공하면 Home 으로 전환해 파티 줄에서 새 알을 보여준다.
/// 살 수 없으면 버튼 대신 이유 한 줄 — 자리 없음이 토큰 부족보다 먼저다(`EggPurchase.status`).
///
/// 등급 알의 시각 구분은 **카드의 등급 배지**로만 한다 — 알 스프라이트는 한 장뿐이고, 메뉴바·플로팅 펫은
/// 기존 알 그대로 둔다(새 에셋 없이 구분이 서는 최소 범위).
@MainActor
struct EggCard: View {
    let store: CompanionStore
    let nav: PopoverNavigation
    let tier: Rarity?
    var spriteStore: SpriteStore = .shared
    @State private var card: EggCardController

    init(store: CompanionStore, nav: PopoverNavigation, tier: Rarity?, spriteStore: SpriteStore = .shared) {
        self.store = store
        self.nav = nav
        self.tier = tier
        self.spriteStore = spriteStore
        _card = State(initialValue: EggCardController(store: store, tier: tier))
    }

    private var price: Int { store.price(of: .egg(tier)) }

    var body: some View {
        let l = store.l
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                // 크롭+정사각 보정한 알. 레이아웃은 30(다른 아이템 아이콘과 정렬 일치)으로 두되 알 자체는 26으로
                // 살짝 작게 — 프레임에 여백이 생겨 꽉 찬 "뚱뚱" 느낌이 줄고 크기도 약간 작아진다.
                SpriteView(speciesID: nil, size: 26, spriteStore: spriteStore)
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(store.shopEntryName(.egg(tier))).font(.callout.weight(.semibold))
                        if let n = StorageNotice.cellsLeft(for: store.state, surface: .eggCard) {
                            Text("\(store.state.usedCells) / \(store.state.totalCells)")
                                .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.orange)
                                .fixedSize()
                                .help(l.storageCellsLeft(n))
                                .accessibilityLabel("\(store.state.usedCells) / \(store.state.totalCells), \(l.storageCellsLeft(n))")
                        }
                    }
                    Text(l.eggDescription(tier))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            controls(l)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func controls(_ l: L) -> some View {
        switch card.stage {
        case .idle:
            let status = EggPurchase.status(tier: tier, store: store)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(l.shopPriceLabel) \(TokenFormatter.compact(price))")
                        .font(.caption2).foregroundStyle(.tertiary).monospacedDigit()
                    Spacer()
                    if let reason = status.reasonText(in: l) {
                        Text(reason).font(.caption2).foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Button(l.buy) { card.buy() }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
                if status.offersTidy {
                    Button(l.shopTidyBoxes) { EggPurchase.openTidy(nav: nav) }
                        .buttonStyle(.bordered).controlSize(.small).fixedSize()
                }
            }
        case .confirm:
            HStack(spacing: 8) {
                Text(l.eggBuyConfirm(l.eggName(tier), destination: EggPurchase.destination(store: store)))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button(l.buy) { if card.confirm() { nav.tab = .home } }
                    .buttonStyle(.borderedProminent).controlSize(.small)
                Button(l.cancel) { card.cancel() }
                    .buttonStyle(.borderless).controlSize(.small)
            }
        }
    }
}

extension EggPurchase {
    @MainActor
    static func openTidy(nav: PopoverNavigation) { nav.tab = .box }
}

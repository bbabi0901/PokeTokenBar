import SwiftUI

/// 가방(인벤토리) — 소유 아이템 카드. 빈 상태는 움직이는 잠만보(컬렉션의 피카츄 패턴).
@MainActor
struct BagView: View {
    let store: CompanionStore
    let nav: PopoverNavigation

    var body: some View {
        if store.ownedItems.isEmpty {
            emptyState
        } else {
            // 고정 높이 — 컬렉션과 동일(팝오버 재오픈 시 fitting size 축소 방지).
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.ownedItems, id: \.kind) { item in
                        ItemCard(store: store, kind: item.kind)
                    }
                }
                .reservesScrollerLane()
            }
            .frame(height: 520)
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
                    Text(l.itemName(kind)).font(.callout.weight(.semibold))
                    Text(l.itemDescription(kind))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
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

import XCTest
@testable import PokeTokenBar

/// #139 (D62): Korean texts in the plain 「~다」 style, one short sentence; the other languages say no more.
/// Every language is pinned with `L(_:)`, so the result does not depend on the machine's language.
final class KoreanPlainTextScenarioTests: XCTestCase {

    private typealias Text = (L) -> String

    private struct Row {
        let member: String
        let expected: String
        let text: Text
        init(_ member: String, _ expected: String, _ text: @escaping Text) {
            (self.member, self.expected, self.text) = (member, expected, text)
        }
    }

    // MARK: - The issue's table

    /// 구구 has no final consonant, 리자몽 has one.
    private static var rows: [Row] { [
        Row("costEstimateHint", "모델 단가로 계산한 추정 비용이다. 실제 청구액이 아니다.") { $0.costEstimateHint },
        Row("costReportedHint", "도구가 기록한 비용이다. 실제 청구액과 다를 수 있다.") { $0.costReportedHint },
        Row("costUnavailableHint", "비용 기록이나 단가가 없어 계산할 수 없다.") { $0.costUnavailableHint },
        Row("costPartialHint", "계산할 수 없는 사용량은 뺐다. 실제 청구액이 아니다.") { $0.costPartialHint },
        Row("paceHint", "고르게 썼다면 지금 42%") { $0.paceHint("42%") },
        Row("streakDaysPending", "7일 연속 (오늘은 아직)") { $0.streakDaysPending(7) },
        Row("recapBestDayLine", "가장 많이 쓴 날: 3월 5일, 12M 토큰") { $0.recapBestDayLine("3월 5일", "12M") },
        Row("animationQualityHint", "부드러울수록 배터리를 더 쓴다") { $0.animationQualityHint },
        Row("allOffHint", "전부 끄면 캐릭터만 표시한다") { $0.allOffHint },
        Row("floatingPetHint", "드래그해서 옮길 수 있다") { $0.floatingPetHint },
        Row("floatingPetHeartsLabel", "펫이 기분 좋아한다") { $0.floatingPetHeartsLabel },
        Row("floatingPetAgentActivityHint", "poketokenbarv2:// 링크로 펫을 움직인다") { $0.floatingPetAgentActivityHint },
        Row("agentWaitingTitle", "에이전트가 기다린다") { $0.agentWaitingTitle },
        Row("agentWaitingDefaultBody", "입력을 기다리고 있다.") { $0.agentWaitingDefaultBody },
        Row("agentDoneDefaultBody", "에이전트가 작업을 마쳤다.") { $0.agentDoneDefaultBody },
        Row("disableKeychainHint", "Keychain 팝업을 막는다. 공식 한도는 표시하지 않는다.") { $0.disableKeychainHint },
        Row("onlyOnPress", "누를 때만 Keychain을 읽어 한도를 갱신한다") { $0.onlyOnPress },
        Row("launchAtLoginApprovalHint", "시스템 설정에서 PokeTokenBarV2를 허용해야 자동으로 시작한다.") { $0.launchAtLoginApprovalHint },
        Row("sessionKeyHint", "Keychain 팝업 없이 공식 한도를 조회한다. 브라우저 개발자 도구의 Application → Cookies → claude.ai에서 sessionKey 값을 복사해 붙여넣을 것.") { $0.sessionKeyHint },
        Row("sessionKeyPerAccountNote", "기본 Claude 계정(~/.claude)에 적용한다. 다른 계정의 키는 아래에 넣는다.") { $0.sessionKeyPerAccountNote },
        Row("sessionKeyStorageNote", "키는 이 Mac에 암호화 없이 저장되고 본인만 읽을 수 있다. 브라우저에서 로그아웃하면 무효가 된다.") { $0.sessionKeyStorageNote },
        Row("sessionKeyMalformedError", "세션 키 형식이 아니다. sk-ant-로 시작하는 sessionKey 값 전체를 붙여넣을 것.") { $0.sessionKeyMalformedError },
        Row("sessionKeyExpiredError", "세션 키가 만료됐다. 브라우저에서 다시 복사해 붙여넣을 것.") { $0.sessionKeyExpiredError },
        Row("sessionKeyNoOrgError", "이 키로 한도를 볼 수 있는 조직이 없다.") { $0.sessionKeyNoOrgError },
        Row("sessionKeyExpiredTitle", "claude.ai 세션 키가 만료됐다") { $0.sessionKeyExpiredTitle },
        Row("sessionKeyExpiredNoticeHint", "만료되기 전의 값이다. sessionKey를 다시 복사해 설정 → 고급에 붙여넣을 것.") { $0.sessionKeyExpiredNoticeHint },
        Row("claudeKeychainHelpTitle", "암호를 자주 묻는 이유") { $0.claudeKeychainHelpTitle },
        Row("claudeKeychainHelpBody", "Claude CLI가 토큰을 바꾸면 Keychain 허용이 풀린다. 세션 키를 등록하면 암호를 묻지 않는다.") { $0.claudeKeychainHelpBody },
        Row("trackedProvidersHint", "끈 프로바이더는 집계와 성장에서 빠진다.") { $0.trackedProvidersHint },
        Row("customScanRootsHint", "로그가 기본 위치에 없을 때만 넣는다. 쉼표나 줄바꿈으로 구분하고 *를 쓸 수 있다. 다른 프로바이더 폴더는 넣지 말 것.") { $0.customScanRootsHint },
        Row("customScanRootsMatches", "추가 폴더 3개를 스캔했다") { $0.customScanRootsMatches(3) },
        Row("additionalClaudeAccountsHint", "~/.claude-* 폴더와 CLAUDE_CONFIG_DIR은 자동으로 찾는다. 다른 위치의 폴더만 쉼표나 줄바꿈으로 구분해 추가할 것.") { $0.additionalClaudeAccountsHint },
        Row("trackedAccountHint", "메뉴 막대에 이 계정의 한도를 표시한다.") { $0.trackedAccountHint },
        Row("exportSaveHint", "진행 상태를 파일로 저장한다") { $0.exportSaveHint },
        Row("importSaveHint", "다른 Mac에서 내보낸 파일을 불러온다") { $0.importSaveHint },
        Row("importConfirmTitle", "이 Mac의 진행을 대체하겠습니까?") { $0.importConfirmTitle },
        Row("importSaveDone", "불러왔다 (도감 151마리, 누적 12M)") { $0.importSaveDone(dex: 151, tokens: "12M") },
        Row("createSnapshotHint", "지금 상태를 저장한다 (최근 10개)") { $0.createSnapshotHint },
        Row("snapshotCreatedToast", "스냅샷을 저장했다") { $0.snapshotCreatedToast },
        Row("restoreConfirmTitle", "이 스냅샷으로 복원하겠습니까?") { $0.restoreConfirmTitle },
        Row("restoreDoneMessage", "복원했다 (도감 152마리, 누적 34M)") { $0.restoreDoneMessage(dex: 152, tokens: "34M") },
        Row("noSnapshotsYet", "저장된 스냅샷이 없다") { $0.noSnapshotsYet },
        Row("importErrorNotSaveFile", "PokeTokenBar 세이브 파일이 아니다.") { $0.importErrorNotSaveFile },
        Row("importErrorNewerSchema", "새 버전에서 만든 파일이다. 앱을 업데이트할 것.") { $0.importErrorNewerSchema },
        Row("importErrorTooLarge", "파일이 너무 크다. 세이브 파일이 아니다.") { $0.importErrorTooLarge },
        Row("importErrorBackupFailed", "백업에 실패해 불러오지 않았다. 저장 공간을 확인할 것.") { $0.importErrorBackupFailed },
        Row("eggHatchDelayed", "⏳ 부화가 늦어지고 있다") { $0.eggHatchDelayed },
        Row("fullyGrown", "다 자랐다") { $0.fullyGrown },
        Row("dexEmptyTitle", "아직 잡은 포켓몬이 없다!") { $0.dexEmptyTitle },
        Row("dexEmptyHint", "알이 부화하면 도감에 등록된다.") { $0.dexEmptyHint },
        Row("noSearchResults", "검색 결과가 없다") { $0.noSearchResults },
        Row("pokemonDetailsUnavailable", "포켓몬 정보를 불러오지 못했다.") { $0.pokemonDetailsUnavailable },
        Row("pokedexEntryUnavailable", "도감 설명을 불러오지 못했다.") { $0.pokedexEntryUnavailable },
        Row("statusEgg", "곧 깨어난다.") { $0.statusEgg },
        Row("statusIdle", "쉬고 있다.") { $0.statusIdle },
        Row("statusWorking", "성장하고 있다.") { $0.statusWorking },
        Row("statusFocus", "집중하고 있다.") { $0.statusFocus },
        Row("statusTired", "한도가 얼마 남지 않았다.") { $0.statusTired },
        Row("statusSleep", "자고 있다.") { $0.statusSleep },
        Row("statusEvolved 구구", "구구로 진화했다!") { $0.statusEvolved("구구") },
        Row("statusEvolved 리자몽", "리자몽으로 진화했다!") { $0.statusEvolved("리자몽") },
        Row("statusGrew", "성장했다!") { $0.statusGrew },
        Row("notifHatchBody 구구", "알에서 구구가 태어났다!") { $0.notifHatchBody("구구") },
        Row("notifHatchBody 리자몽", "알에서 리자몽이 태어났다!") { $0.notifHatchBody("리자몽") },
        Row("notifShinyHatchBody 구구", "이로치 구구가 태어났다! (1/48)") { $0.notifShinyHatchBody("구구", odds: 48) },
        Row("notifShinyHatchBody 리자몽", "이로치 리자몽이 태어났다! (1/64)") { $0.notifShinyHatchBody("리자몽", odds: 64) },
        Row("prayerReachedHeaven", "기도가 하늘에 닿았다.") { $0.prayerReachedHeaven },
        Row("notifPrayerHatchBody shiny", "기도 31번 만에 이로치 구구가 태어났다!") { $0.notifPrayerHatchBody("구구", prayers: 31, shiny: true) },
        Row("notifPrayerHatchBody", "기도 62번 만에 리자몽이 태어났다!") { $0.notifPrayerHatchBody("리자몽", prayers: 62, shiny: false) },
        Row("eggImminent", "곧 태어날 것 같다!") { $0.eggImminent },
        Row("eggFirstRunHint", "토큰을 약 5M개 쓰면 부화한다.") { $0.eggFirstRunHint("5M") },
        Row("notifEvolveBody 구구→리자몽", "구구가 리자몽으로 진화했다!") { $0.notifEvolveBody(from: "구구", to: "리자몽") },
        Row("notifEvolveBody 리자몽→구구", "리자몽이 구구로 진화했다!") { $0.notifEvolveBody(from: "리자몽", to: "구구") },
        Row("notifDittoRevealBody", "구구의 정체는 메타몽이었다!") { $0.notifDittoRevealBody("구구") },
        Row("notifShinyDittoRevealBody", "리자몽의 정체는 이로치 메타몽이었다!") { $0.notifShinyDittoRevealBody("리자몽") },
        Row("notifDexRegionCompleteBody", "관동지방의 포켓몬을 모두 모았다!") { $0.notifDexRegionCompleteBody("관동") },
        Row("notifDexRegionShinyCompleteBody", "성도지방의 이로치를 모두 모았다!") { $0.notifDexRegionShinyCompleteBody("성도") },
        Row("notifDexUnownCompleteBody", "안농의 28가지 모습을 모두 모았다!") { $0.notifDexUnownCompleteBody },
        Row("notifDexNationalCompleteBody", "모든 지방의 포켓몬을 모두 모았다!") { $0.notifDexNationalCompleteBody },
        Row("notifDexNationalShinyCompleteBody", "모든 포켓몬의 이로치를 모았다!") { $0.notifDexNationalShinyCompleteBody },
        Row("limitRefreshHTTPError 401", "Claude 로그인이 만료됐거나 권한이 없다. (401) Claude Code에 다시 로그인할 것.") { $0.limitRefreshHTTPError(401) },
        Row("limitRefreshNoCredential", "Claude 로그인 정보가 없다. Claude Code에 로그인할 것.") { $0.limitRefreshNoCredential },
        Row("limitRefreshReauthNeeded", "Claude 로그인 정보가 없다. Claude Code에서 `/login`을 실행할 것.") { $0.limitRefreshReauthNeeded },
        Row("limitRefreshGeneric", "Claude 한도를 불러오지 못했다. 잠시 후 다시 시도할 것.") { $0.limitRefreshGeneric },
        Row("limitRefreshRateLimited", "Claude 한도 조회가 잠시 막혔다. (429) 자동으로 다시 시도한다.") { $0.limitRefreshRateLimited },
        Row("claudeAuthExpiredTitle", "Claude 세션이 만료됐다") { $0.claudeAuthExpiredTitle },
        Row("claudeAuthExpiredHint", "만료되기 전의 값이다. Claude Code를 실행하면 갱신된다.") { $0.claudeAuthExpiredHint },
        Row("additionalAccountExpiredHint", "CLAUDE_CONFIG_DIR=~/.claude-work로 Claude Code를 실행한 뒤 다시 시도할 것.") { $0.additionalAccountExpiredHint("~/.claude-work") },
        Row("antigravityAuthExpiredTitle", "Antigravity 세션이 만료됐다") { $0.antigravityAuthExpiredTitle },
        Row("antigravityAuthExpiredHint", "Antigravity IDE를 실행하면 갱신된다.") { $0.antigravityAuthExpiredHint },
        Row("openCodeGoAuthExpiredTitle", "OpenCode Go 키가 거부됐다") { $0.openCodeGoAuthExpiredTitle },
        Row("openCodeGoAuthExpiredHint", "OpenCode에서 /connect로 키를 다시 연결할 것.") { $0.openCodeGoAuthExpiredHint },
        Row("grokAuthExpiredTitle", "Grok 로그인이 만료됐다") { $0.grokAuthExpiredTitle },
        Row("grokAuthExpiredHint", "Grok CLI를 실행하면 갱신된다. 안 되면 grok login을 실행할 것.") { $0.grokAuthExpiredHint },
        Row("cursorAuthExpiredTitle", "Cursor 세션이 만료됐다") { $0.cursorAuthExpiredTitle },
        Row("cursorAuthExpiredHint", "Cursor IDE에 다시 로그인할 것.") { $0.cursorAuthExpiredHint },
        Row("skippedVersion", "건너뛴 버전: v2.5.1") { $0.skippedVersion("2.5.1") },
        Row("updateFound", "새 버전: v2.5.2") { $0.updateFound("2.5.2") },
        Row("reportFallback", "브라우저를 열 수 없다. 이슈 주소: https://example.invalid/new") { $0.reportFallback("https://example.invalid/new") },
        Row("reportAttachHint", "GitHub 이슈 작성 화면을 연다. 이슈는 누구나 볼 수 있다.") { $0.reportAttachHint },
        Row("reportMailSubject", "[PokeTokenBarV2] 문제 리포트 (v2.0.0)") { $0.reportMailSubject("2.0.0") },
        Row("upToDate", "최신 버전이다 (v2.5.1)") { $0.upToDate("2.5.1") },
        Row("bagEmptyTitle", "가방이 비어 있다!") { $0.bagEmptyTitle },
        Row("itemDescription shinyCharm", "지니고 있으면 빛나는 포켓몬이 태어나기 쉬워지는 이상한 부적.") { $0.itemDescription(.shinyCharm) },
        Row("itemDescription expShare", "스위치를 켜면 파티의 다른 포켓몬도 경험치를 절반 받는 장치.") { $0.itemDescription(.expShare) },
        Row("bagEvolutionEmpty", "진화 도구가 없다.") { $0.bagEvolutionEmpty },
        Row("bagBasicEmpty", "기본 아이템이 없다.") { $0.bagBasicEmpty },
        Row("shopHint", "사용한 토큰으로 아이템을 살 수 있다.") { $0.shopHint },
        Row("buyConfirm 구구", "구구를 구매하겠습니까?") { $0.buyConfirm("구구") },
        Row("buyConfirm 리자몽", "리자몽을 구매하겠습니까?") { $0.buyConfirm("리자몽") },
        Row("notEnoughTokens", "토큰이 부족하다") { $0.notEnoughTokens },
        Row("eggDescription", "이상한 모양의 알. 어떤 알인지 모른다.") { $0.eggDescription(nil) },
        Row("eggBuyConfirm party", "포켓몬 알을 사서 파티에 넣겠습니까?") { $0.eggBuyConfirm($0.eggName(nil), destination: .party) },
        Row("eggBuyConfirm box", "포켓몬 알을 사서 박스에 넣겠습니까?") { $0.eggBuyConfirm($0.eggName(nil), destination: .box) },
        Row("extraBoxDescription", "포켓몬을 30마리 더 맡길 수 있는 박스. (3 / 최대 \(ExtraBox.maxBoxes)개)") { $0.extraBoxDescription(3) },
        Row("extraBoxBuyConfirm", "박스를 4개로 늘리겠습니까?") { $0.extraBoxBuyConfirm(3) },
        Row("notifMegaBody", "리자몽이 메가리자몽으로 메가진화했다!") { $0.notifMegaBody(from: "리자몽", to: "메가리자몽") },
        Row("notifPrimalBody", "그란돈이 원시그란돈으로 원시회귀했다!") { $0.notifPrimalBody(from: "그란돈", to: "원시그란돈") },
        Row("notifMegaRevertBody", "메가후딘이 후딘으로 돌아왔다!") { $0.notifMegaRevertBody(from: "메가후딘", to: "후딘") },
        Row("notifGmaxBody", "피카츄가 거다이맥스피카츄로 거다이맥스했다!") { $0.notifGmaxBody(from: "피카츄", to: "거다이맥스피카츄") },
        Row("boxBulkReleaseConfirm", "5마리를 내보내겠습니까? 되돌릴 수 없다.") { $0.boxBulkReleaseConfirm(5) },
        Row("partyReleaseConfirm 구구", "구구를 내보내겠습니까? 되돌릴 수 없다.") { $0.partyReleaseConfirm("구구") },
        Row("partyReleaseConfirm 리자몽", "리자몽을 내보내겠습니까? 되돌릴 수 없다.") { $0.partyReleaseConfirm("리자몽") },
        Row("notifFreeEggTitle", "🥚 알을 받았다!") { $0.notifFreeEggTitle },
        Row("notifFreeEggBody", "포켓몬 5마리를 내보내 알을 받았다!") { $0.notifFreeEggBody },
        Row("peatBlock", "보름달 밤에 링곰을 진화시킨다.") { $0.evolutionItemDescription(.peatBlock) },
        Row("fireStone", "어느 특정 포켓몬을 진화시키는 이상한 돌.") { $0.evolutionItemDescription(.fireStone) },
        Row("tartApple", "어느 특정 포켓몬을 진화시키는 도구.") { $0.evolutionItemDescription(.tartApple) },
        Row("ovalStone", "대표 포켓몬이 지니고 낮에 레벨이 오르면 진화한다.") { $0.evolutionItemDescription(.ovalStone) },
        Row("heldLevelUp night", "대표 포켓몬이 지니고 밤에 레벨이 오르면 진화한다.") { l in
            l.evolutionItemDescription(EvolutionItem.allCases.first { $0.role == .heldLevelUp && $0 != .ovalStone }!)
        },
        Row("heldTrade", "지니게 하고 교환하면 어느 특정 포켓몬이 진화한다.") { l in
            l.evolutionItemDescription(EvolutionItem.allCases.first { $0.role == .heldTrade }!)
        },
        Row("everstone", "지닌 동안에는 진화하지 않게 되는 이상한 돌.") { $0.evolutionItemDescription(.everstone) },
        Row("bagPickUseTarget", "누구에게 쓰겠습니까?") { $0.bagPickUseTarget },
        Row("bagPickGiveTarget", "누구에게 지니게 하겠습니까?") { $0.bagPickGiveTarget },
        Row("tradeNoPeers", "근처에 교환할 수 있는 Mac이 없다") { $0.tradeNoPeers },
        Row("tradeNoPeersHint", "두 Mac 모두 이 화면을 열어 두어야 한다.") { $0.tradeNoPeersHint },
        Row("tradeIncoming 구구", "교환 요청이 왔다: 구구") { $0.tradeIncoming("구구") },
        Row("tradeIncoming latin", "교환 요청이 왔다: MacBook Pro") { $0.tradeIncoming("MacBook Pro") },
        Row("tradeDeclinedNotice", "상대가 교환을 거절했다") { $0.tradeDeclinedNotice },
        Row("tradeConnectionFailedNotice", "연결하지 못했다. 두 Mac이 같은 네트워크에 있는지 확인할 것.") { $0.tradeConnectionFailedNotice },
        Row("tradeJournalNotice", "끝나지 않은 교환이 있다. 같은 상대와 다시 연결하면 이어진다.") { $0.tradeJournalNotice },
        Row("tradeClearAsk", "지우면 이 교환은 취소된다. 지우겠습니까?") { $0.tradeClearAsk },
        Row("tradePickFromBox", "박스에서 고르기") { $0.tradePickFromBox },
        Row("tradeNotPicked", "아직 고르지 않았다") { $0.tradeNotPicked },
        Row("tradePickPrompt", "보낼 포켓몬 고르기") { $0.tradePickPrompt },
        Row("tradeReceivedTitle 구구", "구구를 받았다!") { $0.tradeReceivedTitle("구구") },
        Row("tradeReceivedTitle 리자몽", "리자몽을 받았다!") { $0.tradeReceivedTitle("리자몽") },
        Row("tradeEvolvedTitle", "리자몽으로 진화했다!") { $0.tradeEvolvedTitle("리자몽") },
        Row("tradeEvolvedDetail 구구", "구구가 교환으로 진화했다!") { $0.tradeEvolvedDetail("구구") },
        Row("tradeEvolvedDetail from", "구구가 리자몽으로 진화했다!") { $0.tradeEvolvedDetail("리자몽", from: "구구") },
        Row("tradeCancelledTitle", "교환이 취소됐다") { $0.tradeCancelledTitle },
        Row("tradeNothingChanged", "내 박스는 그대로다.") { $0.tradeNothingChanged },
        Row("tradeInterruptedTitle", "교환이 끝나지 않았다") { $0.tradeInterruptedTitle },
        Row("tradeInterruptedDetail", "연결이 끊겼다. 같은 상대와 다시 연결하면 마무리된다.") { $0.tradeInterruptedDetail },
        Row("tradeRecoveredTitle", "중단된 교환을 마무리했다") { $0.tradeRecoveredTitle },
        Row("tradeRecoveredDetail", "받은 포켓몬이 박스에 들어갔다.") { $0.tradeRecoveredDetail },
        Row("tradeSettledTitle", "교환 기록을 맞췄다") { $0.tradeSettledTitle },
        Row("tradeSettledDetail", "바뀐 것이 없다.") { $0.tradeSettledDetail },
        Row("cancel disconnected", "연결이 끊겼거나 상대가 취소했다") { $0.tradeCancelReason(.disconnected) },
        Row("cancel versionMismatch", "상대 앱의 버전이 달라 교환할 수 없다") { $0.tradeCancelReason(.versionMismatch) },
        Row("cancel protocolViolation", "통신 오류가 발생했다") { $0.tradeCancelReason(.protocolViolation) },
        Row("cancel byUser", "교환을 취소했다") { $0.tradeCancelReason(.cancelledByUser) },
        Row("cancel offerGone", "내놓은 포켓몬이 박스에 없다") { $0.tradeCancelReason(.offerGone) },
        Row("reject partner boxFull", "상대의 박스가 가득 찼다") { $0.tradeCancelReason(.rejected(by: .partner, .boxFull)) },
        Row("reject me boxFull", "내 박스가 가득 찼다") { $0.tradeCancelReason(.rejected(by: .me, .boxFull)) },
        Row("reject partner duplicateID", "상대가 이미 가진 포켓몬이라 받을 수 없다") { $0.tradeCancelReason(.rejected(by: .partner, .duplicateID)) },
        Row("reject me duplicateID", "이미 가진 포켓몬이라 받을 수 없다") { $0.tradeCancelReason(.rejected(by: .me, .duplicateID)) },
        Row("reject partner lineUnavailable", "상대가 이 포켓몬의 정보를 불러오지 못했다") { $0.tradeCancelReason(.rejected(by: .partner, .lineUnavailable)) },
        Row("reject me lineUnavailable", "이 포켓몬의 정보를 불러오지 못했다. 네트워크를 확인할 것.") { $0.tradeCancelReason(.rejected(by: .me, .lineUnavailable)) },
        Row("reject partner corrupt", "상대가 받을 수 없는 포켓몬이다") { $0.tradeCancelReason(.rejected(by: .partner, .corrupt)) },
        Row("reject me unknownSpecies", "받을 수 없는 포켓몬이다") { $0.tradeCancelReason(.rejected(by: .me, .unknownSpecies)) },
        Row("localNetworkDeniedNotice", "로컬 네트워크 접근이 꺼져 있어 근처 Mac을 찾을 수 없다") { $0.localNetworkDeniedNotice },

        // LocalizationErrors
        Row("userFacingError network", "네트워크 요청에 실패했다. 연결을 확인하고 다시 시도할 것.") { $0.userFacingError(URLError(.timedOut)) },
        Row("userFacingError permission", "파일에 접근할 권한이 없다. 권한이나 저장 위치를 확인할 것.") { $0.userFacingError(cocoa(NSFileReadNoPermissionError)) },
        Row("userFacingError disk full", "저장 공간이 부족하다.") { $0.userFacingError(cocoa(NSFileWriteOutOfSpaceError)) },
        Row("userFacingError no file", "파일을 찾을 수 없다. 위치를 확인하고 다시 고를 것.") { $0.userFacingError(cocoa(NSFileNoSuchFileError)) },
        Row("userFacingError other", "작업을 끝내지 못했다. 다시 시도할 것.") { $0.userFacingError(NSError(domain: "x", code: 1)) },
        Row("usageRefreshError", "일부 사용량을 불러오지 못했다. 새로고침할 것.") { $0.usageRefreshError },

        // PokerusText
        Row("pokerusOnsetBody 구구", "구구가 포케러스에 걸렸다!") { $0.pokerusOnsetBody("구구") },
        Row("pokerusOnsetBody 리자몽", "리자몽이 포케러스에 걸렸다!") { $0.pokerusOnsetBody("리자몽") },
        Row("pokerusSpreadBody", "리자몽에게 포케러스가 옮았다!") { $0.pokerusSpreadBody("리자몽") },

        // HiddenEvolutionText
        Row("hintFriendship", "친해져야 한다") { $0.hintFriendship },
        Row("hintTimeOfDay", "시간대가 맞아야 한다") { $0.hintTimeOfDay },
        Row("hintMove", "특정 기술이 필요하다") { $0.hintMove },
        Row("hintParty", "파티 구성이 맞아야 한다") { $0.hintParty },
        Row("hintGenderStats", "성별이나 능력치가 맞아야 한다") { $0.hintGenderStats },
        Row("hintSpecial", "특별한 조건이 있다") { $0.hintSpecial },
        Row("condShed", "빈 칸이 있으면 껍질몬도 생긴다") { $0.condShed },
        Row("evolutionEverstone", "변함없는돌을 지녀 진화하지 않는다") { $0.evolutionEverstone },
        Row("shedinjaAppearedBody", "껍질몬이 빈 칸에 들어왔다!") { $0.shedinjaAppearedBody },
    ] }

    private static var longTexts: [(String, Text)] { [
        ("importConfirmBody", { $0.importConfirmBody(incomingDex: 82, incomingTokens: "ZQXA", exportedAt: "ZQXB",
                                                     sourceDevice: "ZQXC", currentDex: 83, currentTokens: "ZQXD") }),
        ("restoreConfirmBody", { $0.restoreConfirmBody(snapshotDate: "ZQXB", snapshotDex: 82, snapshotTokens: "ZQXA",
                                                       currentDex: 83, currentTokens: "ZQXD") }),
        ("reportMailBody", { $0.reportMailBody(version: "ZQXA", os: "ZQXB") }),
    ] }

    func test_GivenKorean_WhenReadingTheLongTexts_ThenTheirChangedPartReadsAsWritten() {
        let l = L(.ko)
        let text = Dictionary(uniqueKeysWithValues: Self.longTexts.map { ($0.0, $0.1(l)) })
        XCTAssertTrue(text["importConfirmBody"]!.hasSuffix("\n\n이 Mac의 진행은 대체된다. 직전 상태는 백업으로 남는다. (최근 5개)"), text["importConfirmBody"]!)
        XCTAssertTrue(text["restoreConfirmBody"]!.hasSuffix("\n\n현재 상태는 새 스냅샷으로 저장한다."), text["restoreConfirmBody"]!)
        XCTAssertTrue(text["reportMailBody"]!.contains("\n(언제, 어떤 화면에서, 어떻게 됐는지 적을 것)\n"), text["reportMailBody"]!)
    }

    private static func cocoa(_ code: Int) -> NSError { NSError(domain: NSCocoaErrorDomain, code: code) }

    func test_GivenKorean_WhenReadingTheTextsOfTheTable_ThenEachReadsExactlyAsWritten() {
        let l = L(.ko)
        for row in Self.rows {
            XCTAssertEqual(row.text(l), row.expected, row.member)
        }
    }

    /// AC1: every name slot takes both endings, so a particle written into the text cannot pass.
    /// 구구 ends in a vowel, 리자몽 in a consonant, 마릴 in ㄹ (which takes 「로」, not 「으로」).
    func test_GivenNamesWithAndWithoutAFinalConsonant_WhenReadingEveryTextWithAParticle_ThenEachSlotTakesItsOwnParticle() {
        let l = L(.ko)
        let names = [(name: "구구", subject: "구구가", object: "구구를", direction: "구구로"),
                     (name: "리자몽", subject: "리자몽이", object: "리자몽을", direction: "리자몽으로"),
                     (name: "마릴", subject: "마릴이", object: "마릴을", direction: "마릴로")]
        for n in names {
            XCTAssertEqual(l.statusEvolved(n.name), "\(n.direction) 진화했다!")
            XCTAssertEqual(l.notifHatchBody(n.name), "알에서 \(n.subject) 태어났다!")
            XCTAssertEqual(l.notifShinyHatchBody(n.name, odds: 48), "이로치 \(n.subject) 태어났다! (1/48)")
            XCTAssertEqual(l.notifPrayerHatchBody(n.name, prayers: 31, shiny: true), "기도 31번 만에 이로치 \(n.subject) 태어났다!")
            XCTAssertEqual(l.notifPrayerHatchBody(n.name, prayers: 62, shiny: false), "기도 62번 만에 \(n.subject) 태어났다!")
            XCTAssertEqual(l.buyConfirm(n.name), "\(n.object) 구매하겠습니까?")
            XCTAssertEqual(l.eggBuyConfirm(n.name, destination: .party), "\(n.object) 사서 파티에 넣겠습니까?")
            XCTAssertEqual(l.eggBuyConfirm(n.name, destination: .box), "\(n.object) 사서 박스에 넣겠습니까?")
            XCTAssertEqual(l.partyReleaseConfirm(n.name), "\(n.object) 내보내겠습니까? 되돌릴 수 없다.")
            XCTAssertEqual(l.tradeReceivedTitle(n.name), "\(n.object) 받았다!")
            XCTAssertEqual(l.tradeEvolvedTitle(n.name), "\(n.direction) 진화했다!")
            XCTAssertEqual(l.tradeEvolvedDetail(n.name), "\(n.subject) 교환으로 진화했다!")
            XCTAssertEqual(l.pokerusOnsetBody(n.name), "\(n.subject) 포케러스에 걸렸다!")
        }
        // Two slots: (old, new) with opposite endings both ways, and ㄹ in the 「로」 slot.
        for (old, new) in [(names[0], names[1]), (names[1], names[0]), (names[1], names[2])] {
            let pair = "\(old.subject) \(new.direction)"
            XCTAssertEqual(l.notifEvolveBody(from: old.name, to: new.name), "\(pair) 진화했다!")
            XCTAssertEqual(l.notifMegaBody(from: old.name, to: new.name), "\(pair) 메가진화했다!")
            XCTAssertEqual(l.notifPrimalBody(from: old.name, to: new.name), "\(pair) 원시회귀했다!")
            XCTAssertEqual(l.notifMegaRevertBody(from: old.name, to: new.name), "\(pair) 돌아왔다!")
            XCTAssertEqual(l.notifGmaxBody(from: old.name, to: new.name), "\(pair) 거다이맥스했다!")
            XCTAssertEqual(l.tradeEvolvedDetail(new.name, from: old.name), "\(pair) 진화했다!")
        }
    }

    // MARK: - AC2: source scan

    private static let sourceFiles = ["Localization.swift", "LocalizationErrors.swift", "PokerusText.swift", "HiddenEvolutionText.swift"]

    private static func coreSource(_ file: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/PokeTokenBar/Core/\(file)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Every string literal (also multi-line and nested in an interpolation) that holds Hangul; comments are skipped.
    private static func hangulLiterals(in source: String) -> [String] {
        let c = Array(source)
        var i = 0
        var found: [String] = []
        func starts(_ s: String) -> Bool { i + s.count <= c.count && String(c[i..<i + s.count]) == s }
        func literal() {
            let quote = starts("\"\"\"") ? "\"\"\"" : "\""
            i += quote.count
            var body = ""
            while i < c.count, !starts(quote) {
                if starts("\\(") {
                    i += 2
                    var depth = 1
                    while i < c.count, depth > 0 {
                        if c[i] == "\"" { literal(); continue }
                        if c[i] == "(" { depth += 1 }
                        if c[i] == ")" { depth -= 1 }
                        i += 1
                    }
                    body += "\\(…)"
                } else if c[i] == "\\", i + 1 < c.count {
                    body += String(c[i...i + 1]); i += 2
                } else {
                    body.append(c[i]); i += 1
                }
            }
            i += quote.count
            if body.unicodeScalars.contains(where: { (0xAC00...0xD7A3).contains($0.value) }) { found.append(body) }
        }
        while i < c.count {
            if starts("//") { while i < c.count, !c[i].isNewline { i += 1 } }
            else if starts("/*") { while i < c.count, !starts("*/") { i += 1 }; i += 2 }
            else if c[i] == "\"" { literal() }
            else { i += 1 }
        }
        return found
    }

    /// 「~요」/「~니다」 at the end of a word (필요·중요·주요 are not endings, 아니다 is plain style), a dash, or a doubled particle.
    private static let offence = #"((?<![필중주])요|(?<!아)니다)(?![가-힣])|—|이\(가\)|을\(를\)|\(으\)로"#

    private static func offences(in source: String) -> [String] {
        hangulLiterals(in: source).filter { $0.range(of: offence, options: .regularExpression) != nil }
    }

    /// The prayer jokes stay untouched (AC2's exception).
    private static func withoutPrayerQuips(_ source: String) -> String {
        guard let start = source.range(of: "func prayerQuip(_"),
              let end = source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex) else { return source }
        return source.replacingCharacters(in: start.lowerBound..<end.upperBound, with: "")
    }

    func test_GivenASyntheticSource_WhenScanning_ThenEveryKindOfOffenceIsFoundAndNothingElse() {
        let bad = [
            #"t("없어요", "x")"#, #"t("없습니다.", "x")"#, #"t("끝 — 다음", "x")"#, #"t("\(n)이(가) 왔다", "x")"#,
            #"t("\(f("a")) 을(를) 산다", "x")"#, #"t("알(으)로 간다", "x")"#,
            #"t("저장합니다.", "x")"#, #"t("파일입니다", "x")"#, #"t("청구액이 아닙니다.", "x")"#,
            "t(\"\"\"\n  첫 줄\n  백업됩니다.\n  \"\"\", \"x\")", #"t(n > 0 ? "\(n == 1 ? "있어요" : "")" : "", "x")"#,
        ]
        for source in bad { XCTAssertFalse(Self.offences(in: source).isEmpty, source) }
        let good = #"t("필요하다. 중요 항목. 청구액이 아니다.", "x") // 주석이에요 — 괜찮아요"# + "\nt(\"지우겠습니까?\", \"No — yes\")"
        XCTAssertEqual(Self.offences(in: good), [])
    }

    func test_GivenTheFourSourceFiles_WhenScanningKoreanLiterals_ThenNoneHasAPoliteEndingDashOrDoubledParticle() throws {
        for file in Self.sourceFiles {
            let source = try Self.coreSource(file)
            XCTAssertGreaterThan(Self.hangulLiterals(in: source).count, 2, "the scan reads nothing in \(file)")
            XCTAssertEqual(Self.offences(in: Self.withoutPrayerQuips(source)), [], file)
        }
        // Positive control on the real file: the untouched prayer joke is what the pattern does find there.
        let source = try Self.coreSource("Localization.swift")
        XCTAssertTrue(Self.offences(in: source).contains { $0.contains("답변드릴게요") })
    }

    // MARK: - AC3: the other languages

    func test_GivenTheOtherSevenLanguages_WhenReadingTheChangedTexts_ThenNoSentencesAreJoinedByADash() {
        for language in AppLanguage.allCases where language != .ko {
            let l = L(language)
            for (member, read) in Self.rows.map({ ($0.member, $0.text) }) + Self.longTexts {
                let text = read(l)
                XCTAssertNil(text.range(of: "—| – |―", options: .regularExpression), "\(language).\(member): \(text)")
            }
        }
    }

    func test_GivenClausesKoreanDropped_WhenReadingEveryLanguage_ThenNoneKeepsThem() {
        for language in AppLanguage.allCases {
            let l = L(language)
            XCTAssertFalse(l.floatingPetAgentActivityHint.contains("README"), "\(language)")
            XCTAssertFalse(l.limitRefreshHTTPError(401).contains("Codex"), "\(language)")
            XCTAssertFalse(l.limitRefreshNoCredential.contains("Codex"), "\(language)")
        }
    }

    func test_GivenTheExpShare_WhenReadingItsShopDescriptionInEveryLanguage_ThenItIsOneSentenceWithoutEggsOrLevel100() {
        let egg: [AppLanguage: String] = [.ko: "알", .en: "(?i)\\beggs?\\b", .ja: "タマゴ", .es: "(?i)\\bhuevos?\\b",
                                          .fr: "(?i)œufs?", .pt: "(?i)\\bovos?\\b", .de: "\\bEi(er)?\\b|-Ei", .ru: "(?i)яйц|яиц"]
        for language in AppLanguage.allCases {
            let text = L(language).itemDescription(.expShare)
            let ends = text.matches(of: /。|[.!?](?=\s+\p{Lu}|\s*$)/).count
            XCTAssertEqual(ends, 1, "\(language): \(text)")
            XCTAssertFalse(text.contains("100"), "\(language): \(text)")
            XCTAssertNil(text.range(of: egg[language]!, options: .regularExpression), "\(language): \(text)")
        }
    }

    // MARK: - AC4: item descriptions

    func test_GivenAStoneAUseItemAndThePeatBlock_WhenReadingInEveryLanguage_ThenTheThreeDescriptionsDiffer() {
        for language in AppLanguage.allCases {
            let l = L(language)
            let three = [EvolutionItem.fireStone, .tartApple, .peatBlock].map { l.evolutionItemDescription($0) }
            XCTAssertEqual(Set(three).count, 3, "\(language): \(three)")
        }
    }

    func test_GivenEveryUseItem_WhenReadingInEveryLanguage_ThenStonesShareOneTextTheRestAnotherAndTheD67ItemsHaveTheirOwn() {
        XCTAssertEqual(EvolutionItemGroup.stones.items.count, 10)
        for language in AppLanguage.allCases {
            let l = L(language)
            let stones = Set(EvolutionItemGroup.stones.items.map { l.evolutionItemDescription($0) })
            let own: [EvolutionItem] = [.strawberrySweet, .scrollOfDarkness, .scrollOfWaters]   // #159
            let others = Set(EvolutionItemGroup.useItems.items.filter { !own.contains($0) }.map { l.evolutionItemDescription($0) })
            let ownTexts = Set(own.map { l.evolutionItemDescription($0) })
            XCTAssertEqual(stones.count, 1, "\(language)")
            XCTAssertEqual(others.count, 1, "\(language)")
            XCTAssertNotEqual(stones, others, "\(language)")
            XCTAssertEqual(ownTexts.count, 3, "\(language)")
            XCTAssertTrue(ownTexts.isDisjoint(with: stones.union(others)), "\(language)")
        }
    }

    // MARK: - AC5: values keep showing

    /// `shedinjaAppearedBody` is exempt: its new text has no name in any language.
    func test_GivenADistinctMarkerPerValue_WhenReadingAChangedTextInEveryLanguage_ThenEveryMarkerAppears() {
        let a = "ZQXA", b = "ZQXB"
        let cases: [(String, [String], Text)] = [
            ("paceHint", [a], { $0.paceHint(a) }),
            ("streakDaysPending", ["71"], { $0.streakDaysPending(71) }),
            ("recapBestDayLine", [a, b], { $0.recapBestDayLine(a, b) }),
            ("customScanRootsMatches", ["72"], { $0.customScanRootsMatches(72) }),
            ("importSaveDone", ["73", a], { $0.importSaveDone(dex: 73, tokens: a) }),
            ("restoreDoneMessage", ["74", a], { $0.restoreDoneMessage(dex: 74, tokens: a) }),
            ("reportFallback", [a], { $0.reportFallback(a) }),
            ("statusEvolved", [a], { $0.statusEvolved(a) }),
            ("notifHatchBody", [a], { $0.notifHatchBody(a) }),
            ("notifShinyHatchBody", [a, "75"], { $0.notifShinyHatchBody(a, odds: 75) }),
            ("notifPrayerHatchBody shiny", [a, "76"], { $0.notifPrayerHatchBody(a, prayers: 76, shiny: true) }),
            ("notifPrayerHatchBody", [a, "77"], { $0.notifPrayerHatchBody(a, prayers: 77, shiny: false) }),
            ("eggFirstRunHint", [a], { $0.eggFirstRunHint(a) }),
            ("notifEvolveBody", [a, b], { $0.notifEvolveBody(from: a, to: b) }),
            ("notifDittoRevealBody", [a], { $0.notifDittoRevealBody(a) }),
            ("notifShinyDittoRevealBody", [a], { $0.notifShinyDittoRevealBody(a) }),
            ("notifDexRegionCompleteBody", [a], { $0.notifDexRegionCompleteBody(a) }),
            ("notifDexRegionShinyCompleteBody", [a], { $0.notifDexRegionShinyCompleteBody(a) }),
            ("notifDexUnownCompleteBody", ["28"], { $0.notifDexUnownCompleteBody }),
            ("limitRefreshHTTPError", ["401"], { $0.limitRefreshHTTPError(401) }),
            ("limitRefreshRateLimited", ["429"], { $0.limitRefreshRateLimited }),
            ("additionalAccountExpiredHint", [a], { $0.additionalAccountExpiredHint(a) }),
            ("skippedVersion", [a], { $0.skippedVersion(a) }),
            ("updateFound", [a], { $0.updateFound(a) }),
            ("upToDate", [a], { $0.upToDate(a) }),
            ("buyConfirm", [a], { $0.buyConfirm(a) }),
            ("eggBuyConfirm party", [a], { $0.eggBuyConfirm(a, destination: .party) }),
            ("eggBuyConfirm box", [a], { $0.eggBuyConfirm(a, destination: .box) }),
            ("extraBoxDescription", ["78", "\(ExtraBox.maxBoxes)"], { $0.extraBoxDescription(78) }),
            ("extraBoxBuyConfirm", ["80"], { $0.extraBoxBuyConfirm(79) }),
            ("notifMegaBody", [a, b], { $0.notifMegaBody(from: a, to: b) }),
            ("notifPrimalBody", [a, b], { $0.notifPrimalBody(from: a, to: b) }),
            ("notifMegaRevertBody", [a, b], { $0.notifMegaRevertBody(from: a, to: b) }),
            ("notifGmaxBody", [a, b], { $0.notifGmaxBody(from: a, to: b) }),
            ("boxBulkReleaseConfirm", ["81"], { $0.boxBulkReleaseConfirm(81) }),
            ("partyReleaseConfirm", [a], { $0.partyReleaseConfirm(a) }),
            ("tradeIncoming", [a], { $0.tradeIncoming(a) }),
            ("tradeReceivedTitle", [a], { $0.tradeReceivedTitle(a) }),
            ("tradeEvolvedTitle", [a], { $0.tradeEvolvedTitle(a) }),
            ("tradeEvolvedDetail", [a], { $0.tradeEvolvedDetail(a) }),
            ("tradeEvolvedDetail from", [a, b], { $0.tradeEvolvedDetail(a, from: b) }),
            ("pokerusOnsetBody", [a], { $0.pokerusOnsetBody(a) }),
            ("pokerusSpreadBody", [a], { $0.pokerusSpreadBody(a) }),
            ("importConfirmBody", ["82", "83", "ZQXA", "ZQXB", "ZQXC", "ZQXD"], Self.longTexts[0].1),
            ("restoreConfirmBody", ["82", "83", "ZQXA", "ZQXB", "ZQXD"], Self.longTexts[1].1),
            ("reportMailBody", ["ZQXA", "ZQXB"], Self.longTexts[2].1),
        ]
        for language in AppLanguage.allCases {
            let l = L(language)
            for (member, markers, text) in cases {
                let shown = text(l)
                for marker in markers {
                    XCTAssertTrue(shown.contains(marker), "\(language).\(member): \(marker) is missing in \(shown)")
                }
            }
        }
    }
}

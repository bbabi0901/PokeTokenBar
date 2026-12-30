<div align="center">

<img src="assets/icon.png" width="128" alt="PokeTokenBarV2 아이콘">

# PokeTokenBarV2

**당신의 AI 코딩 토큰을 포켓몬으로 — 메뉴바에서.**

[![macOS](https://img.shields.io/badge/macOS-14%2B-0969da)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6-f05138)](https://swift.org)
[![License](https://img.shields.io/badge/license-MIT-3fb950)](LICENSE)



[English](README.md) · **한국어** · [日本語](README.ja.md)

</div>

> **PokeTokenBarV2는 chattymin의 [PokeTokenBar](https://github.com/chattymin/PokeTokenBar)를 바탕으로 한 비공식 포크다.** 원작자가 배포하거나 지원하는 앱이 아니다.
>
> **원작과 다른 점:** 졸업하는 파트너 한 마리 대신 파티 6마리와 박스, #1025까지의 전국도감, 진화 도구·히든 조건·메가진화·거다이맥스·리전폼, 가까운 Mac과의 교환. 이상한 사탕·민트·알 등급·업데이트 확인은 없다.
>
> **빌드와 설치**(릴리스 다운로드와 Homebrew 없음): `./scripts/build-app.sh`가 `/Applications/PokeTokenBarV2.app`을 설치한다. 원작 앱과 함께 켤 수 있다. 처음 켤 때 원작의 세이브와 설정을 복사하고 원본은 고치지 않는다.
>
> 아래의 파티와 진화 이미지는 V2 화면이다. 나머지 스크린샷과 애니메이션은 대부분 원작 앱에서 만든 것이다.

PokeTokenBarV2는 이미 쓰고 있는 AI 코딩 토큰(Claude Code · Codex · Gemini CLI · Antigravity · OpenCode · Hermes Agent · Cursor · Grok CLI · Copilot CLI · Kiro CLI · Pi Agent · omp · omo · Aside · Kimi Code · Devin CLI)을 macOS 메뉴바의 **포켓몬 파티**로 바꾼다. 토큰을 쓰면 알이 부화하고, 실제 진화 라인을 따라 진화하며, 도감이 채워진다. 그 아래에는 정확한 사용량 트래커가 있다. 오늘의 사용량·비용, 공식 5시간/주간 한도를 로컬 로그에서 직접 읽는다.

> 토큰 사용량은 로컬 Claude Code·Codex·Gemini CLI·Antigravity·OpenCode·Hermes Agent·Cursor·Grok CLI·Copilot CLI·Kiro CLI·Pi Agent·omp·omo·Aside·Kimi Code·Devin CLI 데이터에서 직접 읽습니다(`totalTokens` = input + output + cache, 로컬 날짜) — 외부 CLI 불필요. 비공식·비상업 포켓몬 팬 프로젝트 — [라이선스 & 면책](#라이선스--면책) 참고.

## 왜

- **열어보는 게 즐거운 사용량 트래커.** 사용량이 포켓몬을 키웁니다 — 부화하고, 진화하며 도감을 채우죠. 이로치 한 마리가 다시 열어볼 이유가 됩니다.
- 오늘의 토큰 사용량과 비용을 한눈에 — 대시보드도, 브라우저 탭도 필요 없이.
- 공식 한도와 리셋 카운트다운을 추적합니다. OpenCode Go 사용량과 Grok CLI 구독 크레딧도 지원하며, 지원되는 5시간 한도에는 burn-rate 예측을 표시합니다.

<div align="center">
<img src="assets/screenshot-home.png" width="420" alt="팝오버 홈 — 포켓몬, 오늘 토큰, 일별 차트">
</div>

## 어떻게 자라나요

1. 🥚 **평소처럼 코딩한다.** 코딩 도구에서 쓰는 토큰이 알을 품고 대표 포켓몬을 키운다. 따로 돌릴 것은 없다.
2. 🐣 **부화.** [PokéAPI](https://pokeapi.co/)의 실제 진화 라인을 가진 포켓몬이 태어난다. 성격이 하나씩 있고, 드물게 **✨ 이로치**가 태어난다.
3. ⚡ **진화.** 레벨이 오르면 진화 트리를 따라 자란다. 진화 도구, 히든 조건, 교환이 필요한 종도 있다.
4. 👥 **함께 지낸다.** 파티에 6마리, 나머지는 30칸짜리 박스(최대 10개)에 남고, 만난 종은 **도감**에 기록된다.
5. 🛒 **상점.** 사용한 토큰이 재화다. [상점 가격](#상점-가격)을 참고한다.

## 상점 가격

| 상품 | 사용한 토큰 |
| --- | --- |
| 알 | 5억 |
| 진화 도구 | 5억 |
| 추가 박스(30칸) | 10억 |
| 메가스톤 | 12.5억 |
| 다이스프 | 12.5억 |
| 학습장치 | 15억 |
| 빛나는부적 | 50억 |

## 둘러보기

<table>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-v2-party-ko.png" width="300" alt="대표 포켓몬과 파티 포켓몬 5마리가 있는 홈 화면"><br><small>샘플 포켓몬으로 V2 화면을 로컬 렌더링한 이미지다.</small></td>
<td width="55%" valign="middle">
<h3>6마리 파티</h3>
대표 포켓몬이 파티의 맨 앞에 서고 메뉴바에 나온다. 학습장치를 켜면 파티의 다른 포켓몬이 경험치 절반을 받는다. 나머지 포켓몬은 박스에서 지내고, 더 키우지 않을 포켓몬은 놓아줄 수 있다.
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-v2-evolution-ko.png" width="300" alt="암멍이, 치고마, 맨돌핀의 진화 조건"><br><small>샘플 포켓몬으로 V2 화면을 로컬 렌더링한 이미지다.</small></td>
<td width="55%" valign="middle">
<h3>진화 조건</h3>
포켓몬마다 진화에 필요한 조건을 보여 준다. 암멍이는 낮, 황혼, 밤에 따라 다른 모습의 루가루암이 된다. 치고마는 두 족자 중 하나를 쓴다. 함께 있는 파티 포켓몬이나 대표로 지낸 시간 같은 히든 조건은 진화한 종이 도감에 등록되기 전까지 힌트만 나온다.
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/floating-pet.gif" width="340" alt="바탕화면 플로팅 펫 — 호버 콜아웃과 우클릭 메뉴"></td>
<td width="55%" valign="middle">
<h3>🐾 바탕화면에 두기</h3>
파트너를 메뉴바 밖 바탕화면으로 꺼내 48~384px 원하는 크기로 둘 수 있어요. 호버로 오늘 사용량을 보고, 우클릭으로 메뉴를 열고, 드래그로 옮기세요. 알을 클릭하면 기도하고, 부화한 포켓몬을 클릭하면 팝오버를 엽니다. <b>우클릭 → 열기</b>로는 언제든 팝오버를 열 수 있어요. 한도 알림은 말풍선으로도 떠요.
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-pet-interactions-ko.png" width="300" alt="기도·쓰다듬기·에이전트 대기를 각각 렌더링한 펫 샘플"><br><small>실제 UI 컴포넌트 · 샘플 상태</small></td>
<td width="55%" valign="middle">
<h3>작은 반응이 있는 파트너</h3>
플로팅 펫 위로 포인터를 움직여 쓰다듬고, 알을 클릭해 기도해 보세요. 작은 반응, 가끔 나타나는 이벤트 말풍선을 볼 수 있어요. 이 상호작용은 연출이며 기도가 부화 확률이나 성장 보상을 바꾸지는 않습니다. 기도 30회마다 한마디와 함께 사용량을 새로고침할 수 있어요. 에이전트의 작업·입력 대기·완료 반응은 <a href="#에이전트-활동">수동 설정</a> 후 사용할 수 있어요.
</td>
</tr>
<tr>
<td width="55%" valign="middle">
<h3>메뉴바 속 파트너</h3>
대표 포켓몬의 스프라이트(애니메이션이 있으면 움직입니다)가 오늘 토큰 합계(compact, 예: <code>200.7M</code>) 옆에 삽니다. 오늘 비용(<code>$</code>)이나 공식 한도 <code>%</code> 를 더하거나 — 전부 꺼서 캐릭터만 남길 수도 있어요.
<b>설정 → 메뉴바에 표시 → 포켓몬 성장률</b>을 켜면 알의 부화 또는 다음 진화까지의 진행률을 볼 수 있어요.
</td>
<td width="45%" align="center"><img src="assets/menubar.gif" width="240" alt="메뉴바"><br><img src="assets/screenshot-menu-growth-ko.png" width="240" alt="포켓몬 성장률을 표시한 메뉴바"></td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/shiny-banner.gif" width="340" alt="일반 vs 이로치"></td>
<td width="55%" valign="middle">
<h3>✨ 아주 드문 우연, 이로치</h3>
이로치는 메뉴바·홈 카드·도감에서 전용 색으로 표시되고 진화를 거쳐도 유지됩니다. 도감 격자에서도 이로치로 보유한 종을 이로치 색과 ✨로 표시하며, 상세에서 보유한 일반·이로치 모습을 전환합니다. 안농의 격자 아이콘은 A를 유지하고 상세에서 문자와 색을 고릅니다. 전용 알림으로 부화 순간을 알려 줍니다.
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-pokemon-forms-ko.png" width="300" alt="로토무 폼 선택기와 폼별 개체"><br><small>샘플 포켓몬으로 실제 UI를 로컬 렌더링한 이미지입니다.</small></td>
<td width="55%" valign="middle">
<h3>같은 종의 다른 모습까지 수집</h3>
로토무 가전, 쉐이미 랜드폼과 스카이폼, 사철록 계절 모습, 안농 문자 같은 폼과 알로라, 가라르, 히스이, 팔데아의 리전폼을 수집한다. 리전폼이 있는 계열은 부화할 때 20% 확률로 리전폼이 된다. 진화형에만 리전폼이 있으면 진화한 뒤에 모습이 드러난다. 루가루암, 노고고치, 우라오스, 대쓰여너의 모습은 진화할 때 정해진다. 도감에서 수집한 폼 수와 폼별 개체를 보고, 파티의 개체를 대표로 정하면 그 모습이 메뉴바와 바탕화면에 나온다. 모습은 저장과 내보내기에도 유지된다. 리전폼을 뺀 폼의 타입, 능력치, 특성은 기본형 데이터를 표시한다.
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-provider-settings-ko.png" width="300" alt="도구별 추적을 켜고 끄는 설정 화면"></td>
<td width="55%" valign="middle">
<h3>설정에서 취향대로</h3>
<b>설정 → 추적할 프로바이더</b>에서 추적할 도구를 고르세요. 도구를 끄면 해당 프로바이더를 읽지 않고 탭·합계·포켓몬 성장·공식 한도 요청에서 제외합니다. 메뉴바 표시 항목, 새로고침 간격(1–15분/수동), 로그인 시 자동 시작, 사용량과 포켓몬 알림도 설정할 수 있어요. <b>한국어/영어/일본어/스페인어/프랑스어/포르투갈어/독일어/러시아어</b> UI를 지원하며 포켓몬 이름·정보에 번역이 없으면 영어를 사용합니다.
</td>
</tr>
<tr>
<td width="55%" valign="middle">
<h3>📊 공식 한도, 이제 Antigravity 도</h3>
Antigravity 2.0 과 IDE 가 추정치가 아닌 실제 할당량을 보고합니다. Gemini 모델군과 Claude &amp; GPT 모델군이 각각 <b>5시간</b>·<b>주간</b> 버킷과 리셋 카운트다운을 갖고, Claude Code·Codex 와 나란히 표시됩니다. 백그라운드에서는 토큰 파일을 읽고 OAuth 자격증명을 자동 갱신할 수 있습니다. 수동 갱신은 Keychain에 접근할 수 있습니다.
</td>
<td width="45%" align="center"><img src="assets/screenshot-antigravity-limits-ko.png" width="300" alt="Antigravity 공식 한도 — 모델군별 5시간·주간 버킷"></td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-scan-folders-ko.png" width="300" alt="설정 → 고급의 추가 스캔 폴더"></td>
<td width="55%" valign="middle">
<h3>📁 로그가 엉뚱한 데 있다면 직접 지정</h3>
어떤 도구가 세션을 기본 경로 밖에 둔다면 <b>설정 → 고급</b>에서 직접 루트를 추가하세요 — 콤마·줄바꿈 구분, <code>*</code> 와일드카드, 지금 몇 개 폴더가 걸리는지 실시간 표시. 프로바이더마다 목록이 따로라 한 도구의 폴더가 다른 도구의 파서로 넘어가지 않고, 추가한 경로는 기본 경로를 대체하는 게 아니라 더해집니다.
</td>
</tr>
<tr>
<td width="55%" valign="middle">
<h3>🔑 Keychain 없이 공식 한도</h3>
캐시된 한도 토큰이 만료되면 공식 Claude 한도가 갱신을 누를 때까지 멈추고, 그 갱신이 Keychain 암호 팝업을 띄울 수 있었습니다. 대신 <b>설정 → 고급</b>에 <b>claude.ai 세션 키</b>를 붙여넣으세요 — 한도를 claude.ai 에서 바로 읽어 Keychain 을 아예 건드리지 않고, 자동 폴링이 최신 상태를 유지하며, 저장하는 순간 키를 검증합니다.
</td>
<td width="45%" align="center"><img src="assets/screenshot-session-key-ko.png" width="300" alt="설정 → 고급의 claude.ai 세션 키"></td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-model-breakdown-ko.png" width="300" alt="Pi 의 모델별 토큰 내역"></td>
<td width="55%" valign="middle">
<h3>🧮 세션 로그 하나, 모델 여럿</h3>
Pi는 모델 여러 개를 세션 로그 하나로 흘려보낼 수 있습니다. 이제 사용량이 일률적인 "pi" 가 아니라 <b>실제 모델 id</b> 로 귀속되고, 하루에 여러 모델을 썼다면 팝오버가 오늘 토큰을 모델별로 큰 순서대로 풀어 보여줍니다.
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-pokemon-profile-ko.png" width="300" alt="포켓몬마다 고유한 프로필"></td>
<td width="55%" valign="middle">
<h3>포켓몬마다 고유한 프로필</h3>
<b>도감</b>에서 종을 열면 개체별 레벨·성별·성격·특성·개체값·계산된 능력치를 확인할 수 있습니다. 종 설명과 특성은 선택 언어로 표시하고, PokéAPI에 번역이 없으면 영어를 사용합니다.
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-activity-views-ko.png" width="300" alt="막대 차트의 기간 선택과 16주 활동 격자"></td>
<td width="55%" valign="middle">
<h3>원하는 방식으로 보는 활동</h3>
막대 차트 제목에서 <b>7일·14일·21일·이번 달</b>을 고르세요. 여러 도구를 쓰면 막대가 도구별로 쌓이고, 호버로 일별 합계와 도구별 내역을 확인합니다. <b>차트를 클릭</b>하면 <b>16주 활동 격자</b>로 전환되며, 격자는 막대 차트의 선택 기간과 별개로 표시돼요. 조용한 날에도 로컬에 저장된 기록과 이름이 붙은 회고 버튼을 볼 수 있고, 이틀 이상 사용하면 불꽃 배지에 연속 사용 일수가 나타납니다.
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-quota-alignment-ko.png" width="300" alt="한눈에 읽는 한도"></td>
<td width="55%" valign="middle">
<h3>한눈에 읽는 한도</h3>
리셋 카운트다운에 실제 시각을 함께 표시하고, 모든 한도 행의 강조색 퍼센트를 오른쪽 끝에 정렬합니다. 설정에서 사용량·남은량을 고르면 숫자와 그래프가 모두 같은 기준으로 바뀝니다.
</td>
</tr>
</table>

## 이 밖에도

- **지닌 도구** — 포켓몬을 선택하고 가방 버튼을 누르면 도구를 줄 수 있다. 이미 도구를 지닌 포켓몬은 도구 아이콘을 눌러 도구를 바꾸거나 돌려받는다. 한 마리는 도구를 하나만 지닐 수 있다.
- **메가진화** — 메가스톤을 지닌 포켓몬은 메가진화를 무료로 몇 번이든 켜고 끈다. 레쿠쟈는 메가스톤이 필요 없다.
- **거다이맥스** — 거다이맥스할 수 있는 종(리전폼은 제외)에게 다이스프를 한 번 먹이면 거다이맥스를 무료로 켜고 끈다.
- **교환** — V2를 켠 가까운 Mac과 박스의 포켓몬이나 알을 하나씩 맞바꾼다. 양쪽이 모두 확인해야 교환된다. 교환으로 진화하는 포켓몬은 조건이 맞으면 받는 순간 진화하고, 포켓몬마다 어버이가 기록된다.
- **포케러스** — 토큰을 쓴 날 대표 포켓몬이 걸릴 수 있고, 파티의 옆자리 포켓몬에게 옮을 수 있다. 걸린 포켓몬은 1~4일 동안 경험치를 2배로 받는다.
- **성장 진행도** — 최종 진화형을 이미 보유한 계보에서 부화하면 <b>2배 빠르게</b> 자랍니다. 홈의 부화·성장 막대에 마우스를 올리면 사용량·목표와 진행률을 볼 수 있습니다.
- **메뉴바 바로가기** — 우클릭·Control 클릭으로 오늘 요약, 새로고침, 도감, 설정, 플로팅 펫 표시·숨김, 종료 메뉴를 엽니다.
- **저전력 모드** — 메뉴바 애니메이션을 배터리 절약 품질로 계속 표시합니다.
- **재연결 시 새로고침** — 네트워크가 복구되면 사용량과 한도를 새로고침합니다.
- **애니메이션 품질** — 메뉴바 스프라이트와 플로팅 펫이 얼마나 부드럽게 움직일지 고릅니다(배터리 절약 / 기본 / 부드럽게). 상시 표시되는 두 표면이 같은 설정을 씁니다. 기본값 "배터리 절약"은 이 설정이 생기기 전과 같은 프레임 레이트이고, "기본"·"부드럽게"는 배터리를 더 씁니다(실측 유휴 CPU 약 1.8% / 약 5.1%).
- **인터랙티브 플로팅 펫** — 호버로 오늘 사용량, 포인터로 쓰다듬기, 알 클릭으로 기도, 부화한 포켓몬 클릭으로 팝오버 열기, 우클릭으로 메뉴를 엽니다. 알림과 작은 이벤트는 말풍선으로 표시해요.
- **서비스별 탭** — Claude Code·Codex·Gemini CLI·Antigravity·OpenCode·Hermes Agent·Cursor·Grok CLI·Copilot CLI·Kiro CLI·Pi Agent·omp·omo·Aside·Kimi Code·Devin CLI 중 2개 이상 감지되면 작은 탭으로 상세를 서비스별 전환(오늘 합계는 통합 유지).
- **공식 한도** — Claude·Codex·Antigravity의 한도와 리셋 카운트다운, OpenCode Go의 5시간·주간·월간 사용량, Grok CLI의 주간 구독 크레딧을 확인하세요. 표시되는 한도는 도구의 로그인·구독 상태에 따라 달라집니다.
- **연속 사용 일수** — 이틀 이상 연속 사용하면 회고 버튼 옆 불꽃에 일수가 표시됩니다. 오늘 첫 사용으로 기록을 이어가기 전에는 회색으로 표시돼요.
- **스프라이트 복구** — 애니메이션 다운로드에 실패하면 대체 이미지를 유지하면서 자동으로 재시도합니다.
- **추가 스캔 폴더** — 기본 경로 밖에 있는 로그를 위해 프로바이더별로 스캔 루트를 더 지정 (설정 → 고급).
- **여러 Claude 계정** — 설정 폴더(`CLAUDE_CONFIG_DIR`)마다 따로 로그인한 Claude Code 계정은 공식 한도 아래에 각자의 탭이 생기고, 게이지·알림·오늘/이번 달 토큰을 따로 보여 줍니다. `~/.claude-*` 폴더와 export 된 `CLAUDE_CONFIG_DIR` 은 자동으로 찾고, 다른 위치는 설정 → 고급에서 추가합니다. 메뉴바 한도 %·컴패니언 기분·예측은 마지막으로 사용한 계정을 따릅니다(설정 → 일반 → 추적할 Claude 계정). 계정마다 claude.ai 세션 키를 따로 넣을 수 있어(설정 → 고급), Keychain 없이도 그 계정의 한도가 계속 갱신됩니다.
- **소진 예측** — 현재 5시간 창이 100%에 도달할 시각 예측.
- **사용량 돌아보기** — 주·월·연 단위의 포켓몬 도감 스타일 요약(합계·게이지·이전 기간 비교·최고의 날·최장 연속). 게이지에 마우스를 올리면 날짜와 축약하지 않은 토큰 수를 보고, 이번 주/이번 달/올해 버튼으로 현재 기간에 바로 돌아옵니다. 기록은 올해와 작년분을 로컬에 보관합니다.

- **로컬 저장 백업** — 자동 스냅샷과 손상 복구를 지원하며 설정에서 이전 저장 상태를 복원할 수 있습니다. 백업 기록은 접힌 상태로 시작하며 펼쳐서 확인합니다. **스냅샷 만들기**는 목록 밖에서 바로 사용할 수 있습니다.
- **포켓몬 폼 수집** — 다른 폼과 리전폼을 수집하고 폼별 개체를 확인한다. 모습은 진화와 저장, 내보내기에도 이어지고 기존 안농 문자 저장도 읽는다. [폼 목록](docs/reference/pokemon-forms.md)을 참고한다.
- **한도 사용 페이스** — 게이지의 경과 시간 표식과 6단계 색상으로 사용 속도를 확인합니다. 메뉴바 한도 비율도 같은 색상을 사용합니다.

<img src="assets/screenshot-usage-recap-ko.png" width="360" alt="선택한 기간의 사용량 돌아보기">

<small>위 홈·설정·폼·활동·펫 상호작용·회고 이미지는 샘플 데이터로 실제 UI를 로컬 렌더링한 이미지입니다. 펫 보드는 별도로 렌더링한 실제 UI 컴포넌트를 조합했습니다. GIF는 설명용 데모이며 이전 배치를 보여줄 수 있습니다.</small>

## 에이전트 활동

플로팅 펫이 AI 코딩 에이전트의 상태를 따라 움직입니다. 에이전트가 일하는 동안 들썩이고, 입력이 필요하면 말풍선으로 부르고, 작업이 끝나면 마우스 커서 옆으로 달려옵니다. 에이전트는 URL 로 상태를 알립니다:

설정은 선택 사항이며 수동으로 진행합니다. PokeTokenBarV2가 에이전트 훅을 설치하거나 에이전트 설정 파일을 수정하지는 않습니다. 플로팅 펫과 **에이전트 활동에 반응**을 켜고 아래 훅을 추가하세요.

```text
poketokenbarv2://agent?state=<working|waiting|done|idle>[&label=<name>][&message=<text>]
```

- `label` 과 `message` 는 선택 사항입니다. URL 인코딩해서 넘기면 일반 텍스트로 표시됩니다. `label`(최대 24자)은 에이전트 이름이라, 여러 에이전트가 동시에 돌아도 각자 상태를 따로 가집니다. label 이 없으면 모든 이벤트가 하나의 에이전트로 처리됩니다.
- `working` 은 10분 동안 새 소식이 없으면 평소 상태로 돌아갑니다. `done` 은 약 6초 표시된 뒤 펫이 원래 자리로 돌아가고, `waiting` 은 그 에이전트의 다음 이벤트가 오거나 펫을 클릭할 때까지 남습니다.
- 에이전트가 여럿이면 질문이 먼저입니다. 말풍선에는 가장 최근에 기다리기 시작한 에이전트와 더 기다리는 수가 표시되고, 하나라도 일하는 동안 펫은 계속 들썩입니다. `done` 은 몇 초 동안 label 을 보여 준 뒤 이전 말풍선으로 돌아갑니다. 펫을 클릭하면 모든 질문이 지워지고, 알을 표시 중이면 기도하고 부화한 포켓몬이면 팝오버를 엽니다. 알을 표시 중일 때는 우클릭 → 열기로 팝오버를 여세요. label 은 최대 8개까지 추적합니다.
- 한도 알림 말풍선이 우선합니다. 동작 줄이기나 저전력 모드에선 움직이지 않고 말풍선만 띄웁니다.
- 플로팅 펫이 꺼져 있으면 아무 일도 일어나지 않습니다. 반응을 끄려면 **설정 → 플로팅 펫 → 에이전트 활동에 반응**.

**Claude Code** — 아래 내용을 `~/.claude/poketokenbarv2.sh` 로 저장합니다. 세션마다 프로젝트 폴더 이름을 label 로 붙이므로, 같은 폴더의 두 세션은 label 하나를 같이 씁니다. `pgrep` 은 앱을 종료한 뒤 훅이 앱을 다시 띄우지 않게 하고, `open -g` 는 터미널 포커스를 빼앗지 않습니다.

```sh
#!/bin/sh
# PokeTokenBar agent hook: sh ~/.claude/poketokenbarv2.sh <working|waiting|done>
# Labels the agent with the project folder name, percent-encoded (perl ships with macOS).
pgrep -xq PokeTokenBarV2 || exit 0
label=$(printf %s "${CLAUDE_PROJECT_DIR##*/}" | perl -pe 's/([^A-Za-z0-9._~-])/sprintf("%%%02X", ord $1)/ge')
open -g "poketokenbarv2://agent?state=$1&label=$label" >/dev/null 2>&1
exit 0
```

그다음 `~/.claude/settings.json` 에 훅을 추가합니다. `Notification` 의 matcher 는 Claude Code 의 유휴 알림을 걸러 냅니다. 이게 없으면 턴이 끝날 때마다 "waiting" 말풍선이 남습니다. 턴을 중단하면(Esc) `Stop` 이 오지 않아, 10분 제한이 지나거나 `idle` 을 보낼 때까지 펫이 일하는 상태로 남습니다.

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh working || true" }] }],
    "PostToolUse": [{ "matcher": "*", "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh working || true" }] }],
    "PreToolUse": [{ "matcher": "AskUserQuestion", "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh waiting || true" }] }],
    "Notification": [{ "matcher": "permission_prompt|elicitation_dialog", "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh waiting || true" }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh done || true" }] }]
  }
}
```

**다른 에이전트** — 훅이나 스크립트에서 URL 을 열면 됩니다. 예: `pgrep -xq PokeTokenBarV2 && open -g 'poketokenbarv2://agent?state=done&label=my-app&message=Build%20passed' >/dev/null 2>&1 || true`

## 지원 도구

| 도구 | 집계 범위 | 공식 한도 |
|---|---|---|
| **Claude Code** | 오늘 · 5시간 블록 · 주 · 월 | ✅ 5시간 / 주간 |
| **Codex** | 오늘 · 주 · 월 | ✅ 5시간 / 주간 |
| **Gemini CLI** | 오늘 · 주 · 월 | — |
| **Antigravity** | 오늘 · 5시간 블록 · 주 · 월 | ✅ 5시간 / 주간 |
| **OpenCode** | 오늘 · 5시간 블록 · 주 · 월 | ✅ 5시간 / 주간 / 월간 (OpenCode Go) |
| **Hermes Agent** | 오늘 · 5시간 블록 · 주 · 월 | — |
| **Cursor** | 오늘 · 5시간 블록 · 주 · 월 | — |
| **Grok Build CLI** | 오늘 · 5시간 블록 · 주 · 월 | ✅ 크레딧 한도 (주간) |
| **Copilot CLI** | 오늘 · 5시간 블록 · 주 · 월 | — |
| **Kiro CLI** | 오늘 · 5시간 블록 · 주 · 월 | — (추정치) |
| **Pi Agent** | 오늘 · 5시간 블록 · 주 · 월 | — |
| **omp** (oh-my-pi) | 오늘 · 5시간 블록 · 주 · 월 | — |
| **omo** (senpi) | 오늘 · 5시간 블록 · 주 · 월 | — |
| **Aside** | 오늘 · 5시간 블록 · 주 · 월 | — |
| **Kimi Code** | 오늘 · 5시간 블록 · 주 · 월 | — |
| **Devin CLI** | 오늘 · 5시간 블록 · 주 · 월 | — |

Grok 토큰 사용량은 Grok Build CLI의 로컬 세션 로그에서, 주간 구독 크레딧은 CLI에 저장된 로그인으로 읽습니다. 로그인이 만료되면 Grok CLI를 한 번 실행해 갱신하세요. OpenCode Go 한도는 OpenCode가 저장한 Go API 키를 사용합니다. Grok Bot의 클라우드 사용량과 해당 클라우드 구독 한도는 연동하지 않습니다.

모두 로컬에서 읽습니다 — 외부 사용량 CLI 불필요. 도구는 프로바이더 구현과 등록으로 추가합니다([CONTRIBUTING.ko.md](CONTRIBUTING.ko.md) 참고).

## 설치

macOS 14 이상과 Swift 6 툴체인이 필요하다.

```sh
git clone https://github.com/bbabi0901/PokeTokenBarV2.git
cd PokeTokenBarV2
./scripts/build-app.sh       # release → PokeTokenBarV2.app → /Applications
```

## 데이터 소스

| 소스 | 용도 | 비고 |
|---|---|---|
| `~/.claude/projects/**/*.jsonl`, `<설정 폴더>/projects/**/*.jsonl` | Claude Code daily/blocks/weekly/monthly | 직접 읽음; 메시지 id 로 중복제거; 증분 캐시 |
| `~/.claude.json`, `~/.claude-*/.claude.json` | Claude 계정: 로그인된 설정 폴더와 계정 이름 | `oauthAccount` 블록만 사용; export 된 `CLAUDE_CONFIG_DIR` 과 설정 → 고급의 폴더도 포함 |
| `~/.claude/history.jsonl`, `<설정 폴더>/history.jsonl` | 계정별 Claude 토큰; 마지막으로 사용한 계정 | 세션 id 와 프롬프트 시각만 읽고 프롬프트 내용은 읽지 않음; 새로 추가된 줄만 읽음 |
| `~/.gemini/tmp/**/chats/*.json(l)` | Gemini CLI daily/monthly | 세션 레코드(메시지별 `tokens`); 주간 = daily 합산 |
| `~/.gemini/antigravity/conversations/*.db`<br>`~/.gemini/antigravity-cli/conversations/*.db`<br>`~/.gemini/antigravity-ide/conversations/*.db` | Antigravity daily/blocks/weekly/monthly | SQLite 읽기 전용; Cascade protobuf blob 의 호출별 사용량; Antigravity 2.0/Core, CLI, IDE 모두 지원; Gemini 에 합산하지 않는 별도 프로바이더; 구독제라 비용은 추정하지 않음 |
| `~/.codex/sessions/**/*.jsonl` | Codex daily/monthly | `token_count` 이벤트; 주간 = daily 합산 |
| `~/.local/share/opencode/opencode.db` | OpenCode daily/blocks/weekly/monthly | SQLite 읽기 전용; 레거시 `storage/message` JSON도 지원 |
| `~/.hermes/state.db` | Hermes Agent daily/blocks/weekly/monthly | SQLite 읽기 전용; 세션 토큰 합계와 저장된 비용 |
| `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb` | Cursor daily/blocks/weekly/monthly | SQLite 읽기 전용 폴백(`cursorDiskKV` 버블 엔트리의 `tokenCount`); 로그인 상태면 `cursor.com` 대시보드 API 가 기본 소스(개인정보 항목 참고) |
| `cursor.com`(대시보드 API) | Cursor daily/blocks/weekly/monthly | 비공식 JSON endpoint(`get-filtered-usage-events`); 세션은 `state.vscdb` 의 `cursorAuth/accessToken` 또는 `CURSOR_SESSION_TOKEN`; 프로바이더가 새로고침될 때마다 다시 가져옴; 네트워크 실패 시 계정별로 분리된 최대 6시간 이내의 디스크 캐시로 대체; `CURSOR_USAGE_API=0` 으로 비활성화 |
| `opencode.ai`(OpenCode Go 사용량 API) | OpenCode Go 공식 5시간 / 주간 / 월간 사용률 | opencode.ai 콘솔이 쓰는 비공식 JSON 엔드포인트(`/zen/go/v1/usage`); `opencode.db` 의 `credential` 테이블에 저장된 OpenCode Go API 키(없으면 `auth.json`)를 Bearer 로 사용; Go 키가 있을 때만 호출하고, 실패하면 한도만 숨김 |
| `cli-chat-proxy.grok.com`(Grok 결제 API) | Grok 공식 크레딧 한도(현재 기간) | Grok CLI `/usage` 화면이 쓰는 비공식 JSON 엔드포인트(`/v1/billing?format=credits`); `$GROK_HOME/auth.json`(기본 `~/.grok`)의 액세스 토큰을 Bearer 로 사용; 토큰을 직접 갱신하지 않아 로그인이 만료되면 Grok 을 한 번 실행하라고 안내; 실패하면 한도만 숨김 |
| `api2.cursor.sh`(대시보드 한도 API) | Cursor 공식 월간 included usage | Connect RPC `GetCurrentPeriodUsage`; `state.vscdb` 또는 `CURSOR_SESSION_TOKEN` 의 Bearer JWT; usage events 와 같은 비활성화 스위치 |
| `~/.grok/sessions/**/updates.jsonl` | Grok Build CLI daily/blocks/weekly/monthly | `turn_completed` 레코드(턴 단위 `usage`, 서버 보고 비용); `$GROK_HOME` 설정 시 그 경로; 서브에이전트 세션은 토큰이 부모 턴에 이미 포함돼 제외 |
| `~/.copilot/session-store.db` | Copilot CLI daily/blocks/weekly/monthly | SQLite 읽기 전용; `assistant_usage_events` 1행 = API 호출 1건; `$COPILOT_HOME` 설정 시 그 경로; `input_tokens` 에 캐시 프롬프트가 이미 포함돼 캐시 read/write 를 빼고 집계; premium request 과금이라 비용은 추정하지 않음 |
| `~/Library/Application Support/kiro-cli/data.sqlite3`<br>`~/.kiro/sessions/cli/*.jsonl`<br>`~/.kiro/sessions/<ws>/<session>/messages.jsonl` | Kiro CLI daily/blocks/weekly/monthly | 2.20 이전 SQLite + 2.20+/`--v3` JSONL; 어느 쪽도 실제 토큰 수를 저장하지 않아 input 은 매 턴 재전송되는 누적 대화 텍스트를 바이트÷4 로 **추정**; `usage_summary` 크레딧은 USD 로 바꾸지 않음; `/clear`·압축으로 지워진 SQLite 대화의 이미 집계된 토큰은 앱을 재시작하기 전까지 계속 집계; `$KIRO_CLI_HOME`·`$KIRO_HOME` 지원 |
| `~/.pi/agent/sessions/**/*.jsonl` | Pi Agent daily/blocks/weekly/monthly | 모든 프로젝트의 저장된 usage를 직접 집계; `$PI_CODING_AGENT_DIR`·`$PI_CODING_AGENT_SESSION_DIR` override 지원; output에는 reasoning이 이미 포함되어 별도 합산하지 않음; fork 복사본은 entry ID로 중복 제거; 기록된 비용 사용 |
| `~/.omp/agent/sessions/**/*.jsonl` | omp (oh-my-pi) daily/blocks/weekly/monthly | pi 포맷 세션 JSONL; 모든 assistant `usage` 이벤트를 합산(되돌린 분기도 이미 청구된 토큰)하고 서브에이전트 세션 파일도 부모에 합산되지 않으므로 함께 집계; `$OMP_CODING_AGENT_DIR` 지원; 이벤트별 `cost` 가 기록돼 있으면 그대로 신뢰; `bridge/` 아래 변환 사본은 원본이 이미 집계되므로 제외 |
| `~/.omo/agent/sessions/**/*.jsonl`<br>`~/.senpi/agent/sessions/**/*.jsonl` | omo (senpi) daily/blocks/weekly/monthly | senpi `docs/session-format.md` 의 pi 포맷 JSONL; assistant usage, 중첩 `toolResult.usage`, compaction/branch-summary usage 를 합산; output 에 reasoning 이 이미 포함; `cacheWrite1h` 는 cache write 에 더함; `$OMO_CODING_AGENT_DIR`·`$SENPI_CODING_AGENT_DIR` 지원; 기록된 `usage.cost` 는 가격 추정치이지 구독 청구액이 아님 |
| `~/.aside/u/*/state.db` | Aside daily/blocks/weekly/monthly | SQLite 턴 합계 읽기 전용; 삭제된 턴은 스캔 캐시 초기화까지 집계 유지; 기록된 비용만 사용 |
| `~/.kimi-code/sessions/**/agents/*/wire.jsonl` | Kimi Code daily/blocks/weekly/monthly | 모든 `usage.record`(요청 단위, `turn`·`session` 스코프)를 메인·서브에이전트 wire 파일 전체에서 합산; `$KIMI_CODE_HOME` 과 Kimi 데스크톱 런타임 루트 지원; `/fork` 사본은 레코드 내용으로 중복 제거; Kimi 는 비용을 기록하지 않아 비용은 '없음'으로 표시 |
| `~/.local/share/devin/cli/sessions.db` | Devin CLI daily/blocks/weekly/monthly | SQLite 읽기 전용; `message_nodes`의 metrics와 세션 모델을 연결; input과 캐시 토큰은 별도 집계; 같은 세션의 분기 사본은 message ID로 중복 제거; `$XDG_DATA_HOME`과 추가 스캔 폴더 지원; 비용은 추정하지 않음 |
| Keychain(`Claude Code-credentials`, 다른 설정 폴더마다 `Claude Code-credentials-<hash>`) / `<설정 폴더>/.credentials.json` → `api.anthropic.com` | 계정별 Claude 공식 5h/주간 % | 비공식 endpoint; Keychain 은 **갱신 버튼을 누를 때만** 읽음 — 자동 폴링은 읽지 않음 |
| `codex app-server` | Codex 공식 5h/주간 % | 로컬 자식 프로세스; 계정 snapshot만, 모델 turn 없음 |
| [PokéAPI](https://pokeapi.co/) — `pokeapi.co`, `graphql.pokeapi.co` | 포켓몬 종·능력치·특성·진화 | 런타임 fetch; 로컬 캐시, 번들 안 함 |
| `raw.githubusercontent.com/PokeAPI/sprites` | 포켓몬·아이템 스프라이트 | 런타임 fetch; Application Support 에 캐시, 번들 안 함 |
| `status.claude.com`, `status.openai.com` | 프로바이더 장애 배너 | statuspage 요약; 표시 전용 — 설정에서 끌 수 있음 |

로그가 **위 기본 경로 밖**에 있으면 **설정 → 고급 → 추가 스캔 폴더**에 그 폴더를 넣습니다. 프로바이더를 먼저 고르세요 — 폴더는 그 프로바이더만 파싱하므로, Gemini 칸에 Claude 로그를 넣으면 토큰이 잘못 귀속됩니다. 추가 폴더는 기본 위치에 *더해질* 뿐 대체하지 않습니다.

## 프라이버시 & 권한

- **온디바이스 우선.** 토큰 사용량은 로컬 Claude Code·Codex·Gemini CLI·Antigravity·OpenCode·Hermes Agent·Cursor·Grok CLI·Copilot CLI·Kiro CLI·Pi Agent·omp·omo·Aside·Kimi Code·Devin CLI 데이터에서 직접 읽습니다. 사용량을 업로드하거나 모델 turn을 실행하지 않습니다. Claude 사용량을 계정별로 나누려고 설정 폴더마다 `history.jsonl` 에서 세션 id 와 프롬프트 시각만 읽습니다. 프롬프트 내용은 읽지 않고 Mac 밖으로 보내지도 않습니다.
- **외부 요청.** 앱은 완전 오프라인이 아닙니다. 14개 호스트에 접속합니다 — `pokeapi.co`·`graphql.pokeapi.co`(종·진화), `raw.githubusercontent.com`(스프라이트), `api.anthropic.com`(Claude 공식 한도), `claude.ai`(설정에서 claude.ai 세션 키를 저장한 경우의 Claude 공식 한도 — 그 키만, 프롬프트·프로젝트 경로 없음), `cursor.com`(로컬에서 Cursor 에 로그인한 경우 Cursor 사용량 요약 — 세션 자격증명만, 프롬프트·프로젝트 경로 없음), `api2.cursor.sh`(Cursor 공식 월간 included usage — Bearer JWT만, IDE 로그인과 동일한 자격증명), `opencode.ai`(로컬에 OpenCode Go 키가 연결된 경우의 OpenCode Go 공식 한도 — API 키만), `cli-chat-proxy.grok.com`(Grok CLI 에 로그인한 경우의 Grok 공식 크레딧 한도 — 액세스 토큰만), `cloudcode-pa.googleapis.com`·`daily-cloudcode-pa.googleapis.com`(Antigravity 공식 한도)와 `oauth2.googleapis.com`(토큰 갱신), `status.claude.com`·`status.openai.com`(장애 배너 — 설정에서 끌 수 있음). **어느 요청에도 사용량 로그·프롬프트·프로젝트 경로는 담기지 않습니다** — 요청 자체만 나갑니다(Cursor 는 웹 대시보드와 동일하게 본인 사용량 행을 가져오기 위해 세션 쿠키를 보냅니다).
- **가까운 Mac과의 교환.** 교환 화면을 열어 둔 동안 같은 로컬 네트워크에 있거나 무선으로 직접 닿는 가까운 Mac을 찾고, 그 Mac에 내 트레이너 이름과 앱이 무작위로 만든 기기 ID를 알린다. 트레이너 이름의 기본값은 Mac 이름이고 설정에서 바꾼다. 내놓은 포켓몬과 그 포켓몬의 어버이 정보는 양쪽이 확인하기 전, 내놓는 순간 상대에게 전송된다. 처음에는 macOS가 로컬 네트워크 접근을 허용할지 묻는다.
- **Keychain(선택).** Claude OAuth 자격증명은 **갱신 버튼을 누를 때만** 읽습니다(설정, 또는 팝오버의 한도 행). 자동 폴링은 Keychain 을 건드리지 않으므로 비밀번호 프롬프트가 뜨지 않고, `~/.claude/.credentials.json` 이 있으면 매 폴마다 다시 읽어 `/login` 으로 계정을 바꿔도 갱신 버튼 없이 따라갑니다. 토큰은 메모리에만 두며 **앱 자체 Keychain 항목은 만들지 않습니다.** 자격증명 파일이 없으면 캐시 토큰이 만료될 때까지(또는 갱신 버튼을 누를 때까지) 한도는 이전 값으로 남습니다. 설정에서 끄면 한도 섹션만 숨겨집니다. Claude 계정이 여러 개면 갱신할 때 다른 설정 폴더의 항목도 폴더마다 한 번씩 읽고, 프롬프트를 거절하면 나머지는 묻지 않습니다.
- **포켓몬 데이터와 에셋**은 런타임에 PokéAPI에서 받아오며 `~/Library/Application Support/PokeTokenBarV2/`에만 캐시됩니다. 생성된 개체값(IV·성별·특성 등)은 값이 변하지 않도록 로컬 파트너 세이브에 저장됩니다. 앱 바이너리와 릴리스 아티팩트에는 포켓몬 에셋이 포함되지 않습니다.

## 기여자

크기에 상관없이 모든 기여를 환영합니다 — 빌드·테스트·풀 리퀘스트 방법은 [CONTRIBUTING.ko.md](CONTRIBUTING.ko.md)를 참고하세요.

[![Contributors](https://contrib.rocks/image?repo=bbabi0901/PokeTokenBarV2)](https://github.com/bbabi0901/PokeTokenBarV2/graphs/contributors)

## 라이선스 & 면책

**MIT** — [LICENSE](LICENSE) 참고. MIT는 본 프로젝트의 **원본 소스 코드에만** 적용되며, 앱을 통해 접근하는 제3자의 상표·아트워크·데이터에 대한 권리는 부여하지 않습니다.

PokeTokenBar는 **비공식·비상업 팬 프로젝트**입니다. **Nintendo, Game Freak, Creatures Inc., The Pokémon Company와 제휴·보증·후원·승인 관계가 없습니다.** "포켓몬(Pokémon)"과 관련 명칭·캐릭터·이미지는 각 권리자의 상표 및 저작물이며, 본 프로젝트는 어떤 포켓몬 지식재산에 대해서도 소유권이나 권리를 주장하지 않습니다.

- **앱 바이너리와 릴리스 아티팩트에는 포켓몬 에셋이 포함되지 않습니다.** 포켓몬 종 데이터와 스프라이트는 공개 [PokéAPI](https://pokeapi.co)에서 **런타임에** 받아 사용자 기기에 로컬 캐시되며, PokéAPI를 통해 제공되는 스프라이트 이미지의 권리는 각 권리자에게 있습니다.
- 저장소 문서(스크린샷/GIF)에 보이는 포켓몬 이미지는 앱 기능 설명 목적으로만 표시됩니다.
- 본 앱은 **개인적·비상업적 용도로만** 무료 제공됩니다.
- 권리자께서 본 프로젝트에 대해 우려가 있으시면 이슈를 열거나 메인테이너에게 연락 주시면 신속히 대응하겠습니다.

*본 프로젝트는 어떠한 보증도 없이 "있는 그대로" 제공됩니다. 본 고지는 법률 자문이 아닙니다.*

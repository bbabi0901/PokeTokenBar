# Repository instructions

Read `CLAUDE.md` for the repository's contribution, testing, and release instructions.

## Pull requests

When creating, preparing, or updating a PR, use `.agents/skills/prepare-pr/SKILL.md`. This repository's rules take precedence over a personal PR skill's default title or body format.

Use an English Conventional Commits title and fill out `.github/PULL_REQUEST_TEMPLATE.md` with the actual changes and validation results. Mark checklist items complete only when supported by the work performed.

Every PR with a visible UI change must embed images in `UI changes`: actual screenshots, local renders of the production UI, or clearly labeled illustrations of the changed UI are accepted. Include before/after images for an existing screen; for a new screen, explain that no previous screen exists and include its image. Text alone does not satisfy this requirement. If images are missing, the agent must produce and attach them as part of the authorized PR work without asking the user to supply them. Try suitable generation and attachment alternatives before declaring a blocker. Keep publication pending only when a concrete failure still prevents completion, and report the attempted methods and required user action. Remove `UI changes` only when there is no visible UI change.

# Agent harness (gen4)

아래는 포크 v2 작업(`fork/v2`)에 쓰는 AI 에이전트 개발 하네스의 규칙이다. 위 「Pull requests」는 upstream 기여 PR에, 아래는 `/feature`로 도는 포크 내부 PR에 적용한다. 둘이 어긋나면 「프로젝트 부록」이 정한다.

## 개요

- 목적: Claude Code·Codex 등의 토큰 사용량으로 포켓몬을 키우는 macOS 메뉴 막대 앱. 포크 v2는 파티·박스·도감·도구 진화·로컬 교환을 더한다(`docs/fork/v2-design.md`).
- 이 레포는 AI 에이전트 개발 하네스(gen4)를 쓴다. 왜 이렇게 나눴는지는 ADR 0001(`adrDir` 안).

## 명령

명령의 정본은 `.claude/harness.config.json`의 `commands`다. 훅과 에이전트가 거기서 읽는다.

- `verify` — 타입·포맷·테스트·빌드. 커밋·PR 전 필수
- `test` — 단위·시나리오 테스트
- `pr:merge <N>` — 사람이 터미널에서 머지할 때. merge-gate와 같은 검사 후 머지. `--override "사유"`는 PR 코멘트로 기록. **AI는 쓰지 않는다**(훅이 막고, 명령도 AI 세션·비터미널에서는 스스로 거부한다)
- `harness:stats` — 이슈 코멘트의 상태 블록을 모아 재작업 지표
- `harness:test` — 하네스 훅 자체의 테스트
- `harness:protect` — 사람이 터미널에서. base에 브랜치 보호(PR 필수·필수 체크·관리자 적용)를 건다. **AI는 쓰지 않는다**
- `harness:doctor` — 읽기 전용 점검: 훅 연결·판정 기록·브랜치 보호·Node 버전

## 문서 지도

- `AGENTS.md` — 이 문서. 작업 규칙
- `REVIEW.md` — 리뷰·QA 판정 기준
- `adrDir`(`.claude/harness.config.json`, 기본 `docs/decisions/`) — 되돌리기 어려운 결정(ADR). 하네스 근거는 0001. 결정을 바꾸려면 새 번호로
- `notesFile`(`.claude/harness.config.json`, 기본 `docs/engineering-notes.md`) — 공학 노트. 다시 밟을 함정을 끝에 더한다. 처음 쓸 때 만든다
- `.claude/skills/feature/SKILL.md` — 평소 작업 절차
- (프로젝트 부록에 프로젝트 문서를 더한다)

## 작업 절차

- 평소 작업: `/feature` 스킬. 이슈·시나리오·경로(`direct`|`standard`) → 브랜치 → `test-writer`가 시나리오 테스트 → `implementer`가 구현·verify → `reviewer` + `qa` → PR → CI → 머지.
- 머지는 reviewer·qa가 PR head에서 낸 판정 기록이 `pass`·`blocking: 0`이고 필수 CI 체크가 성공일 때만. 판정은 PR 본문이 아니라 서브에이전트 종료 훅의 기록에서 읽는다. AI의 머지 명령(`gh pr merge <N> --match-head-commit <sha>` 단독)은 merge-gate 훅이 확인한다.
- **누가 머지하는지는 변경이 정한다.** 게이트가 통과하고 사람 전용 변경이 없으면 AI가 머지한다. 사람 전용 경로(`humanOnlyPaths`, review-layer `risk.high`)나 `package.json` scripts를 바꾼 PR, `unverified`가 있는 PR은 사람이 `pr:merge`로 머지한다.

## 역할 분리

- **메인 세션은 기획을 맡는다.** 사용자와 문제 정의·AC·시나리오·이슈를 쓴다. 구현은 경로가 정한다: 새 AC가 없는 한두 파일 변경(`direct`)은 메인 세션이 직접 고치고, 그 밖(`standard`)은 사용자가 「그냥 고쳐」라고 해도 서브에이전트에 넘긴다. 어느 경로든 reviewer·qa 판정과 머지 게이트는 같다. (근거: ADR 0001 R1·R18)
- **시나리오 테스트는 `test-writer`가 먼저 쓴다.** 구현자는 그 테스트를 고치지 않고 통과시킨다. (R3)
- **리뷰는 둘로 나뉜다.** `reviewer`는 코드 품질만, `qa`는 실행해서 동작만. 작성한 쪽이 스스로 통과를 선언하지 않는다. (R4)
- **역할마다 고칠 수 있는 파일이 다르다.** protect-paths 훅이 막는다: `implementer`는 시나리오 테스트(`scenarioGlob`)와 기획 문서(`planningDocs`)를, `reviewer`·`qa`는 저장소 안의 모든 파일을 고치지 못한다. `.git/**`는 누구도 고치지 못한다. (R3·R4·R11)
- **서브에이전트는 하네스 파일을 고치지 않는다.** protect-paths 훅이 서브에이전트의 `.claude/hooks/**`, `.claude/agents/**`, `.claude/skills/**`, `.claude/commands/**`, `.claude/settings.json`, `.claude/settings.local.json`, `.claude/harness.config.json`, `REVIEW.md`, `AGENTS.md`, `CLAUDE.md`와 `protect.harnessExtra`에 더한 경로의 편집을 막는다(`./`·`..`는 정규화해서 본다). (R11)

### 사람이 개입하는 시점

| 시점                          | 무엇을                                                    |
| ----------------------------- | --------------------------------------------------------- |
| 이슈 확정                     | 문제 정의·AC·시나리오 승인                                |
| `blocked` 응답                | 모호한 기획을 고친다                                      |
| `blocked: env` 응답           | 깨진 환경(의존성·인증·네트워크·훅)을 고친다               |
| 재작업 3회·senior-dev 뒤 정지 | 보고를 읽고 방향을 정한다                                 |
| AC 정정                       | 바뀌기 전·후 문구를 보고 GitHub 화면에서 직접 승인 코멘트 |
| `unverified`(실측 미완)       | 직접 확인하고 머지                                        |
| 사람 전용 변경의 머지·배포    | 리포트를 읽고 `pr:merge`로 머지(그 밖의 PR은 게이트 통과 시 AI가 머지) |

## 코드 규칙

- 한 파일 = 역할 경계가 분명한 코드 하나. 역할이 다르면 파일을 나눈다.
- 파일이 300줄을 넘으면 역할이 섞였는지 확인한다. 섞였으면 나누고, 한 역할이면 그대로 두되 PR에 이유를 적는다.

## 테스트 규칙 (시나리오 기반)

- AC 하나 = 시나리오 테스트 하나 이상. 이름이 곧 스펙: `it('Given … When … Then …')`.
- **실패 경로 시나리오 최소 1개 필수.**
- AC의 시나리오 테스트는 대상 옆, 이름은 `.claude/harness.config.json`의 `scenarioGlob`(기본 `*.scenario.test.*`. test-writer가 씀). 내부 단위 테스트는 그 밖의 테스트 파일(implementer가 씀).
- 여러 값을 출력하는 기능은 **값마다 서로 다른 Given**으로 잰다. 값이 우연히 같으면 다른 값을 출력해도 테스트가 통과한다. (R14)
- 별도 시나리오 문서는 만들지 않는다.

## Git 규약

- 커밋: `<type>: <설명>` (feat|fix|refactor|test|docs|chore). 한 커밋 = 한 논리 변경.
- 브랜치: `feature/…`, `fix/…`, `chore/…`. 수명 최대 3일.
- 기본 흐름은 `main` + PR. base 브랜치 직접 push는 브랜치 보호(`harness:protect`)가 막는다. 훅은 AI 세션에서 그 전에 알려 줄 뿐이다.
- PR 본문 = `.github/pull_request_template.md`. reviewer·qa 판정 블록 둘 다 필수.
- Bash 명령 문자열에 머지 명령 문구를 넣지 않는다(merge-gate가 막는다). PR·이슈 본문은 파일로 쓰고 `--body-file`로 넘긴다.

## 모델 배정

기준(R2): 실수가 그대로 통과하는 자리 → 비싼 모델 / 테스트·리뷰어가 검증하는 자리 → 싼 모델 / 읽기 위주 → 가장 싼 모델.

| 자리                         | 모델                            |
| ---------------------------- | ------------------------------- |
| 메인 세션(기획)              | 최상위                          |
| `test-writer`, `implementer` | sonnet                          |
| `qa`                         | sonnet                          |
| `reviewer`                   | opus                            |
| `senior-dev`                 | fable(최상위)                   |
| 탐색(Explore)                | 가장 싼 모델                    |

effort는 에이전트 파일에 적는다: fable·opus는 `high`, sonnet은 `medium`. 측정으로 정한 값이 아니라 세션 설정에 따라 달라지지 않게 고정한 시작값이다.

배정 기준: 2026-12(Fable 5.2 · Opus 5.5 · Sonnet 5.5). 별칭은 새 세대로 조용히 넘어가므로, 모델 릴리스가 나오면 `harness:stats -- --after <릴리스일>`로 전후를 비교해 배정을 다시 본다.

재작업 카운터는 이슈당 하나다. reviewer·qa blocking과 CI 실패를 세어 3회째면 사용자에게 알리고 `senior-dev`에 넘긴다. 그 뒤에도 blocking이면 멈추고 보고한다. 기획이 모호한 `blocked`, 환경이 깨진 `blocked: env`, 시나리오 테스트를 다투는 `blocked: test`는 세지 않는다. (R5)

## 에이전트 주의

- 검증은 `verify`로 스스로 확인하고 실행한 명령과 출력 마지막 줄을 그대로 보고한다. 「된 것 같다」「통과했다」만 쓰는 것 금지.
- 에이전트의 「했다」는 보고를 그대로 믿지 않는다. 커밋·파일로 확인한다.

## 프로젝트 부록

위 하네스 규칙과 어긋나는 곳은 이 부록이 우선한다.

### 스택과 명령의 실제 값

- Swift 6 / SwiftPM(`Package.swift`), macOS 14+, SwiftUI 메뉴 막대 앱. 코드는 `Sources/PokeTokenBar/{Core,UI}`, 테스트는 `Tests/PokeTokenBarTests/`(XCTest).
- `verify` = `npm run verify` = `swift build && ./scripts/test-gate.sh`(전체 `swift test` + 로직 코어 라인 커버리지 하한). `test` = `swift test`. 한 테스트만: `swift test --filter <클래스>/<메서드>`.
- `package.json`은 하네스 스크립트를 담는 껍데기다. Node 의존성은 없다(`npm install` 불필요). 포맷터·별도 타입 검사는 없다(`formatWrite`·`typecheck`는 빈 값, 컴파일이 타입 검사다).
- 새 로직 코어 파일을 더하면 `scripts/test-gate.sh`의 `LOGIC_CORE`에 넣어야 커버리지에 잡힌다. 그 파일은 사람 전용 경로라 PR에 적고 사람이 머지한다.

### 하네스 규칙을 이 레포에 맞춘 것

- **base는 `fork/v2`다**(`main` 아님). `main`은 `fork/v2`를 그대로 따라가는 공개 브랜치다. 사용자가 터미널에서 `git push origin fork/v2:main`으로 올리고, AI가 `main`에 올리는 것은 훅이 막는다. PR은 항상 `--base fork/v2`, 레포는 `bbabi0901/PokeTokenBarV2`(`gh repo set-default`로 고정. upstream에 PR·이슈를 만들지 않는다).
- **시나리오 테스트 파일**: `Tests/PokeTokenBarTests/<기능>ScenarioTests.swift`(`scenarioGlob` = `*ScenarioTests.swift`). SwiftPM은 테스트를 대상 옆에 둘 수 없다. 테스트 이름이 곧 스펙: `func test_Given…_When…_Then…()`.
- **커밋·PR은 영어**(`CLAUDE.md` 기여 언어 규약). 커밋은 Conventional Commits(`feat(party): …`), PR 제목도 같다. 머지는 squash라 PR 제목이 `fork/v2` 커밋 제목이 된다.
- **PR 본문**: `.github/PULL_REQUEST_TEMPLATE/harness.md`. 화면이 달라지면 `UI changes`에 이미지를 넣는다(`CLAUDE.md` 「PR 작성」 규칙 그대로). `.github/PULL_REQUEST_TEMPLATE.md`와 `prepare-pr` 스킬은 upstream 기여 PR용이다.
- **필수 CI 체크**: `build-test`(macOS, `swift build` + `test-gate.sh`), `secret-scan`(gitleaks), `harness-hooks`(훅 테스트).

### 도메인 지뢰

- **세이브는 스키마 버전이 없다.** 구조를 바꾸기 전에 기존 세이브를 백업하고 일회성 마이그레이션(`pre-profiles-v1` 방식)을 넣는다. 개발·테스트는 `PTB_STATE_DIR`로 세이브 경로를 분리한다. 실제 세이브로 테스트하지 않는다.
- **V2는 공식 앱과 다른 앱이다(D63).** 이름·번들 ID·폴더는 `Core/AppIdentity.swift`에서만 정하고, `scripts/build-app.sh`의 값과 같아야 한다(`OwnAppScenarioTests`). 공식 앱의 폴더·설정·로그에는 쓰지 않는다.
- **`swift run` 바이너리는 번들 앱이 아니다.** 알림·스프라이트 프리페치가 꺼진다. `PTB_STATE_DIR` 없이 띄우면 V2 폴더를 만들고, 그 Mac에서 V2 앱을 아직 켠 적이 없으면 공식 앱 세이브를 복사하지 못하게 된다. 실제 확인은 `scripts/build-app.sh`로 만든 `.app`으로 한다. 설치 요청이 없었으면 사용자에게 확인을 부탁한다.
- **프로바이더 리터럴 분기 금지**(`== "claude_code"` 류). 확장 지점은 `docs/reference/provider-extension.md`.
- **결함을 고칠 때는 `CLAUDE.md`의 결함 대응 프로토콜**(근본원인 → 부류 스윕 → 트리거 브랜치 회귀 테스트 → 영구 캡처)을 따른다. `docs/reference/defect-log.md`를 먼저 훑는다.
- **커버리지 숫자는 증거가 아니다.** 새 조건 분기는 `llvm-cov show … --show-regions`로 `^0`을 직접 본다.
- **릴리스(`release.sh`)는 upstream 절차다.** 이 포크에서는 바로 종료된다. V2는 `scripts/build-app.sh`로 로컬 설치만 한다. 이 스크립트는 설치된 V2를 종료하고 바꾸므로, 에이전트는 사용자가 설치를 요청했을 때만 실행한다.

### 프로젝트 문서 지도

- `docs/fork/v2-design.md` — v2 확정 결정(D1–D63), 열린 질문, 조사 결과. AC의 근거. 기획 문서라 implementer는 고치지 못한다
- `docs/fork/data/` — PokeAPI 진화 데이터(`plain-edges.json`, `special-evolutions.json`)
- `docs/reference/defect-log.md` · `provider-extension.md` · `release-workflow.md` — `CLAUDE.md` 인덱스 참고

### 켠 모듈

없음.

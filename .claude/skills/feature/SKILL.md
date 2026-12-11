---
name: feature
description: 이슈 하나를 구현해 PR까지 올리는 평소 작업 절차. "기능 추가", "버그 수정", "이슈 #N 작업" 요청 시 사용.
---

# /feature — 이슈 → 머지

사람이 개입하는 곳은 이슈 확정과 사람 전용 변경의 머지, 그리고 루프가 스스로 멈추는 지점뿐이다(human-on-the-loop). 메인 세션은 기획을 맡고, 구현을 누가 하는지는 경로(1-3)가 정한다. `standard` 경로에서는 사용자가 「그냥 고쳐」라고 해도 서브에이전트에 넘긴다. (근거: ADR 0001 R1·R13·R18)

용어:

- `blocked` — implementer가 기획이 모호해 멈춘 것. 카운트 안 함, 1로.
- `blocked: test` — implementer가 시나리오 테스트가 틀렸거나 `interface`대로 구현할 수 없다고 멈춘 것. 카운트 안 함, 4단계에서 가른다.
- `blocked: env` — test-writer·implementer가 환경이 깨져 멈춘 것(의존성·인증·네트워크·훅 오류). 카운트 안 함, 사용자에게.
- `blocking` — reviewer·qa가 찾은 결함 또는 CI 실패. 카운트함.

명령은 `.claude/harness.config.json`의 `commands`를 쓴다(`verify`, `test`, `formatWrite`). 시나리오 테스트 파일 이름은 같은 파일의 `scenarioGlob`(파일 이름 glob, 기본 `*.scenario.test.*`), ADR 폴더는 `adrDir`(기본 `docs/decisions`), 공학 노트 파일은 `notesFile`(기본 `docs/engineering-notes.md`).

## 상태는 이슈에 남긴다

회차·판정·기준 sha는 메인 세션 기억이 아니라 이슈 코멘트에 있다. 컨텍스트가 요약돼도 거기서 이어 간다. (R9)

상태가 바뀔 때마다(2단계 기준 sha, 3a 시나리오 sha, 4단계 `blocked: test`, 6·8단계 판정 — pass 회차 포함, senior-dev 투입) **상태 블록** 하나를 코멘트에 남긴다. 이슈의 가장 나중 블록이 현재 상태다. 블록은 언어 태그 `harness`인 펜스(백틱 3개) 안의 JSON 한 줄이다. `harness:stats`의 입력이라 키를 바꾸지 않는다.

    ```harness
    {"v":1,"issue":12,"round":1,"base":"a1b2c3d","scenario":"d4e5f6a","reviewer":{"verdict":"block","blocking":2,"sha":"b7c8d9e"},"qa":{"verdict":"pass","blocking":0,"sha":"b7c8d9e","unverified":0},"ci":"not_run","blocked_test":0,"senior_dev":false,"ac_amended":[],"tokens":184000,"lane":"standard"}
    ```

- `issue`: 이 이슈 번호. 다르면 집계가 무시한다(문서 속 예시 블록 오집계 방지).
- `round`: 지금까지의 재작업 수(첫 판정 전·첫 판정은 0).
- `scenario`: 시나리오 sha, 없으면 따옴표 없는 `null`. `reviewer`·`qa`: 판정 전이면 `null`.
- `ci`: `pass|fail|unavailable|not_run`(`unavailable` = 결제·장애로 실행 불가, `not_run` = 아직 안 돎).
- `blocked_test`: 누적 `blocked: test` 수. `senior_dev`: 투입 여부. `ac_amended`: 6단계 AC 정정 승인 코멘트 URL 목록.
- `tokens`: 이 이슈에서 지금까지 부른 서브에이전트의 토큰 합(정수). 서브에이전트 결과의 usage에 적힌 `subagent_tokens`를 더한다. 값이 보이지 않으면 키를 뺀다. 비용 지표의 입력이다.
- `lane`: 1-3에서 고른 경로 `direct|standard`. 경로를 바꾸면 바꾼 값으로 적는다(집계가 전환을 센다).

PR·이슈 본문과 코멘트는 파일로 쓰고 `--body-file`로 넘긴다(머지 명령 문구가 Bash 명령에 들어가면 merge-gate가 막는다).

## 단계

0. **준비 확인** — 에이전트 목록에 `test-writer`·`implementer`·`senior-dev`·`reviewer`·`qa`가 없으면 멈추고 세션 재시작을 요청한다.
1. **이슈 확인** — `gh issue view <N>`. AC가 없거나 시나리오로 못 바꾸면 멈추고 사용자에게 묻는다.
   - 1-1. **시나리오** — AC마다 Given/When/Then(실패 경로 최소 1개)을 이슈 본문에 적는다. 여러 값을 내는 기능이면 값마다 다른 Given이 되게 쓴다. (R14)
   - 1-2. **base** — 기본은 `main`. (모듈 부록이 다른 base 규칙을 더할 수 있다.)
   - 1-3. **경로** — 이슈를 확정할 때 하나를 고르고 상태 블록 `lane`에 적는다. 서브에이전트는 부를 때마다 맥락을 처음부터 다시 읽으므로, 한두 번의 편집으로 끝나는 일은 넘기는 쪽이 더 비싸다. (R18)
     - `direct`: 새 AC가 없고 한두 파일로 끝나는 변경. 동작이 바뀌지 않거나, 바뀌는 동작을 기존 시나리오 테스트가 이미 잰다. AC마다 그것을 재는 기존 시나리오 테스트를 이슈에 적는다(문서만 바뀌면 `qaSkipPaths` 규칙을 따른다). 메인 세션이 직접 고친다. 3단계를 건너뛰고, 4단계의 (a) verify와 (b)(c) 불변 확인을 자기 변경에 그대로 한다(시나리오 sha가 없으므로 `--scenario`를 뺀다). 시나리오 테스트 파일은 고치지 않는다. 6단계부터는 같다(qa에는 이슈에 적은 기존 시나리오 테스트 파일 목록을 준다).
     - `standard`: 그 밖의 전부. 새 AC가 하나라도 있으면 여기다.
     - 애매하면 `standard`. `direct`에서 blocking이 한 번이라도 나오면 `lane`을 `standard`로 바꿔 적고 3으로 간다(새 시나리오가 필요했던 것이면 3a, 아니면 기존 시나리오 테스트 파일 목록을 주고 3b).
2. **브랜치** — `git fetch origin && git switch -c <type>/<설명> origin/<base>`. 바꾼 기획 문서가 있으면 메인 세션이 `docs:` 커밋으로 먼저 넣는다. 그 뒤 HEAD를 **기준 sha**로 상태 블록(`round: 0`, `base`)에 남긴다.
3. **위임** (R3)
   - 3a. **시나리오 테스트** — `test-writer`에 이슈 번호·AC·시나리오·스펙을 넘긴다. 부르기 직전 HEAD를 적어 두고, 끝나면 `node .claude/hooks/check-unchanged.mjs tests-only --from <그 HEAD>`로 커밋이 시나리오 테스트만 바꿨는지 확인한다(exit 1이면 적힌 파일을 되돌리고 3a를 다시). 그 sha를 상태 블록 `scenario`에 남긴다. `blocked`면 1로. 이슈의 첫 3a에서 `already green`이 있으면 이미 구현된 것인지 사용자에게 확인한다(전부 green이면 3b로 가지 않는다).
     3a를 다시 부르는 경우는 셋뿐이다: 4단계 `blocked: test`, 6·8단계에서 blocking이 시나리오 테스트 자체를 가리킬 때. 다시 부를 때는 그 사유를 입력에 붙인다. 그 밖의 재작업은 3b부터.
   - 3b. **구현** — `implementer`에 3a와 같은 입력 + test-writer 보고(`scenario files`·`interface`·시나리오 sha). 재작업이면 최신 판정 블록(또는 CI 로그)과 회차를 더하고 `effort: high`로 부른다(같은 설정으로 한 번 더 돌리지 않는다).
4. **결과 확인** — implementer 보고에서
   - (a) `verify:` 줄에 실행한 명령과 `exit 0`이 있고 `verify output`에 출력 마지막 줄 원문이 붙어 있다. 「통과」라는 말만 있으면 받지 않고 다시 요청한다.
   - (b)(c) 불변 확인: `node .claude/hooks/check-unchanged.mjs impl --base <기준 sha> --scenario <시나리오 sha>`가 exit 0이다. 커밋만 보므로 작업 트리가 깨끗한 상태에서 돌린다. `direct` 경로는 `--scenario`를 뺀다(기준 sha로 본다). senior-dev의 `scenario tests changed`에 적힌 파일만 `--allow <파일>`로 하나씩 뺀다. exit 2는 확인하지 못한 것이다 — 통과로 읽지 않고 sha와 인자를 고쳐 다시 돌린다.
   - (b) 기획 문서가 바뀌었으면 되돌리고 1로.
   - (c) 시나리오 테스트나 `package.json`의 `test` 스크립트가 바뀌었으면 `git checkout <시나리오 sha> -- <파일>`(새 파일이면 `git rm`)로 되돌리는 커밋을 넣고 3b로(카운트 안 함, 두 번째면 사용자에게 알림). `package.json`은 파일째 되돌리지 말고 `test` 스크립트만 되돌린다.
   - `blocked: test`면 `blocked_test`를 1 늘린 상태 블록을 남긴다. 테스트가 시나리오를 잘못 쟀거나 `interface`가 구현 불가면 사유를 붙여 3a, 시나리오 문장이 두 가지로 읽히면 1. **`blocked_test`가 2가 되면** 3a로 가지 않고 사용자에게 알린 뒤 두 번의 보고를 「막힌 기록」으로 붙여 `senior-dev`로(5단계와 같은 규칙). (R5)
   - `blocked: env`면(3a·3b 어느 쪽이든) 보고의 명령·오류 원문을 이슈 코멘트에 남기고 사용자에게 알린 뒤 멈춘다. 환경이 고쳐지면 멈춘 단계부터 다시 한다.
5. **재작업 카운터** — 이슈당 하나. 6단계 blocking과 8단계 CI 실패를 센다. 매 회차 끝에 두 판정 블록 원문(또는 CI 실패 요약)과 상태 블록을 남긴다. **3회째면** 사용자에게 알리고 3b 입력 + 막힌 기록 전부를 `senior-dev`에 넘기고 `"senior_dev":true` 블록을 남긴다. senior-dev 뒤에도 blocking이면 멈추고 보고한다. 메인 세션이 대신 고치지 않는다.
6. **리뷰** — 두 서브에이전트를 동시에 띄운다. (R4)
   - `reviewer`: 이슈 AC + `git diff origin/<base>...HEAD` + 회차. **2회차부터는**(이 이슈의 두 번째 리뷰부터) 전체 diff 대신 앞 판정 sha 뒤의 diff(`git diff <상태 블록의 reviewer.sha>..HEAD`)와 앞 회차 reviewer blocking 목록 원문을 준다. 이미 올린 지적은 다시 받지 않는다(`REVIEW.md` 보고 규칙).
   - `qa`: 이슈 AC + 시나리오 + 브랜치 + test-writer의 `scenario files`(파일 목록만) + 가장 나중 상태 블록 + base + 회차.
   - 바뀐 파일(`git diff --name-only origin/<base>...HEAD`)이 **전부** `qaSkipPaths`(기본 `**/*.md`)에 맞으면 qa는 띄우지 않고 PR 본문에 `qa-verdict: skipped`를 표시로 적는다. 생략해도 되는지는 merge-check가 PR의 파일 목록으로 직접 판단하므로, 코드가 하나라도 바뀌었으면 `skipped`로는 머지되지 않는다. reviewer는 항상 띄운다.
   - 판정은 reviewer·qa의 종료 훅(`record-verdict`)이 그 서브에이전트의 마지막 응답에서 읽어 HEAD sha와 함께 기록한다. 머지 게이트는 그 기록만 믿는다. 메인 세션이 판정 블록을 대신 쓰거나 고쳐 적어도 게이트는 달라지지 않는다. 블록의 `reviewed`가 그때의 HEAD와 다르면 훅은 기록하지 않는다. 그래서 reviewer·qa가 도는 동안에는 브랜치에 커밋하지 않고, 판정 뒤 커밋이 붙으면 다시 판정받는다.
   - 둘 중 하나라도 blocking이면 5단계 기록 후 3으로. blocking이 시나리오 테스트 자체(테스트 없는 AC, 검증하지 않는 테스트)를 가리키면 3a부터, 그 밖은 3b. qa의 `탐색 결과`가 이슈 범위 밖이면 새 이슈로 만든다.
   - **AC 정정** (6·8단계 공통, R10) — blocking 뒤에 AC·시나리오 문구를 고치려면 먼저 사용자에게 바뀌기 전·후 문구를 보여 주고, **사용자가 GitHub 이슈 화면에서 직접** 승인 코멘트를 쓰게 한다. 메인 세션이 대신 쓰지 않는다. 기획 문서를 고쳤으면 기준 sha를 갱신한다. 그 코멘트 URL을 `ac_amended`에 더한 상태 블록을 남긴 뒤에만 qa에 재판정을 요청한다.
   - **에스컬레이션** — qa 판정에 `unverified`(환경 문제로 못 한 확인)가 있으면 blocking이 아니다. 그 항목과 확인 단계를 PR 「우려사항」에 옮기고 사용자에게 알린다. `unverified`가 1개 이상이면 merge-gate가 AI 머지를 막는다 — 사용자가 확인하고 직접 머지한다.
7. **PR** — `gh pr create --base <base> --body-file <파일>`. 본문은 `.github/PULL_REQUEST_TEMPLATE/harness.md`(영어로 쓴다. `.github/PULL_REQUEST_TEMPLATE.md`는 upstream 기여용이라 쓰지 않는다). 「위험도」와 「되돌리는 법」을 채우고, verify는 명령과 출력 마지막 줄을 붙인다. 두 판정 블록을 그대로 붙인다(표시용. `reviewed` = PR head). PR 전에 `git log --oneline origin/<base>..HEAD`가 이 이슈의 커밋뿐인지 본다.
8. **CI** — `gh pr checks --watch`. 실패하면 5단계 기록 후 3b(실패가 시나리오 테스트 자체면 3a). 고친 뒤 6부터 다시 — 판정 블록은 새 sha로.
9. **머지** — 누가 머지하는지는 변경이 정한다. (R6·R8·R16)
   - **AI가 머지한다**: 게이트가 통과하고 사람 전용 변경이 없을 때. 단독 명령 `gh pr merge <N> --<mergeMethod> --match-head-commit <PR head sha>`로만 한다(다른 명령과 묶거나 셸로 감싸면 merge-gate가 막는다. sha가 없거나 검사한 head와 다르면 정확한 명령을 알려 주며 막는다). merge-gate가 확인하는 것: 필수 CI 체크(`requiredChecks`, GitHub Actions check run) 성공, reviewer·qa 판정 기록이 `pass`·`blocking: 0`이고 블록의 `reviewed`가 PR head, qa `unverified: 0`, base 규칙. 설정은 PR base 브랜치의 `harness.config.json`을 쓴다.
   - **사람이 머지한다**: PR이 사람 전용 경로(`humanOnlyPaths`: 기본은 훅·에이전트·스킬·`settings.json`·`harness.config.json`·CI 워크플로·`REVIEW.md`·`AGENTS.md`·`CLAUDE.md`·테스트 러너와 린트 설정, review-layer를 켰으면 `.review/config.json`의 `risk.high`)를 바꿨거나 `package.json`의 `scripts`를 바꿨을 때, `unverified`가 있을 때, 게이트가 막았는데 사람이 우회하기로 했을 때. merge-gate가 막으면서 이유를 알려 준다. 그러면 PR 링크와 이유를 사용자에게 보고하고 멈춘다. 사용자는 터미널에서 `pr:merge <N>`(같은 검사, 우회는 `--override "사유"` → PR 코멘트)으로 머지한다. AI는 `pr:merge`를 실행하지 않는다(훅과 명령 자신이 막는다).
10. **기록** — 다시 밟을 함정이면 공학 노트(`notesFile`, 없으면 만든다)에 한 단락, 되돌리기 어려운 결정이면 `<adrDir>/NNNN-*.md`.
    - **원인에서 고친다.** 같은 종류의 blocking이 이 이슈를 포함해 두 이슈에서 나왔으면(이슈 코멘트의 판정 블록 원문으로 확인) 다음 리뷰가 또 잡게 두지 않는다. 기계가 잡을 수 있으면 린트 규칙(또는 CI 검사)으로, 안 되면 `REVIEW.md`의 「여기서 실패란」에, 그것도 맞지 않으면 `AGENTS.md` 「프로젝트 부록」에 한 줄로 옮긴다. 셋 다 하네스·설정 파일이라 메인 세션이 사용자와 고친다. 옮긴 곳을 이슈 코멘트에 적는다.

## 모듈 부록

(켜진 모듈의 feature 부록이 여기 붙는다. 예: `modules/release-branch/feature-appendix.md`, `modules/design-first/feature-appendix.md`)

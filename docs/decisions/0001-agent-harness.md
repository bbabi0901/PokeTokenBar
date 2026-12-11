# 0001. AI 에이전트 개발 하네스 (gen4)

- 상태: 채택 (2026-12-11). 출처: 개인 템플릿 harness-template gen4. 전체 근거는 그 레포의 `docs/RATIONALE.md`, 채점과 고칠 목록은 `docs/EVALUATION.md`.

## 맥락

1인 개발자가 AI 서브에이전트 팀과 개발한다. AI 하나에게 기획부터 검증까지 맡기면 스스로 후하게 채점하고, 기획 오류를 아무도 잡지 못한다.

## 결정

아래 규칙을 쓴다. 번호는 템플릿의 `docs/RATIONALE.md`와 같다. 규칙을 바꾸려면 새 ADR로.

- **R1 기획 세션 분리** — 메인 세션은 기획을 맡고, 새 AC가 있는 구현은 서브에이전트(경로는 R18). 근거: evaluator-optimizer [A1](https://www.anthropic.com/research/building-effective-agents), generator/evaluator 분리 [A4b](https://www.anthropic.com/engineering/harness-design-long-running-apps)
- **R2 모델 배정** — 실수가 그대로 통과하는 자리에 비싼 모델, 검증받는 자리에 싼 모델. 근거: 리드+워커 [A3](https://www.anthropic.com/engineering/multi-agent-research-system), 서브에이전트별 model [A6](https://code.claude.com/docs/en/sub-agents)
- **R3 test-writer 부분 분리** — 시나리오 테스트를 먼저, 구현자는 고치지 않고 통과. 근거: 실패하는 테스트를 먼저 쓰고, 완료는 실행 가능한 검사로 판정 [A2](https://code.claude.com/docs/en/best-practices)(「구현자는 테스트를 못 고친다」는 이 템플릿의 설계), LLM 자기 선호 [J1](https://arxiv.org/abs/2404.13076), 생성 테스트 필터 [M1](https://arxiv.org/abs/2402.09171)
- **R4 reviewer/qa 분리** — 코드는 diff로, 동작은 실행과 변이 시험으로. 근거: 관심사별 승인 [G1](https://abseil.io/resources/swe-book/html/ch09.html), end-to-end 검증 [A4](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents), 결정적 grader [A7](https://www.anthropic.com/engineering/demystifying-evals-for-ai-agents)
- **R5 재작업 3회 상한·senior-dev** — 3회째(또는 `blocked: test` 2회째) 상위 모델이 원인부터 분류. 근거: 복합 오류에 가드레일 [A1](https://www.anthropic.com/research/building-effective-agents)
- **R6 규칙은 훅으로(merge-gate)** — 필수 CI 체크·reviewer/qa 판정 기록(pass·blocking 0·PR head)·미완 0. 분류하지 못한 머지 문구는 차단. 근거: 예외 없는 규칙은 훅 [A2](https://code.claude.com/docs/en/best-practices), exit 2 차단 [A5](https://code.claude.com/docs/en/hooks)
- **R7 fail-closed** — 정책 훅 `onFailure: "block"`. 근거: 기본은 fail-open [A5](https://code.claude.com/docs/en/hooks)
- **R8 사람용 머지 명령** — `pr:merge`는 같은 검사, 우회는 코멘트로 기록, AI 세션에선 차단
- **R9 상태 블록** — 이슈 코멘트의 `harness` JSON이 정본. 근거: 구조화된 진행 상태 [A4](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents)
- **R10 AC 정정 승인** — 사용자 직접 승인 코멘트 기록, qa가 이력으로 직접 확인
- **R11 하네스 자기 보호** — 서브에이전트는 `.claude/`의 훅·에이전트·스킬·명령·설정 3종과 `REVIEW.md`·`AGENTS.md`·`CLAUDE.md`를 못 고친다. implementer는 시나리오 테스트·기획 문서, reviewer·qa는 저장소 전체를 못 고친다. 근거: 훅 입력의 `agent_type` [A5](https://code.claude.com/docs/en/hooks)
- **R12 지표 도구** — `harness:stats`. 근거: evals 없는 반응 루프 경고 [A7](https://www.anthropic.com/engineering/demystifying-evals-for-ai-agents)
- **R13 human-on-the-loop** — 사람은 멈춤 지점과 되돌리기 어려운 결정에만. 근거: 체크포인트에서 사람 피드백·반복 상한 [A1](https://www.anthropic.com/research/building-effective-agents), 제안은 기계, 적용은 사람 [G2](https://research.google/blog/resolving-code-review-comments-with-ml/)
- **R14 테스트 이름이 스펙** — Given/When/Then, 실패 경로 1개 필수, 값마다 다른 Given
- **R15 판정 출처** — reviewer·qa의 판정은 종료 훅이 그 서브에이전트의 마지막 응답에서 직접 기록한다. PR 본문 블록은 표시용. 근거: SubagentStop 입력의 `last_assistant_message` [A5](https://code.claude.com/docs/en/hooks)
- **R16 누가 머지하나** — 사람 전용 경로·`package.json` scripts를 바꾼 PR은 사람이, 그 밖은 게이트 통과 시 AI가. 근거: 위험 등급은 변경이 정한다 [CR](https://claude.dev/blog/solving-code-review-at-anthropic/)
- **R17 경계는 서버** — base 직접 push와 필수 체크 실패는 브랜치 보호(`harness:protect`)가 막는다. 로컬 훅은 그 앞의 빠른 피드백이고, 판정과 사람 전용 경로처럼 서버가 모르는 조건을 본다
- **R18 경로 선택** — 이슈마다 `direct`(새 AC 없는 한두 파일 변경, 메인 세션이 직접) 또는 `standard`(test-writer → implementer)를 고른다. 판정·게이트·시나리오 테스트 불변은 두 경로에서 같고, `direct`에서 blocking이 나오면 `standard`로 바꾼다. 근거: 강제 위임을 피하고 위임이 값을 하는 때를 알려 준다 [UH](https://claude.dev/blog/unhobbling-agent-harnesses/), 변경이 자기 검사를 고칠 수 없어야 한다 [CV](https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/)

## 결과

- 기획 오류는 사용자와 최상위 모델이, 구현 오류는 시나리오 테스트·reviewer·qa가 잡는다.
- 이슈마다 서브에이전트 호출이 늘어 비용·리드타임이 든다. 지표(`harness:stats`)로 효과를 확인한다.
- 알려진 약점(사람 웹 UI 머지 무검사, 자기 보고 상태 교차 검증 없음 등)은 템플릿 `docs/EVALUATION.md`의 고칠 목록에 있다.

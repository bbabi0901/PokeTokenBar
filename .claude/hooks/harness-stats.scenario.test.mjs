import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { aggregate, aggregateByPeriod, mergeStats, run } from "./harness-stats.mjs";

const F = "```";
const block = (o) => `${F}harness\n${JSON.stringify(o)}\n${F}`;
const issue = (number, bodies, createdAt = "2026-11-10T00:00:00Z") => ({
  number,
  createdAt,
  comments: bodies.map((b, i) =>
    typeof b === "string"
      ? { body: b, createdAt }
      : { ...b, createdAt: b.at ?? createdAt, i },
  ),
});
const st = (n, o) => block({ v: 1, issue: n, ...o });

// 지표마다 값이 서로 다른 Given(재작업 3/4 · senior 1/4 · blocked_test 2/4 · 평균 1.50) — 행이 서로 바뀌면 테스트가 깨진다
const FOUR = [
  issue(1, [st(1, { round: 0 })]),
  issue(2, [st(2, { round: 1, blocked_test: 1 })]),
  issue(3, [st(3, { round: 2, blocked_test: 2 })]),
  issue(4, [st(4, { round: 3, senior_dev: true })]),
];

describe("harness-stats: 집계", () => {
  test("Given 이슈 4개(round 0·1·2·3, senior 1, blocked_test 2) When 집계 Then 재작업 3, senior 1, blocked_test 2, 분포 0·1·2·3 각 1", () => {
    const f = aggregate(FOUR).formal;
    assert.deepEqual(
      [f.count, f.rework, f.seniorDev, f.blockedTest, f.roundDist],
      [4, 3, 1, 2, { 0: 1, 1: 1, 2: 1, 3: 1 }],
    );
  });

  test("Given 한 이슈에 블록 2개(round 1 다음 round 2) When 집계 Then 가장 나중 블록(round 2)을 쓴다", () => {
    assert.deepEqual(
      aggregate([issue(9, [st(9, { round: 1 }), st(9, { round: 2 })])]).formal
        .roundDist,
      { 2: 1 },
    );
  });

  test("Given 이슈 #9 코멘트에 다른 이슈(#12) 예시 블록 When 집계 Then 무시해 #9는 정식 집계에 없다", () => {
    const r = aggregate([
      issue(9, [`예시:\n${F}\`\n${st(12, { round: 1 })}\n${F}\``]),
    ]);
    assert.equal(r.formal.count, 0);
  });

  for (const [name, bodies] of [
    ["[깨진, 정상]", [`${F}harness\n{oops\n${F}`, st(9, { round: 1 })]],
    ["[정상, 깨진]", [st(9, { round: 1 }), `${F}harness\nnull\n${F}`]],
  ])
    test(`Given 코멘트 ${name} When 집계 Then 형식 오류에 #9가 있고 정식 집계는 round 1`, () => {
      const r = aggregate([issue(9, bodies)]);
      assert.deepEqual(r.formatErrors, [9]);
      assert.deepEqual(r.formal.roundDist, { 1: 1 });
    });

  test("Given 블록이 전부 깨진 #7(옛 round: 2 글도 있음)과 블록 없는 #8(round 1) When 집계 Then #7은 형식 오류만, 추정은 #8 하나", () => {
    const r = aggregate([
      issue(7, [`${F}harness\n{x\n${F}`, "round: 2 — 재작업"]),
      issue(8, ["round 1 판정"]),
    ]);
    assert.deepEqual(r.formatErrors, [7]);
    assert.deepEqual(r.estimated, { count: 1, roundDist: { 1: 1 } });
  });

  test("Given 옛 코멘트 「background 5」「round: 2 —」 When 추정 Then 단어 경계로 2만 잡는다", () => {
    assert.deepEqual(
      aggregate([issue(5, ["background 5", "round: 2 — x"])]).estimated
        .roundDist,
      { 2: 1 },
    );
  });

  test("Given 블록 3개(reviewer block→qa block→ci fail, 시나리오 a→b→b, 0h→2h→5h) When 집계 Then 출처 1·1·1, 재위임 1, 리드타임 5시간", () => {
    const t = (h) => new Date(Date.UTC(2026, 10, 10, h)).toISOString();
    const r = aggregate([
      issue(6, [
        {
          body: st(6, {
            round: 1,
            scenario: "a",
            reviewer: { verdict: "block" },
          }),
          at: t(0),
        },
        {
          body: st(6, { round: 2, scenario: "b", qa: { verdict: "block" } }),
          at: t(2),
        },
        { body: st(6, { round: 3, scenario: "b", ci: "fail" }), at: t(5) },
      ]),
    ]).formal;
    assert.deepEqual(f2(r), [{ reviewer: 1, qa: 1, ci: 1 }, 1, [5]]);
  });
});

const f2 = (f) => [f.blockingBy, f.redelegations, f.leadHours];

describe("harness-stats: CLI", () => {
  const io = () => {
    const out = [];
    const err = [];
    return { out, err, o: (l) => out.push(l), e: (l) => err.push(l) };
  };

  test("Given 이슈 4개 When CLI 실행 Then 표의 각 행이 제 값(재작업 3/4·senior 1/4·blocked_test 2/4·평균 1.50)을 낸다", async () => {
    const x = io();
    assert.equal(
      await run([], {
        gh: async () => JSON.stringify(FOUR),
        out: x.o,
        err: x.e,
      }),
      0,
    );
    const t = x.out.join("\n");
    assert.match(t, /\| 재작업률 \| 3\/4 \(75%\) \|/);
    assert.match(t, /\| senior-dev 투입률 \| 1\/4 \(25%\) \|/);
    assert.match(t, /\| blocked_test 비율 \| 2\/4 \(50%\) \|/);
    assert.match(t, /\| 평균 회차 \| 1\.50 \|/);
  });

  test("Given 블록 없이 round: 2 —만 있는 이슈 When CLI Then 추정 행에 개수 1과 분포 2:1이 같은 줄에", async () => {
    const x = io();
    await run([], {
      gh: async () => JSON.stringify([issue(3, ["round: 2 — x"])]),
      out: x.o,
      err: x.e,
    });
    assert.match(
      x.out.join("\n"),
      /\| 추정\(옛 코멘트\) 이슈 \| 1 \(회차 분포 2:1\) \|/,
    );
  });

  test("Given 깨진 블록 이슈 #9 When CLI Then 출력에 형식 오류 #9", async () => {
    const x = io();
    await run([], {
      gh: async () => JSON.stringify([issue(9, [`${F}harness\n{\n${F}`])]),
      out: x.o,
      err: x.e,
    });
    assert.match(x.out.join("\n"), /형식 오류 이슈: #9/);
  });

  test("Given --label bug When CLI Then gh issue list 인자에 --label bug가 들어간다", async () => {
    let args;
    await run(["--label", "bug"], {
      gh: async (a) => ((args = a), "[]"),
      out: () => {},
      err: () => {},
    });
    assert.deepEqual(args.slice(-2), ["--label", "bug"]);
  });

  test("Given KST 11-17 00:30 생성 이슈(UTC 11-16 15:30)와 11-16 이슈 When --after 2026-11-17 Then 이전/이후 표가 서로 다른 수치", async () => {
    const issues = [
      issue(1, [st(1, { round: 0 })], "2026-11-15T00:00:00Z"),
      issue(2, [st(2, { round: 2 })], "2026-11-16T15:30:00Z"),
    ];
    const p = aggregateByPeriod(issues, "2026-11-17");
    assert.deepEqual([p.before.formal.rework, p.after.formal.rework], [0, 1]);
    const x = io();
    await run(["--after", "2026-11-17"], {
      gh: async () => JSON.stringify(issues),
      out: x.o,
      err: x.e,
    });
    const t = x.out.join("\n");
    assert.match(
      t,
      /이전[\s\S]*\| 재작업률 \| 0\/1 \(0%\) \|[\s\S]*이후[\s\S]*\| 재작업률 \| 1\/1 \(100%\) \|/,
    );
  });

  for (const [argv, re] of [
    [["--labl", "x"], /알 수 없는 플래그: --labl/],
    [["--after", "2026-11-01", "--before", "2026-11-10"], /함께 쓸 수 없다/],
    [["--after", "not-a-date"], /유효한 날짜가 아니다/],
  ])
    test(`Given ${argv.join(" ")} When CLI Then gh를 부르지 않고 1과 안내(실패 경로)`, async () => {
      const x = io();
      let called = false;
      const code = await run(argv, {
        gh: async () => ((called = true), "[]"),
        out: x.o,
        err: x.e,
      });
      assert.equal(code, 1);
      assert.equal(called, false);
      assert.match(x.err.join("\n"), re);
    });

  test("Given gh 호출이 throw When CLI Then 1(실패 경로)", async () => {
    const x = io();
    const code = await run([], {
      gh: async () => {
        throw new Error("gh: auth");
      },
      out: x.o,
      err: x.e,
    });
    assert.equal(code, 1);
    assert.match(x.err[0], /gh 조회 실패/);
  });
});

describe("harness-stats: issue 키 없는 블록", () => {
  test("Given issue 키가 없는 harness 블록만 있는 이슈 When 집계 Then 정식 집계에 넣지 않는다(실패 경로)", () => {
    const r = aggregate([issue(3, [block({ v: 1, round: 2 })])]);
    assert.equal(r.formal.count, 0);
    assert.deepEqual(r.formatErrors, []);
  });
});

// 지표마다 값이 다른 Given(우회 2 · 되돌림 1/3 · 대기 3시간과 5시간 → 평균 4.0). 행이 서로 바뀌면 깨진다
describe("harness-stats: 머지 지표", () => {
  const t = (h) => new Date(Date.UTC(2026, 10, 10, h)).toISOString();
  const pass = { reviewer: { verdict: "pass" }, qa: { verdict: "pass" } };
  const issues = [
    issue(1, [
      { body: st(1, { round: 0, ...pass }), at: t(0) },
      { body: st(1, { round: 1, reviewer: { verdict: "block" } }), at: t(1) },
      { body: st(1, { round: 1, ...pass }), at: t(2) },
    ]),
    issue(2, [{ body: st(2, { round: 0, reviewer: { verdict: "pass" }, qa: null }), at: t(1) }]),
    issue(3, [{ body: st(3, { round: 1, reviewer: { verdict: "pass" }, qa: { verdict: "block" } }), at: t(0) }]),
  ];
  const prs = [
    { number: 11, title: "feat: a", body: "Closes #1", mergedAt: t(5), comments: [{ body: "pr:merge --override: 급함\n\n건너뛴 검사:" }] },
    { number: 12, title: "docs: b", body: "closes #2", mergedAt: t(6), comments: [{ body: "pr:merge --override: CI 장애" }, { body: "문서에 pr:merge --override: 를 인용" }] },
    { number: 13, title: 'Revert "feat: a"', body: "Closes #3", mergedAt: t(9), comments: [] },
    { number: 14, title: "revert: 열려 있는 되돌림", body: "", mergedAt: null, comments: [] },
  ];

  test("Given PR 4개(머지 3, 우회 코멘트 2, 되돌림 머지 1)와 통과 블록 When 집계 Then 우회 2, 되돌림 1/3, 대기는 마지막 통과 블록부터 3시간·5시간", () => {
    assert.deepEqual(mergeStats(prs, issues), { overrides: 2, merged: 3, reverts: 1, waitHours: [3, 5] });
  });

  test("Given 연결된 이슈가 없거나 통과 블록이 없는 PR When 집계 Then 대기 시간에 넣지 않는다(실패 경로)", () => {
    const m = mergeStats([{ number: 1, title: "x", body: "설명", mergedAt: t(3), comments: [] }, prs[2]], issues);
    assert.deepEqual(m.waitHours, []);
  });

  test("Given gh가 pr list에는 PR, issue list에는 이슈를 돌려줌 When CLI Then 머지 표의 각 행이 제 값을 낸다", async () => {
    const out = [];
    const code = await run([], {
      gh: async (a) => JSON.stringify(a[0] === "pr" ? prs : issues),
      out: (l) => out.push(l),
      err: () => {},
    });
    assert.equal(code, 0);
    const text = out.join("\n");
    assert.match(text, /\| 우회 머지\(pr:merge --override\) \| 2 \|/);
    assert.match(text, /\| 되돌림\(revert PR\/머지된 PR\) \| 1\/3 \(33%\) \|/);
    assert.match(text, /\| 평균 판정 통과→머지 \| 4\.0시간 \(PR 2개\) \|/);
  });
});

describe("harness-stats: senior-dev 투입 뒤 결과", () => {
  const BLOCKED = { verdict: "block", blocking: 1 };
  const PASS = { verdict: "pass", blocking: 0 };
  const handoff = (n) => st(n, { round: 3, senior_dev: true, reviewer: BLOCKED, qa: PASS });
  // 값마다 다른 Given(해결 2 · 멈춤 1 · 미정 4) — 칸이 서로 바뀌면 테스트가 깨진다
  const r = aggregate([
    issue(1, [handoff(1), st(1, { round: 3, senior_dev: true, reviewer: PASS, qa: PASS, ci: "pass" })]),
    issue(2, [handoff(2), st(2, { round: 3, senior_dev: true, reviewer: PASS, qa: { verdict: "skipped" } })]),
    issue(3, [handoff(3), st(3, { round: 3, senior_dev: true, reviewer: PASS, qa: PASS, ci: "fail" })]),
    issue(4, [handoff(4)]),
    issue(5, [handoff(5), st(5, { round: 3, senior_dev: true, reviewer: null, qa: null })]),
    issue(6, [handoff(6)]),
    issue(7, [st(7, { round: 1, reviewer: PASS, qa: PASS })]),
    issue(8, [handoff(8), st(8, { round: 3, senior_dev: true, reviewer: PASS, qa: null })]),
  ]).formal;

  test("Given 투입 뒤 통과 2·CI 실패 1·뒤 블록 없음 2·판정 전 2 When 집계 Then 해결 2, 멈춤 1, 투입 7", () => {
    assert.deepEqual([r.seniorDev, r.seniorResolved, r.seniorStuck], [7, 2, 1]);
  });

  test("Given 투입 뒤 reviewer만 통과하고 qa는 아직 판정 전 When 집계 Then 해결로 세지 않는다(실패 경로)", () => {
    const one = aggregate([issue(8, [handoff(8), st(8, { round: 3, senior_dev: true, reviewer: PASS, qa: null })])]).formal;
    assert.deepEqual([one.seniorDev, one.seniorResolved, one.seniorStuck], [1, 0, 0]);
  });

  test("Given 넘길 때 블록에 앞 회차 block 판정만 있는 이슈 When 집계 Then 멈춤으로 세지 않는다(실패 경로)", () => {
    assert.equal(aggregate([issue(4, [handoff(4)])]).formal.seniorStuck, 0);
  });
});

describe("harness-stats: 서브에이전트 토큰", () => {
  // 값마다 다른 Given(재작업 없음 평균 100k · 재작업 있음 평균 400k)
  const issues = [
    issue(1, [st(1, { round: 0, tokens: 80000 })]),
    issue(2, [st(2, { round: 0, tokens: 120000 })]),
    issue(3, [st(3, { round: 2, tokens: 400000 })]),
    issue(4, [st(4, { round: 1 })]),
    issue(5, [st(5, { round: 0, tokens: "많음" })]),
  ];

  test("Given 재작업 없는 이슈 80k·120k와 재작업 이슈 400k When 집계 Then 둘로 나눠 담는다", () => {
    assert.deepEqual(aggregate(issues).formal.tokens, { clean: [80000, 120000], rework: [400000] });
  });

  test("Given tokens 키가 없거나 숫자가 아닌 이슈 When 집계 Then 평균에 넣지 않는다(실패 경로)", () => {
    const t = aggregate([issues[3], issues[4]]).formal.tokens;
    assert.deepEqual(t, { clean: [], rework: [] });
  });

  test("Given 위 이슈들 When CLI 실행 Then 표에 재작업 없음 100k · 재작업 있음 400k가 나온다", async () => {
    const out = [];
    const gh = (a) => JSON.stringify(a[0] === "pr" ? [] : issues);
    await run([], { gh, out: (s) => out.push(s), err: () => {} });
    assert.match(out.join("\n"), /재작업 없음 100k \(이슈 2개\) · 재작업 있음 400k \(이슈 1개\)/);
  });
});

describe("harness-stats: 경로(lane)", () => {
  // 값마다 다른 Given(direct 3건·재작업 1·평균 30k / standard 3건·재작업 2·평균 300k / 미기록 1건 / 전환 1)
  const f = aggregate([
    issue(1, [st(1, { round: 0, lane: "direct", tokens: 20000 })]),
    issue(2, [st(2, { round: 0, lane: "direct", tokens: 40000 })]),
    issue(3, [st(3, { round: 1, lane: "standard", tokens: 300000 })]),
    issue(4, [st(4, { round: 0, lane: "standard" })]),
    issue(5, [st(5, { round: 0, lane: "direct" }), st(5, { round: 1, lane: "standard" })]),
    issue(6, [st(6, { round: 0 })]),
    issue(7, [st(7, { round: 0, lane: "direct" }), st(7, { round: 1 })]),
  ]).formal;

  test("Given direct 3건과 standard 3건 When 집계 Then 경로마다 건수·재작업·토큰이 따로 잡힌다", () => {
    assert.deepEqual(f.lanes.direct, { count: 3, rework: 1, tokens: [20000, 40000] });
    assert.deepEqual(f.lanes.standard, { count: 3, rework: 2, tokens: [300000] });
  });

  test("Given direct로 시작해 standard로 끝난 이슈 1건 When 집계 Then 전환 1로 세고 standard에 넣는다", () => {
    assert.equal(f.laneSwitched, 1);
  });

  test("Given direct 이슈의 나중 블록이 lane 키를 빠뜨림 When 집계 Then 전환으로 세지 않고 direct로 둔다(실패 경로)", () => {
    const one = aggregate([issue(7, [st(7, { round: 0, lane: "direct" }), st(7, { round: 1 })])]).formal;
    assert.equal(one.laneSwitched, 0);
    assert.deepEqual(Object.keys(one.lanes), ["direct"]);
  });

  test("Given lane 키가 없는 옛 블록 When 집계 Then 미기록으로 세고 어느 경로에도 넣지 않는다(실패 경로)", () => {
    assert.deepEqual(f.lanes["미기록"], { count: 1, rework: 0, tokens: [] });
  });
});

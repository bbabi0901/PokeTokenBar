import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { checkPr, parseVerdict } from "./merge-check.mjs";
import { DEFAULTS } from "./config.mjs";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const HEAD = "abcdef1234567890abcdef1234567890abcdef12";
const body = ({ rv = "pass", rb = 0, rs = HEAD, qv = "pass", qb = 0, qs = HEAD, qu = 0 } = {}) =>
  [
    "## 판정",
    "```",
    `verdict: ${rv}`,
    `blocking: ${rb}`,
    `reviewed: ${rs}`,
    "```",
    "```",
    `qa-verdict: ${qv}`,
    `blocking: ${qb}`,
    `reviewed: ${qs}`,
    `unverified: ${qu}`,
    "```",
  ].join("\n");

// contents: { "<경로>@<ref>": "<내용>" }. 없는 경로는 gh처럼 404로 throw한다.
// record: 서브에이전트 종료 훅이 남긴 기록 흉내. PR head에서 나온 판정 원문(여기서는 pr.body와 같은 글)을 돌려준다.
function fakeGh({ pr = {}, files = ["src/a.ts"], throwOn, contents = {}, recordedAt = HEAD } = {}) {
  const calls = [];
  const record = (role, sha) => (sha === recordedAt ? (pr.body ?? body()) : null);
  const gh = (args) => {
    calls.push(args);
    const c = args.find((a) => a.includes("/contents/"));
    if (c) {
      const [, path, ref] = c.match(/contents\/(.+)\?ref=(.+)$/);
      const key = `${path}@${decodeURIComponent(ref)}`;
      if (key in contents) return contents[key];
      throw new Error("gh: Not Found (HTTP 404)");
    }
    if (args.some((a) => /\/branches\/[^/]+$/.test(a))) return "true\n"; // base는 보호돼 있다(기본)
    if (throwOn && args[0] === throwOn) throw new Error("gh: exit 1");
    if (args[0] === "pr" && args[1] === "view")
      return JSON.stringify({
        number: Number(args[2]) || 99,
        body: body(),
        headRefOid: HEAD,
        statusCheckRollup: [{ __typename: "CheckRun", name: "verify", conclusion: "SUCCESS" }],
        baseRefName: "main",
        headRefName: "feature/x",
        milestone: null,
        ...pr,
      });
    if (args[0] === "api")
      return (args.includes("--paginate") ? files : files.slice(0, 30)).join(
        "\n",
      );
    throw new Error(`unexpected gh ${args.join(" ")}`);
  };
  return { gh, calls, record };
}

const cfg = (over = {}) => ({ ...structuredClone(DEFAULTS), ...over });

describe("merge-check: 머지 조건 검사", () => {
  test("Given 모든 조건을 통과한 PR 7 When 검사 Then 실패 항목이 없고 PR 7과 head sha를 돌려준다", () => {
    const { gh, calls, record } = fakeGh();
    const r = checkPr({ gh, record, number: 7, config: cfg() });
    assert.deepEqual(r.failures, []);
    assert.equal(r.number, 7);
    assert.equal(r.headRefOid, HEAD);
    assert.equal(calls[0][2], "7");
  });

  test("Given CI verify가 FAILURE When 검사 Then 「CI 미통과: verify=FAILURE」 하나만 실패한다", () => {
    const { gh, record } = fakeGh({
      pr: { statusCheckRollup: [{ __typename: "CheckRun", name: "verify", conclusion: "FAILURE" }] },
    });
    assert.deepEqual(checkPr({ gh, record, number: 1, config: cfg() }).failures, [
      "CI 미통과: verify=FAILURE",
    ]);
  });

  test("Given CI 체크가 하나도 없음(결제 잠김 등) When 검사 Then 「CI 결과 없음」으로 실패한다", () => {
    const { gh, record } = fakeGh({ pr: { statusCheckRollup: [] } });
    assert.deepEqual(checkPr({ gh, record, number: 1, config: cfg() }).failures, [
      "CI 결과 없음",
    ]);
  });

  test("Given CI 체크가 없고 requireCi false When 검사 Then CI로 실패하지 않고 「CI 미요구」를 notes에 남긴다", () => {
    const { gh, record } = fakeGh({
      pr: { statusCheckRollup: [] },
      contents: { ".claude/harness.config.json@main": JSON.stringify({ requireCi: false }) },
    });
    const r = checkPr({ gh, record, number: 1, config: cfg() });
    assert.deepEqual(r.failures, []);
    assert.match(r.notes.join("\n"), /CI 미요구/);
  });

  test("Given CI 실패 + requireCi 기본값 When 검사 Then notes는 비고 CI로 실패한다", () => {
    const { gh, record } = fakeGh({
      pr: { statusCheckRollup: [{ __typename: "CheckRun", name: "verify", conclusion: "FAILURE" }] },
    });
    const r = checkPr({ gh, record, number: 1, config: cfg() });
    assert.deepEqual(r.notes, []);
    assert.deepEqual(r.failures, ["CI 미통과: verify=FAILURE"]);
  });

  test("Given reviewer blocking 2, qa blocking 0 When 검사 Then reviewer만 「blocking 2건」으로 실패한다", () => {
    const { gh, record } = fakeGh({ pr: { body: body({ rb: 2 }) } });
    assert.deepEqual(checkPr({ gh, record, number: 1, config: cfg() }).failures, [
      "reviewer blocking 2건 남음",
    ]);
  });

  test("Given qa가 앞에 있고 qa blocking 1 When 검사 Then qa-verdict 머리말을 reviewer로 오인하지 않고 qa만 실패한다", () => {
    const b = body({ qb: 1 }).split("```").reverse().join("```");
    const { gh, record } = fakeGh({ pr: { body: b } });
    assert.deepEqual(checkPr({ gh, record, number: 1, config: cfg() }).failures, [
      "qa blocking 1건 남음",
    ]);
  });

  test("Given verdict.source body + qa 판정 sha가 head와 다름 When 검사 Then qa sha 불일치로 실패한다", () => {
    const { gh } = fakeGh({
      pr: { body: body({ qs: "1111111" }) },
      contents: { ".claude/harness.config.json@main": JSON.stringify({ verdict: { source: "body" } }) },
    });
    const f = checkPr({ gh, number: 1, config: cfg() }).failures;
    assert.equal(f.length, 1);
    assert.match(f[0], /^qa 판정 sha\(1111111\) ≠ PR head\(abcdef1\)$/);
  });

  test("Given qa unverified 3 When 검사 Then 「unverified: 항목 3개」로 실패한다", () => {
    const { gh, record } = fakeGh({ pr: { body: body({ qu: 3 }) } });
    const f = checkPr({ gh, record, number: 1, config: cfg() }).failures;
    assert.equal(f.length, 1);
    assert.match(f[0], /^unverified: 항목 3개/);
  });

  test("Given 판정 블록이 둘 다 없음 When 검사 Then 두 블록 없음으로 실패한다(실패 경로)", () => {
    const { gh, record } = fakeGh({ pr: { body: "설명만 있음" } });
    const f = checkPr({ gh, record, number: 1, config: cfg() }).failures;
    assert.equal(f.length, 2);
    assert.match(f[0], /^reviewer 판정 기록 없음: head abcdef1/);
    assert.match(f[1], /^qa 판정 기록 없음: head abcdef1/);
  });

  test("Given 릴리스 모듈 끔 + base develop When 검사 Then base 불일치로 실패한다", () => {
    const { gh, record } = fakeGh({ pr: { baseRefName: "develop" } });
    assert.deepEqual(checkPr({ gh, record, number: 1, config: cfg() }).failures, [
      "base develop ≠ main",
    ]);
  });

  test("Given 릴리스 모듈 켬 + base release/2.1.0 + 마일스톤 2.0.0 When 검사 Then 마일스톤 불일치, 2.1.0이면 통과", () => {
    const c = cfg({ modules: { ...DEFAULTS.modules, releaseBranch: true } });
    const bad = fakeGh({
      pr: { baseRefName: "release/2.1.0", milestone: { title: "2.0.0" } },
    });
    assert.deepEqual(checkPr({ gh: bad.gh, record: bad.record, number: 1, config: c }).failures, [
      "마일스톤(2.0.0)이 릴리스 2.1.0와 다르다",
    ]);
    const ok = fakeGh({
      pr: { baseRefName: "release/2.1.0", milestone: { title: "2.1.0" } },
    });
    assert.deepEqual(checkPr({ gh: ok.gh, record: ok.record, number: 1, config: c }).failures, []);
  });

  test("Given 파일 150개 PR(제품 경로는 140번째) + 핫픽스 경로 규칙 When 검사 Then 페이지 끝까지 읽어 핫픽스 마일스톤을 요구한다", () => {
    const files = Array.from({ length: 150 }, (_, i) =>
      i === 140 ? "src/x.ts" : `docs/d${i}.md`,
    );
    const c = cfg({
      modules: { ...DEFAULTS.modules, releaseBranch: true },
      releaseBranch: { ...DEFAULTS.releaseBranch, hotfixPaths: ["^src/"] },
    });
    const { gh, calls, record } = fakeGh({ files });
    const f = checkPr({ gh, record, number: 1, config: c }).failures;
    assert.equal(f.length, 1);
    assert.match(f[0], /핫픽스 마일스톤/);
    assert.ok(calls.some((a) => a[0] === "api" && a.includes("--paginate")));
    const ok = fakeGh({ files, pr: { milestone: { title: "2.0.x" } } });
    assert.deepEqual(checkPr({ gh: ok.gh, record: ok.record, number: 1, config: c }).failures, []);
  });

  test("Given gh 파일 조회가 실패 When 검사 Then checkPr가 throw한다(통과로 끝나지 않는다, 실패 경로)", () => {
    const { gh, record } = fakeGh({ throwOn: "api" });
    assert.throws(() => checkPr({ gh, record, number: 1, config: cfg() }), /exit 1/);
  });

  test("Given 판정 블록 뒤에 다른 펜스 블록 When 파싱 Then 그 펜스 안의 blocking은 읽지 않는다", () => {
    const b = "verdict: pass\nreviewed: abcdef1\n```\nblocking: 9\n```";
    const v = parseVerdict(b, "verdict:", ["qa-verdict:", "verdict:"]);
    assert.equal(v.verdict, "pass");
    assert.equal(v.blocking, undefined);
  });
});

describe("merge-check: 자기 보고를 믿지 않는다", () => {
  const fails = (o) => {
    const { gh, record } = fakeGh(o);
    return checkPr({ gh, record, number: 1, config: cfg() }).failures;
  };

  test("Given PR 본문에는 통과 블록이 있지만 서브에이전트 기록이 없음 When 검사 Then 본문을 믿지 않고 두 판정 기록 없음으로 실패한다(실패 경로)", () => {
    const { gh } = fakeGh();
    const f = checkPr({ gh, record: () => null, number: 1, config: cfg() }).failures;
    assert.deepEqual(f.map((x) => x.split(":")[0]), ["reviewer 판정 기록 없음", "qa 판정 기록 없음"]);
  });

  test("Given 판정 기록이 옛 커밋에서 나온 것(그 뒤 커밋이 더 붙음) When 검사 Then PR head의 기록이 없어 실패한다(실패 경로)", () => {
    assert.equal(fails({ recordedAt: "1111111111111111111111111111111111111111" }).length, 2);
  });

  test("Given record를 넘기지 않음 When 검사 Then 기록 없음으로 실패한다(기본은 차단 쪽)", () => {
    const { gh } = fakeGh();
    assert.equal(checkPr({ gh, number: 1, config: cfg() }).failures.length, 2);
  });

  test("Given reviewer verdict: block인데 blocking: 0 When 검사 Then 「pass가 아니다(block)」로 실패한다(실패 경로)", () => {
    assert.deepEqual(fails({ pr: { body: body({ rv: "block" }) } }), ["reviewer 판정이 pass가 아니다(block)"]);
  });

  test("Given qa-verdict: block인데 blocking: 0 When 검사 Then qa 판정으로 실패한다(실패 경로)", () => {
    assert.deepEqual(fails({ pr: { body: body({ qv: "block" }) } }), ["qa 판정이 pass가 아니다(block)"]);
  });

  for (const [name, line] of [
    ["줄이 없음", null],
    ["2개", "unverified: 2개"],
    ["목록", "unverified:\n- 항목 하나"],
    ["NaN", "unverified: NaN"],
    ["음수", "unverified: -1"],
  ])
    test(`Given qa unverified가 ${name} When 검사 Then 정수 0이 아니라서 실패한다(실패 경로)`, () => {
      const b = body().replace("unverified: 0", line ?? "").replace("\n\n", "\n");
      const f = fails({ pr: { body: b } });
      assert.equal(f.length, 1, f.join(" / "));
      assert.match(f[0], /^unverified: 값이 없거나 정수가 아니다/);
    });

  test("Given blocking: 0건처럼 정수가 아닌 값 When 검사 Then blocking으로 실패한다(실패 경로)", () => {
    const f = fails({ pr: { body: body().replace("blocking: 0", "blocking: 0건") } });
    assert.deepEqual(f, ["reviewer blocking NaN건 남음"]);
  });
});

describe("merge-check: qa 생략(skipped)", () => {
  const run = (o) => {
    const { gh, record } = fakeGh(o);
    return checkPr({ gh, record, number: 1, config: cfg() });
  };
  const skipped = body({ qv: "skipped" });

  test("Given src/auth/login.ts를 바꾼 PR에 qa-verdict: skipped When 검사 Then 코드가 바뀌었다며 실패한다(실패 경로)", () => {
    const f = run({ pr: { body: skipped }, files: ["docs/a.md", "src/auth/login.ts"] }).failures;
    assert.equal(f.length, 1);
    assert.match(f[0], /^qa skipped는 바뀐 파일이 전부 qaSkipPaths일 때만/);
  });

  test("Given README.md·docs/guide.md·pkg/CHANGELOG.md만 바꾼 PR에 qa-verdict: skipped When 검사 Then 통과한다", () => {
    assert.deepEqual(run({ pr: { body: skipped }, files: ["README.md", "docs/guide.md", "pkg/CHANGELOG.md"] }).failures, []);
  });

  test("Given docs/ 아래 코드(docs/examples/server.ts)를 바꾼 PR에 skipped When 검사 Then 실패한다(기본 qaSkipPaths는 마크다운뿐, 실패 경로)", () => {
    assert.equal(run({ pr: { body: skipped }, files: ["docs/a.md", "docs/examples/server.ts"] }).failures.length, 1);
  });

  test("Given 문서만 바꾼 PR에 qa 기록이 아예 없음(qa를 띄우지 않음) When 검사 Then 통과하고 notes에 qa 생략을 남긴다", () => {
    const reviewerOnly = body().split("```").slice(0, 3).join("```");
    const r = run({ pr: { body: reviewerOnly }, files: ["docs/a.md"] });
    assert.deepEqual(r.failures, []);
    assert.match(r.notes.join("\n"), /qa 생략/);
  });

  test("Given qaSkipPaths에 *.txt만 둔 설정 When README.md만 바꾼 PR에 skipped Then 실패한다(설정 키가 규칙을 정한다)", () => {
    const { gh, record } = fakeGh({ pr: { body: skipped }, files: ["README.md"] });
    const f = checkPr({ gh, record, number: 1, config: cfg({ qaSkipPaths: ["*.txt"] }) }).failures;
    assert.equal(f.length, 1);
  });
});

describe("merge-check: 판정이 본 커밋", () => {
  test("Given PR head의 기록인데 블록의 reviewed가 앞 커밋(리뷰 도중 커밋이 붙음) When 검사 Then reviewer sha 불일치로 실패한다(실패 경로)", () => {
    const { gh, record } = fakeGh({ pr: { body: body({ rs: "1111111111111111111111111111111111111111" }) } });
    const f = checkPr({ gh, record, number: 1, config: cfg() }).failures;
    assert.deepEqual(f, ["reviewer 판정 sha(1111111111111111111111111111111111111111) ≠ PR head(abcdef1)"]);
  });

  test("Given 기록의 reviewed 줄이 없음·6자뿐 When 검사 Then 실패한다(실패 경로)", () => {
    for (const b of [body().replace(`reviewed: ${HEAD}\n`, ""), body({ qs: "abcdef" })]) {
      const { gh, record } = fakeGh({ pr: { body: b } });
      assert.equal(checkPr({ gh, record, number: 1, config: cfg() }).failures.length, 1, b);
    }
  });
});

describe("merge-check: 브랜치 보호 알림", () => {
  const protect = (o) => {
    const f = fakeGh();
    const gh = (a) => {
      if (a.some((x) => x.endsWith("/branches/main"))) return o();
      return f.gh(a);
    };
    return checkPr({ gh, record: f.record, number: 1, config: cfg() });
  };

  for (const [name, answer] of [
    ["보호되지 않음(protected false)", () => "false\n"],
    ["조회 실패", () => { throw new Error("gh: HTTP 502"); }],
  ])
    test(`Given base main이 ${name} When 검사 Then 실패는 아니고 notes에 보호가 없다고 알린다`, () => {
      const r = protect(answer);
      assert.deepEqual(r.failures, []);
      assert.match(r.notes.join("\n"), /base main에 브랜치 보호가 없거나 확인하지 못했다/);
    });

  test("Given base main이 보호돼 있음(protected true) When 검사 Then 알림이 없다", () => {
    assert.deepEqual(protect(() => "true\n").notes, []);
  });
});

describe("merge-check: 필수 CI 체크", () => {
  const fails = (statusCheckRollup, over = {}) => {
    const { gh, record } = fakeGh({ pr: { statusCheckRollup } });
    return checkPr({ gh, record, number: 1, config: cfg(over) }).failures;
  };

  test("Given verify라는 이름의 커밋 status(StatusContext)만 SUCCESS When 검사 Then check run이 아니라서 「필수 체크 없음: verify」로 실패한다(실패 경로)", () => {
    assert.deepEqual(fails([{ __typename: "StatusContext", context: "verify", state: "SUCCESS" }]), ["필수 체크 없음: verify"]);
    assert.deepEqual(fails([{ name: "verify", conclusion: "SUCCESS" }]), ["필수 체크 없음: verify"]);
  });

  test("Given verify가 NEUTRAL When 검사 Then 「필수 체크 미통과: verify=NEUTRAL」로 실패한다(실패 경로)", () => {
    assert.deepEqual(fails([{ __typename: "CheckRun", name: "verify", conclusion: "NEUTRAL" }]), ["필수 체크 미통과: verify=NEUTRAL"]);
  });

  test("Given 성공한 체크가 Vercel 미리보기 하나뿐 When 검사 Then 「필수 체크 없음: verify」로 실패한다(실패 경로)", () => {
    assert.deepEqual(fails([{ context: "Vercel", state: "SUCCESS" }]), ["필수 체크 없음: verify"]);
  });

  test("Given verify가 SKIPPED When 검사 Then 「필수 체크 미통과: verify=SKIPPED」로 실패한다(실패 경로)", () => {
    assert.deepEqual(fails([{ __typename: "CheckRun", name: "verify", conclusion: "SKIPPED" }]), ["필수 체크 미통과: verify=SKIPPED"]);
  });

  test("Given verify SUCCESS + 다른 체크 SKIPPED When 검사 Then 통과한다", () => {
    assert.deepEqual(fails([{ __typename: "CheckRun", name: "verify", conclusion: "SUCCESS" }, { __typename: "CheckRun", name: "deploy", conclusion: "SKIPPED" }]), []);
  });

  test("Given requiredChecks에 verify·mutation When verify만 성공 Then mutation 없음으로 실패한다", () => {
    assert.deepEqual(fails([{ __typename: "CheckRun", name: "verify", conclusion: "SUCCESS" }], { requiredChecks: ["verify", "mutation"] }), [
      "필수 체크 없음: mutation",
    ]);
  });
});

describe("merge-check: 사람 전용 변경(위험 등급)", () => {
  const human = (o, over = {}, dir) => {
    const { gh, record } = fakeGh(o);
    const r = checkPr({ gh, record, number: 1, config: cfg(over), dir });
    assert.deepEqual(r.failures, []);
    return r.humanOnly;
  };

  for (const f of [
    ".claude/hooks/merge-gate.mjs",
    ".claude/settings.json",
    ".claude/harness.config.json",
    ".github/workflows/ci.yml",
    ".claude/agents/qa.md",
    ".claude/skills/feature/SKILL.md",
    "REVIEW.md",
    "AGENTS.md",
    "CLAUDE.md",
    ".review/config.json",
    "tools/review-layer/bin/review.mjs",
    ".gitleaks.toml",
    "vitest.config.ts",
    "apps/web/jest.config.js",
    "eslint.config.mjs",
    ".eslintrc.json",
    "tsconfig.build.json",
  ])
    test(`Given 게이트 자체인 ${f}를 바꾼 PR When 검사 Then failures는 비고 humanOnly에 그 파일이 있다`, () => {
      const h = human({ files: ["src/a.ts", f] });
      assert.equal(h.length, 1);
      assert.ok(h[0].startsWith(`${f} — 사람 전용 경로`));
    });

  test("Given 제품 코드만 바꾼 PR When 검사 Then humanOnly가 비어 있다", () => {
    assert.deepEqual(human({ files: ["src/a.ts", "src/reviewer.md", "docs/agents/x.md", "src/tsconfig.ts"] }), []);
  });

  test("Given humanOnlyPaths에 src/billing/**를 더한 설정 When 그 경로를 바꾼 PR Then humanOnly에 오른다", () => {
    const h = human({ files: ["src/billing/charge.ts"] }, { humanOnlyPaths: [...DEFAULTS.humanOnlyPaths, "src/billing/**"] });
    assert.match(h[0], /^src\/billing\/charge\.ts — 사람 전용 경로\(src\/billing\/\*\*\)/);
  });

  const RL = { modules: { ...DEFAULTS.modules, reviewLayer: true } };
  const review = JSON.stringify({ risk: { high: ["src/auth/**"] } });

  test("Given review-layer 켬 + base의 .review/config.json risk.high src/auth/** When src/auth/login.ts를 바꾼 PR Then humanOnly에 오른다", () => {
    const h = human({ files: ["src/auth/login.ts"], contents: { ".review/config.json@main": review } }, RL);
    assert.match(h[0], /src\/auth\/login\.ts — 사람 전용 경로\(src\/auth\/\*\*\)/);
  });

  test("Given review-layer 끔 When 같은 PR Then risk.high를 보지 않는다", () => {
    assert.deepEqual(human({ files: ["src/auth/login.ts"], contents: { ".review/config.json@main": review } }), []);
  });

  test("Given review-layer 켬 + base에 없고 작업 트리에만 .review/config.json When 검사 Then 작업 트리 것을 읽는다. 어디에도 없으면 더하지 않는다", () => {
    const d = mkdtempSync(join(tmpdir(), "mc-rl-"));
    assert.deepEqual(human({ files: ["src/auth/login.ts"] }, RL, d), []);
    mkdirSync(join(d, ".review"));
    writeFileSync(join(d, ".review", "config.json"), review);
    assert.equal(human({ files: ["src/auth/login.ts"] }, RL, d).length, 1);
  });

  test("Given review-layer 켬 + 깨진 .review/config.json When 검사 Then 읽지 못했다며 humanOnly에 올린다(실패 경로)", () => {
    const h = human({ contents: { ".review/config.json@main": "{oops" } }, RL);
    assert.match(h[0], /risk\.high를 읽지 못했다/);
  });

  const pkg = (scripts) => JSON.stringify({ name: "x", version: "1", scripts });

  test("Given package.json의 scripts.verify를 바꾼 PR When 검사 Then 「scripts 변경」으로 humanOnly에 오른다", () => {
    const h = human({
      files: ["package.json"],
      contents: { "package.json@main": pkg({ verify: "tsc && vitest" }), [`package.json@${HEAD}`]: pkg({ verify: "true" }) },
    });
    assert.deepEqual(h, ["package.json — scripts 변경"]);
  });

  test("Given package.json의 dependencies만 바꾸고 scripts는 순서만 다른 PR When 검사 Then humanOnly가 비어 있다", () => {
    const h = human({
      files: ["package.json"],
      contents: {
        "package.json@main": pkg({ a: "1", b: "2" }),
        [`package.json@${HEAD}`]: JSON.stringify({ scripts: { b: "2", a: "1" }, dependencies: { x: "1" } }),
      },
    });
    assert.deepEqual(h, []);
  });

  test("Given scripts가 있는 package.json을 새로 더한 PR(base에 없음) When 검사 Then scripts 변경으로 본다", () => {
    const h = human({ files: ["apps/web/package.json"], contents: { [`apps/web/package.json@${HEAD}`]: pkg({ build: "x" }) } });
    assert.deepEqual(h, ["apps/web/package.json — scripts 변경"]);
  });
});

describe("merge-check: 설정은 base 브랜치 것을 쓴다", () => {
  test("Given 작업 트리 설정은 requireCi false, base 브랜치 설정은 true + CI 없음 When 검사 Then base 설정대로 「CI 결과 없음」으로 실패한다(실패 경로)", () => {
    const { gh, record } = fakeGh({
      pr: { statusCheckRollup: [] },
      contents: { ".claude/harness.config.json@main": JSON.stringify({ requireCi: true }) },
    });
    const r = checkPr({ gh, record, number: 1, config: cfg({ requireCi: false }) });
    assert.deepEqual(r.failures, ["CI 결과 없음"]);
    assert.deepEqual(r.notes, []);
  });

  test("Given base 브랜치에 설정 파일이 없음 When 검사 Then 넘겨받은 작업 트리 설정을 쓴다(requiredChecks를 deploy로)", () => {
    const { gh, record } = fakeGh({ pr: { statusCheckRollup: [{ __typename: "CheckRun", name: "deploy", conclusion: "SUCCESS" }] } });
    assert.deepEqual(checkPr({ gh, record, number: 1, config: cfg({ requiredChecks: ["deploy"] }) }).failures, []);
  });

  test("Given base에 설정 파일이 없고 작업 트리 설정이 requireCi false·verdict.source body When 검사 Then 두 키는 기본값으로 되돌려 CI와 판정 기록을 요구한다(실패 경로)", () => {
    const { gh } = fakeGh({ pr: { statusCheckRollup: [] } });
    const c = cfg({ requireCi: false, verdict: { ...DEFAULTS.verdict, source: "body" } });
    const r = checkPr({ gh, number: 1, config: c });
    assert.deepEqual(r.failures.map((f) => f.split(":")[0]), ["CI 결과 없음", "reviewer 판정 기록 없음", "qa 판정 기록 없음"]);
    assert.doesNotMatch(r.notes.join("\n"), /CI 미요구/);
  });

  test("Given base 브랜치 설정이 일부 키만 가짐 When 검사 Then 나머지는 기본값이다(작업 트리 값이 섞이지 않는다)", () => {
    const { gh, record } = fakeGh({
      files: ["src/x.ts"],
      contents: { ".claude/harness.config.json@main": JSON.stringify({ protectedBase: "main" }) },
    });
    const r = checkPr({ gh, record, number: 1, config: cfg({ requiredChecks: [], qaSkipPaths: ["**"] }) });
    assert.deepEqual(r.failures, []);
    const lax = fakeGh({ pr: { statusCheckRollup: [{ context: "Vercel", state: "SUCCESS" }] }, contents: { ".claude/harness.config.json@main": "{}" } });
    assert.deepEqual(checkPr({ gh: lax.gh, record: lax.record, number: 1, config: cfg({ requiredChecks: [] }) }).failures, ["필수 체크 없음: verify"]);
  });

  test("Given base 설정 조회가 404가 아닌 오류 When 검사 Then throw한다(통과로 끝나지 않는다, 실패 경로)", () => {
    const { gh, record } = fakeGh();
    const boom = (a) => {
      if (a.some((x) => x.includes("/contents/"))) throw new Error("gh: HTTP 502");
      return gh(a);
    };
    assert.throws(() => checkPr({ gh: boom, record, number: 1, config: cfg() }), /502/);
  });

  test("Given base 설정이 깨진 JSON When 검사 Then throw한다(실패 경로)", () => {
    const { gh, record } = fakeGh({ contents: { ".claude/harness.config.json@main": "{oops" } });
    assert.throws(() => checkPr({ gh, record, number: 1, config: cfg() }));
  });
});

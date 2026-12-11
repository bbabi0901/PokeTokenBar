// 판정 출처 기록(record-verdict.mjs) 시험: 서브에이전트의 마지막 응답 → 기록 → merge-check가 그 기록만 믿는다.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, existsSync, readFileSync, realpathSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { record, readRecord, verdictDir } from "./record-verdict.mjs";
import { checkPr } from "./merge-check.mjs";
import { DEFAULTS } from "./config.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const config = structuredClone(DEFAULTS);

function repo() {
  const d = realpathSync(mkdtempSync(join(tmpdir(), "rv-")));
  const git = (...a) => spawnSync("git", ["-C", d, ...a], { encoding: "utf8" }).stdout.trim();
  git("init", "-q", "-b", "main");
  const commit = () => (git("-c", "user.email=a@b", "-c", "user.name=a", "commit", "-q", "--allow-empty", "-m", "x"), git("rev-parse", "HEAD"));
  return { d, git, commit, head: commit() };
}
const stop = (agent_type, last_assistant_message, more = {}) => ({ hook_event_name: "SubagentStop", agent_type, last_assistant_message, stop_hook_active: false, ...more });
// 판정 블록의 reviewed는 서브에이전트가 본 커밋이다. 훅이 읽은 HEAD와 같아야 기록된다.
const review = (sha) => `검토를 마쳤다.\n\n\`\`\`\nverdict: pass\nblocking: 0\nreviewed: ${sha}\nminor: 0\n\`\`\``;
const qaText = (sha) => `\`\`\`\nqa-verdict: pass\nblocking: 0\nreviewed: ${sha}\nAC 대조:\n- AC1 → t → cmd → ✅\nunverified: 0\n\`\`\``;

describe("record-verdict: 기록", () => {
  test("Given reviewer 서브에이전트의 마지막 응답에 판정 블록 When SubagentStop Then <git dir>/harness-verdicts/reviewer-<HEAD>.json에 원문과 훅이 읽은 HEAD를 적는다", () => {
    const { d, head } = repo();
    const REVIEW = review(head);
    const QA = qaText(head);
    const r = record(stop("reviewer", REVIEW), d, config);
    assert.equal(r.saved, join(d, ".git", "harness-verdicts", `reviewer-${head}.json`));
    const saved = JSON.parse(readFileSync(r.saved, "utf8"));
    assert.deepEqual([saved.role, saved.sha, saved.text], ["reviewer", head, REVIEW]);
    assert.equal(readRecord(d)("reviewer", head), REVIEW);
    assert.equal(readRecord(d)("qa", head), null);
  });

  test("Given 판정 뒤 커밋이 더 붙음 When 새 HEAD로 기록을 찾음 Then 없다(옛 판정으로 머지되지 않는다, 실패 경로)", () => {
    const { d, head, commit } = repo();
    const QA = qaText(head);
    record(stop("qa", QA), d, config);
    const next = commit();
    assert.equal(readRecord(d)("qa", head), QA);
    assert.equal(readRecord(d)("qa", next), null);
  });

  test("Given reviewer가 커밋 A를 보는 동안 B가 커밋됨(블록의 reviewed는 A, HEAD는 B) When SubagentStop Then B의 기록으로 남기지 않고 HEAD를 다시 보라고 돌려보낸다(실패 경로)", () => {
    const { d, head: a, commit } = repo();
    const b = commit();
    const r = record(stop("reviewer", review(a)), d, config);
    assert.match(r.retry, new RegExp(`reviewed\\(${a}\\)가 지금 HEAD\\(${b}\\)와 다르다`));
    assert.equal(readRecord(d)("reviewer", b), null);
    assert.equal(readRecord(d)("reviewer", a), null);
    assert.equal(record(stop("reviewer", review(a), { stop_hook_active: true }), d, config), null);
    assert.equal(readRecord(d)("reviewer", b), null);
  });

  test("Given 블록에 reviewed 줄이 없음·6자뿐 When SubagentStop Then 기록하지 않는다. HEAD의 앞 12자면 기록한다", () => {
    const { d, head } = repo();
    assert.ok(record(stop("qa", qaText(head).replace(/reviewed: .*\n/, "")), d, config).retry);
    assert.ok(record(stop("qa", qaText(head.slice(0, 6))), d, config).retry);
    assert.equal(readRecord(d)("qa", head), null);
    assert.ok(record(stop("qa", qaText(head.slice(0, 12))), d, config).saved);
  });

  test("Given SubagentHandback으로 넘긴 보고의 reviewed가 HEAD와 다름 When PreToolUse Then 기록하지 않고 막지도 않는다(null)", () => {
    const { d, head: a, commit } = repo();
    const b = commit();
    const hb = { hook_event_name: "PreToolUse", tool_name: "SubagentHandback", agent_type: "qa", tool_input: { message: qaText(a) } };
    assert.equal(record(hb, d, config), null);
    assert.equal(readRecord(d)("qa", b), null);
  });

  for (const agent of ["implementer", "test-writer", "general-purpose", "", undefined])
    test(`Given agent_type ${JSON.stringify(agent)}의 응답에 통과 판정 블록 When SubagentStop Then 기록하지 않는다(실패 경로)`, () => {
      const { d, head } = repo();
      assert.equal(record(stop(agent, `${review(head)}\n${qaText(head)}`), d, config), null);
      assert.equal(existsSync(verdictDir(d)), false);
    });

  test("Given reviewer의 응답에 qa-verdict 블록만 있음 When SubagentStop Then reviewer 기록으로 받지 않고 다시 쓰라고 돌려보낸다(역할을 바꿔 적지 못한다)", () => {
    const { d, head } = repo();
    const REVIEW = review(head);
    const QA = qaText(head);
    const r = record(stop("reviewer", QA), d, config);
    assert.match(r.retry, /`verdict:`로 시작하는 판정 블록/);
    assert.equal(readRecord(d)("reviewer", head), null);
    assert.equal(readRecord(d)("qa", head), null);
  });

  test("Given 블록 없는 응답 When SubagentStop Then 한 번 돌려보내고, stop_hook_active면 더 붙잡지 않는다", () => {
    const { d } = repo();
    assert.ok(record(stop("qa", "끝났다"), d, config).retry);
    assert.equal(record(stop("qa", "끝났다", { stop_hook_active: true }), d, config), null);
  });

  test("Given auto 모드의 SubagentHandback(tool_input.message에 보고) When PreToolUse Then 그 보고를 기록하고, 뒤따르는 맺음말뿐인 SubagentStop은 돌려보내지 않는다", () => {
    const { d, head } = repo();
    const REVIEW = review(head);
    const QA = qaText(head);
    const hb = { hook_event_name: "PreToolUse", tool_name: "SubagentHandback", agent_type: "qa", tool_input: { message: QA } };
    assert.ok(record(hb, d, config).saved);
    assert.equal(record(stop("qa", "보고를 넘겼다."), d, config), null);
    assert.equal(readRecord(d)("qa", head), QA);
    assert.equal(record({ ...hb, agent_type: "implementer" }, d, config), null);
  });

  test("Given 워크트리에서 돈 reviewer When 기록 Then 원래 저장소의 git 폴더에 적혀 본 저장소에서도 읽힌다", () => {
    const { d, git, head } = repo();
    const REVIEW = review(head);
    const wt = `${d}-wt`;
    git("worktree", "add", "-q", wt, "-b", "feature/x");
    record(stop("reviewer", REVIEW), wt, config);
    assert.equal(readRecord(d)("reviewer", head), REVIEW);
  });
});

describe("record-verdict: 훅 프로세스", () => {
  const run = (input) => spawnSync("node", [join(HERE, "record-verdict.mjs")], { input: typeof input === "string" ? input : JSON.stringify(input), encoding: "utf8" });

  test("Given 판정 블록이 든 reviewer SubagentStop 입력 When 훅 실행 Then exit 0이고 기록 파일이 생긴다", () => {
    const { d, head } = repo();
    const REVIEW = review(head);
    const QA = qaText(head);
    assert.equal(run({ ...stop("reviewer", REVIEW), cwd: d }).status, 0);
    assert.equal(readRecord(d)("reviewer", head), REVIEW);
  });

  test("Given 블록 없는 qa SubagentStop 입력 When 훅 실행 Then exit 2와 다시 쓰라는 안내", () => {
    const { d } = repo();
    const r = run({ ...stop("qa", "끝"), cwd: d });
    assert.equal(r.status, 2);
    assert.match(r.stderr, /qa-verdict:/);
  });

  test("Given git 레포가 아닌 cwd·깨진 입력 When 훅 실행 Then exit 1(막지 않는다. 기록이 없으니 머지는 merge-check가 막는다)", () => {
    assert.equal(run({ ...stop("reviewer", review("abc1234")), cwd: mkdtempSync(join(tmpdir(), "rv-nogit-")) }).status, 1);
    assert.equal(run("not json").status, 1);
  });
});

describe("record-verdict → merge-check", () => {
  const gh = (head) => (args) => {
    if (args.some((a) => a.includes("/contents/"))) throw new Error("gh: Not Found (HTTP 404)");
    if (args[0] === "api") return "src/a.ts";
    return JSON.stringify({
      number: 7,
      body: `${review(head)}\n${qaText(head)}`, // 본문에는 통과 블록이 있다
      headRefOid: head,
      statusCheckRollup: [{ __typename: "CheckRun", name: "verify", conclusion: "SUCCESS" }],
      baseRefName: "main",
      headRefName: "feature/x",
      milestone: null,
    });
  };

  test("Given 본문에 통과 블록을 적었지만 reviewer·qa가 돌지 않은 저장소 When 머지 검사 Then 두 판정 기록 없음으로 실패한다(실패 경로)", () => {
    const { d, head } = repo();
    const REVIEW = review(head);
    const QA = qaText(head);
    assert.equal(checkPr({ gh: gh(head), number: 7, config, record: readRecord(d) }).failures.length, 2);
  });

  test("Given reviewer·qa가 PR head에서 통과 판정을 냄 When 머지 검사 Then 통과하고, reviewer가 block을 내면 본문과 상관없이 실패한다", () => {
    const { d, head } = repo();
    const REVIEW = review(head);
    const QA = qaText(head);
    record(stop("reviewer", REVIEW), d, config);
    record(stop("qa", QA), d, config);
    assert.deepEqual(checkPr({ gh: gh(head), number: 7, config, record: readRecord(d) }).failures, []);
    record(stop("reviewer", REVIEW.replace("pass", "block").replace("blocking: 0", "blocking: 1")), d, config);
    assert.deepEqual(checkPr({ gh: gh(head), number: 7, config, record: readRecord(d) }).failures, [
      "reviewer 판정이 pass가 아니다(block)",
      "reviewer blocking 1건 남음",
    ]);
  });
});

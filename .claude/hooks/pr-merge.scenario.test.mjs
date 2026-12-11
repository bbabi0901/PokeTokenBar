import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, mkdirSync, symlinkSync, writeFileSync, chmodSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { run } from "./pr-merge.mjs";
import { DEFAULTS } from "./config.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const HEAD = "abcdef1234567890abcdef1234567890abcdef12";
const body = (b) =>
  `verdict: pass\nblocking: ${b}\nreviewed: ${HEAD}\n\nqa-verdict: pass\nblocking: 0\nreviewed: ${HEAD}\nunverified: 0`;

// source: base 브랜치에 커밋된 설정의 verdict.source 흉내(작업 트리 설정으로는 이 키를 바꿀 수 없다).
function fakeGh({ blocking = 0, throwOn, files = "src/a.ts", source = "body" } = {}) {
  const calls = [];
  const gh = (args) => {
    calls.push(args);
    if (args.some((a) => a.includes("/contents/.claude/harness.config.json"))) return JSON.stringify({ verdict: { source } });
    if (args.some((a) => a.includes("/contents/"))) throw new Error("gh: Not Found (HTTP 404)");
    if (throwOn && args[0] === "pr" && args[1] === throwOn)
      throw new Error(`gh ${throwOn}: exit 1`);
    if (args[1] === "view")
      return JSON.stringify({
        number: Number(args[2]),
        title: "feat: 로그인",
        body: body(blocking),
        headRefOid: HEAD,
        statusCheckRollup: [{ __typename: "CheckRun", name: "verify", conclusion: "SUCCESS" }],
        baseRefName: "main",
        headRefName: "feature/x",
        milestone: null,
      });
    if (args[0] === "api") return files;
    return "";
  };
  return { gh, calls };
}

const io = () => {
  const out = [];
  const err = [];
  return { out, err, o: (l) => out.push(l), e: (l) => err.push(l) };
};
// 이 파일은 pr:merge 명령의 동작을 본다. 판정은 PR 본문에서 읽게 두고(가짜 gh의 base 설정이 source "body"), 기록 출처는 아래 한 시험과 merge-check 시험이 본다.
const config = structuredClone(DEFAULTS);
const kinds = (calls) => calls.map((a) => (a[0] === "api" ? "api" : a[1]));

describe("pr:merge (사람용 머지 명령)", () => {
  test("Given 모든 조건 통과 PR When pr:merge 7 Then PR 7을 검사하고 head 고정 머지를 1회 하고 0", async () => {
    const { gh, calls } = fakeGh();
    const x = io();
    assert.equal(await run({ argv: ["7"], gh, out: x.o, err: x.e, config }), 0);
    assert.deepEqual(calls[0].slice(0, 3), ["pr", "view", "7"]);
    const merges = calls.filter((a) => a[1] === "merge");
    assert.deepEqual(merges, [
      ["pr", "merge", "7", "--merge", "--match-head-commit", HEAD],
    ]);
  });

  test("Given mergeMethod squash When pr:merge 7 Then --squash로 머지한다", async () => {
    const { gh, calls } = fakeGh();
    const c = { ...config, mergeMethod: "squash" };
    assert.equal(await run({ argv: ["7"], gh, out: () => {}, err: () => {}, config: c }), 0);
    assert.equal(calls.find((a) => a[1] === "merge")[3], "--squash");
  });

  test("Given 잘못된 mergeMethod fast-forward When pr:merge 7 Then gh를 부르지 않고 1(실패 경로)", async () => {
    const { gh, calls } = fakeGh();
    const x = io();
    const c = { ...config, mergeMethod: "fast-forward" };
    assert.equal(await run({ argv: ["7"], gh, out: x.o, err: x.e, config: c }), 1);
    assert.equal(calls.length, 0);
    assert.match(x.err[0], /mergeMethod/);
  });

  for (const argv of [
    ["7", "--override", "r"],
    ["--override", "r", "7"],
  ])
    test(`Given 인자 ${JSON.stringify(argv)} When pr:merge Then view·merge 모두 7로 부른다`, async () => {
      const { gh, calls } = fakeGh();
      await run({ argv, gh, ...{ out: () => {}, err: () => {} }, config });
      for (const a of calls.filter((c) => c[0] === "pr"))
        assert.equal(a[2], "7");
    });

  test("Given 사유가 숫자인 --override 1 7 When pr:merge Then 사유 1이 아니라 PR 7을 머지한다", async () => {
    const { gh, calls } = fakeGh({ blocking: 1 });
    await run({
      argv: ["--override", "1", "7"],
      gh,
      out: () => {},
      err: () => {},
      config,
    });
    assert.deepEqual(
      calls.filter((c) => c[0] === "pr").map((c) => c[2]),
      ["7", "7", "7"],
    );
  });

  test("Given reviewer blocking 1 When --override 없이 pr:merge 7 Then 머지하지 않고 실패 항목을 출력하고 1", async () => {
    const { gh, calls } = fakeGh({ blocking: 1 });
    const x = io();
    assert.equal(await run({ argv: ["7"], gh, out: x.o, err: x.e, config }), 1);
    assert.ok(!kinds(calls).includes("merge"));
    assert.ok(x.err.includes("- reviewer blocking 1건 남음"));
  });

  test('Given 검사 실패 + --override "급한 핫픽스" When pr:merge Then 사유와 실패 항목이 든 코멘트를 머지보다 먼저 남긴다', async () => {
    const { gh, calls } = fakeGh({ blocking: 1 });
    assert.equal(
      await run({
        argv: ["7", "--override", "급한 핫픽스"],
        gh,
        out: () => {},
        err: () => {},
        config,
      }),
      0,
    );
    const k = kinds(calls);
    assert.ok(
      k.indexOf("comment") >= 0 && k.indexOf("comment") < k.indexOf("merge"),
    );
    const c = calls.find((a) => a[1] === "comment");
    assert.match(c[4], /급한 핫픽스/);
    assert.match(c[4], /reviewer blocking 1건 남음/);
  });

  test("Given 검사 실패 + 코멘트 gh가 throw When --override Then 머지하지 않고 1(실패 경로)", async () => {
    const { gh, calls } = fakeGh({ blocking: 1, throwOn: "comment" });
    assert.equal(
      await run({
        argv: ["7", "--override", "r"],
        gh,
        out: () => {},
        err: () => {},
        config,
      }),
      1,
    );
    assert.ok(!kinds(calls).includes("merge"));
  });

  test("Given PR 조회 gh가 throw When pr:merge 7 Then 머지하지 않고 1(실패 경로)", async () => {
    const { gh, calls } = fakeGh({ throwOn: "view" });
    assert.equal(
      await run({ argv: ["7"], gh, out: () => {}, err: () => {}, config }),
      1,
    );
    assert.ok(!kinds(calls).includes("merge"));
  });

  for (const argv of [[], ["--override", "r"], ["--override", "5"]])
    test(`Given 숫자 PR 번호 없음 ${JSON.stringify(argv)} When pr:merge Then gh를 부르지 않고 1`, async () => {
      const { gh, calls } = fakeGh();
      const x = io();
      assert.equal(await run({ argv, gh, out: x.o, err: x.e, config }), 1);
      assert.equal(calls.length, 0);
      assert.match(x.err[0], /PR 번호가 필요해요/);
    });

  test("Given --override 뒤 사유 없음 When pr:merge 7 --override Then 1", async () => {
    const { gh, calls } = fakeGh();
    assert.equal(
      await run({
        argv: ["7", "--override"],
        gh,
        out: () => {},
        err: () => {},
        config,
      }),
      1,
    );
    assert.equal(calls.length, 0);
  });

  test("Given 한글·공백이 든 symlink 경로 When CLI를 인자 없이 실행 Then 안내를 내고 exit 1(가드가 실행을 놓치지 않는다)", () => {
    const base = mkdtempSync(join(tmpdir(), "pm-"));
    const d = join(base, "한글 경로");
    mkdirSync(d);
    symlinkSync(HERE, join(d, "hooks"));
    const r = spawnSync("node", [join(d, "hooks", "pr-merge.mjs")], {
      encoding: "utf8",
    });
    assert.equal(r.status, 1);
    assert.match(r.stderr, /PR 번호가 필요해요/);
  });

  test("Given 기본 설정(판정 출처 record)과 PR head의 기록 When pr:merge 7 Then 머지한다. 기록이 없으면 본문 블록이 통과여도 머지하지 않는다(실패 경로)", async () => {
    const c = structuredClone(DEFAULTS);
    const ok = fakeGh({ source: "record" });
    assert.equal(await run({ argv: ["7"], gh: ok.gh, out: () => {}, err: () => {}, config: c, record: (role, sha) => (sha === HEAD ? body(0) : null) }), 0);
    const no = fakeGh({ source: "record" });
    const x = io();
    assert.equal(await run({ argv: ["7"], gh: no.gh, out: x.o, err: x.e, config: c }), 1);
    assert.ok(!kinds(no.calls).includes("merge"));
    assert.match(x.err.join("\n"), /reviewer 판정 기록 없음/);
  });

  test("Given 게이트 파일(.claude/settings.json)을 바꾼 PR When 사람이 pr:merge 7 Then 사람 전용 변경을 알리고 머지한다", async () => {
    const { gh, calls } = fakeGh({ files: ".claude/settings.json" });
    const x = io();
    assert.equal(await run({ argv: ["7"], gh, out: x.o, err: x.e, config }), 0);
    assert.ok(kinds(calls).includes("merge"));
    assert.match(x.out.join("\n"), /사람 전용 변경: \.claude\/settings\.json/);
  });
});

describe("pr:merge: 머지 전 확인", () => {
  const asked = [];
  const answer = (a) => async (q) => (asked.push(q), a);

  test("Given 통과하는 PR 7 When 확인에 7을 입력 Then 번호·제목·head를 물은 뒤 머지한다", async () => {
    const { gh, calls } = fakeGh();
    assert.equal(await run({ argv: ["7"], gh, out: () => {}, err: () => {}, config, confirm: answer(" #7\n") }), 0);
    assert.match(asked.at(-1), /PR #7 「feat: 로그인」 \(abcdef1\)/);
    assert.ok(kinds(calls).includes("merge"));
  });

  for (const a of ["", "y", "8", "77", undefined])
    test(`Given 통과하는 PR 7 When 확인에 ${JSON.stringify(a)}를 입력 Then 머지하지 않고 1(실패 경로)`, async () => {
      const { gh, calls } = fakeGh();
      const x = io();
      assert.equal(await run({ argv: ["7"], gh, out: x.o, err: x.e, config, confirm: answer(a) }), 1);
      assert.ok(!kinds(calls).includes("merge"));
      assert.match(x.err.join("\n"), /입력한 번호가 PR 번호와 달라/);
    });

  test("Given 검사 실패 + --override When 확인에 다른 번호 Then 우회 코멘트도 남기지 않는다(실패 경로)", async () => {
    const { gh, calls } = fakeGh({ blocking: 1 });
    assert.equal(await run({ argv: ["7", "--override", "r"], gh, out: () => {}, err: () => {}, config, confirm: answer("9") }), 1);
    assert.ok(!kinds(calls).includes("comment") && !kinds(calls).includes("merge"));
  });

  test("Given 검사 실패 + --override 없음 When pr:merge Then 묻지 않고 1", async () => {
    const { gh } = fakeGh({ blocking: 1 });
    const n = asked.length;
    assert.equal(await run({ argv: ["7"], gh, out: () => {}, err: () => {}, config, confirm: answer("7") }), 1);
    assert.equal(asked.length, n);
  });
});

describe("pr:merge: 사람만 실행한다", () => {
  test("Given human false(AI 세션 또는 비TTY) When pr:merge 7 --override x Then gh를 부르지 않고 1(실패 경로)", async () => {
    const { gh, calls } = fakeGh();
    const x = io();
    assert.equal(await run({ argv: ["7", "--override", "x"], gh, out: x.o, err: x.e, config, human: false }), 1);
    assert.equal(calls.length, 0);
    assert.match(x.err[0], /사람용 명령/);
  });

  // 가짜 gh를 PATH 앞에 두고 CLI를 그대로 실행한다. 부르면 로그가 남는다.
  const bin = mkdtempSync(join(tmpdir(), "pm-bin-"));
  const log = join(bin, "gh.log");
  writeFileSync(join(bin, "gh"), `#!/bin/sh\necho "$@" >> "${log}"\necho '{}'\n`);
  chmodSync(join(bin, "gh"), 0o755);
  const cli = (env) => {
    const e = { ...process.env, PATH: `${bin}:${process.env.PATH}`, ...env };
    for (const k of Object.keys(env)) if (env[k] === undefined) delete e[k];
    return spawnSync("node", [join(HERE, "pr-merge.mjs"), "7", "--override", "x"], { encoding: "utf8", env: e, cwd: bin });
  };

  for (const [name, env] of [
    ["CLAUDECODE=1(AI 세션의 Bash)", { CLAUDECODE: "1" }],
    ["CLAUDECODE 없음 + stdin이 TTY가 아님(파이프·스크립트)", { CLAUDECODE: undefined }],
  ])
    test(`Given ${name} When CLI로 pr:merge 7 --override x Then exit 1이고 gh를 한 번도 부르지 않는다(실패 경로)`, () => {
      const r = cli(env);
      assert.equal(r.status, 1);
      assert.match(r.stderr, /사람용 명령/);
      assert.equal(existsSync(log), false);
    });
});

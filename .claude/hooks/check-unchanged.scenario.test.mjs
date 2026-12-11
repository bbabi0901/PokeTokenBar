// 불변 확인(check-unchanged.mjs) 시험: 실제 임시 git 레포에서 명령을 그대로 돌려 exit 코드와 출력으로 본다.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, rmSync, realpathSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const SCRIPT = join(dirname(fileURLToPath(import.meta.url)), "check-unchanged.mjs");
const PKG = (test, more = {}) => JSON.stringify({ scripts: { test, ...more } });

// files: { 경로: 내용 | null(삭제) }를 커밋하고 sha를 돌려준다.
function repo() {
  const d = realpathSync(mkdtempSync(join(tmpdir(), "cu-")));
  const git = (...a) => {
    const r = spawnSync("git", ["-C", d, "-c", "user.email=a@b", "-c", "user.name=a", ...a], { encoding: "utf8" });
    assert.equal(r.status, 0, r.stderr);
    return r.stdout.trim();
  };
  git("init", "-q", "-b", "main");
  const commit = (files) => {
    for (const [f, text] of Object.entries(files)) {
      mkdirSync(dirname(join(d, f)), { recursive: true });
      text === null ? rmSync(join(d, f)) : writeFileSync(join(d, f), text);
    }
    git("add", "-A");
    git("commit", "-q", "-m", "x");
    return git("rev-parse", "HEAD");
  };
  const run = (...args) => {
    const r = spawnSync("node", [SCRIPT, ...args], { cwd: d, encoding: "utf8" });
    return { status: r.status, out: r.stdout + r.stderr };
  };
  const base = commit({ "src/a.ts": "1", "docs/product.md": "AC", "package.json": PKG("vitest run") });
  return { commit, run, base };
}

describe("check-unchanged tests-only (3a)", () => {
  test("Given test-writer가 시나리오 테스트만 커밋 When 확인 Then exit 0", () => {
    const { commit, run, base } = repo();
    commit({ "src/a.scenario.test.ts": "t" });
    assert.equal(run("tests-only", "--from", base).status, 0);
  });

  test("Given 제품 코드도 함께 커밋 When 확인 Then exit 1이고 그 파일만 적는다(실패 경로)", () => {
    const { commit, run, base } = repo();
    commit({ "src/a.scenario.test.ts": "t", "src/한글.ts": "2" });
    const r = run("tests-only", "--from", base);
    assert.equal(r.status, 1);
    assert.match(r.out, /src\/한글\.ts/);
    assert.doesNotMatch(r.out, /scenario\.test/);
  });

  test("Given 커밋이 없음 When 확인 Then 통과가 아니라 exit 1(실패 경로)", () => {
    const { run, base } = repo();
    const r = run("tests-only", "--from", base);
    assert.equal(r.status, 1);
    assert.match(r.out, /커밋된 변경이 없다/);
  });
});

describe("check-unchanged impl (4b·4c)", () => {
  const setup = () => {
    const r = repo();
    return { ...r, scenario: r.commit({ "src/a.scenario.test.ts": "t" }) };
  };

  test("Given 시나리오 sha 뒤에 제품 코드와 package.json의 다른 스크립트만 바뀜 When 확인 Then exit 0", () => {
    const { commit, run, base, scenario } = setup();
    commit({ "src/a.ts": "2", "package.json": PKG("vitest run", { build: "b" }) });
    const r = run("impl", "--base", base, "--scenario", scenario);
    assert.equal(r.status, 0, r.out);
  });

  for (const [what, files, re] of [
    ["기획 문서", { "docs/product.md": "AC2" }, /4b\): docs\/product\.md/],
    ["시나리오 테스트 내용", { "src/a.scenario.test.ts": "약화" }, /4c\): src\/a\.scenario\.test\.ts/],
    ["시나리오 테스트 이름(글롭 밖으로 옮김)", { "src/a.scenario.test.ts": null, "src/a.test.ts": "t" }, /4c\): src\/a\.scenario\.test\.ts/],
    ["test 스크립트", { "package.json": PKG("true") }, /test 스크립트가 바뀌었다\(4c\): package\.json/],
    ["test 스크립트(package.json 삭제)", { "package.json": null }, /test 스크립트가 바뀌었다\(4c\): package\.json/],
  ])
    test(`Given implementer가 ${what}를 바꿈 When 확인 Then exit 1이고 무엇인지 적는다(실패 경로)`, () => {
      const { commit, run, base, scenario } = setup();
      commit(files);
      const r = run("impl", "--base", base, "--scenario", scenario);
      assert.equal(r.status, 1);
      assert.match(r.out, re);
      assert.equal(r.out.trim().split("\n").length, 1);
    });

  test("Given senior-dev가 시나리오 테스트 둘을 고치고 하나만 보고에 적음 When 그 하나를 --allow Then 적지 않은 것만 걸린다", () => {
    const { commit, run, base } = setup();
    const scenario = commit({ "src/b.scenario.test.ts": "t" });
    commit({ "src/a.scenario.test.ts": "t2", "src/b.scenario.test.ts": "t2" });
    const r = run("impl", "--base", base, "--scenario", scenario, "--allow", "src/a.scenario.test.ts");
    assert.equal(r.status, 1);
    assert.match(r.out, /src\/b\.scenario/);
    assert.doesNotMatch(r.out, /src\/a\.scenario/);
    assert.equal(run("impl", "--base", base, "--scenario", scenario, "--allow", "src/a.scenario.test.ts", "--allow", "src/b.scenario.test.ts").status, 0);
  });

  test("Given direct 경로(시나리오 sha 없음)에서 기준 sha 뒤 시나리오 테스트가 바뀜 When --base만 줌 Then 기준 sha와 비교해 exit 1", () => {
    const { commit, run } = setup();
    const base = commit({ "src/c.ts": "1" });
    commit({ "src/a.scenario.test.ts": "t2" });
    assert.match(run("impl", "--base", base).out, /4c\): src\/a\.scenario\.test\.ts/);
  });

  for (const [what, args] of [
    ["없는 sha", ["impl", "--base", "deadbeef"]],
    ["시나리오 sha만 없는 sha", ["impl", "--base", "HEAD", "--scenario", "null"]],
    ["sha 빠짐", ["impl"]],
    ["모르는 옵션", ["impl", "--base", "HEAD", "--scenaro", "HEAD"]],
    ["모르는 명령", ["all", "--base", "HEAD"]],
  ])
    test(`Given ${what} When 확인 Then 통과가 아니라 exit 2(실패 경로)`, () => {
      const r = repo().run(...args);
      assert.equal(r.status, 2);
      assert.match(r.out, /확인하지 못했다/);
    });
});

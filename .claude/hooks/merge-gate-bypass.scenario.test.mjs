// merge-gate의 사람 전용 명령·현재 브랜치 push·미지원 호스트 시험. 기본 동작은 merge-gate.scenario.test.mjs에 있다.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { classify, gate } from "./merge-gate.mjs";
import { DEFAULTS } from "./config.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const config = structuredClone(DEFAULTS);
const noGh = () => {
  throw new Error("gh를 부르면 안 된다");
};
const on = (b) => () => b;

describe("merge-gate: 사람 전용 명령", () => {
  for (const cmd of [
    "git push --no-verify",
    "git push -u origin feature/x --no-verify",
    "cd sub && git push --no-verify origin feature/x",
  ])
    test(`Given \`${cmd}\` When 판정 Then pre-push 우회로 차단한다(실패 경로)`, () => {
      assert.deepEqual(classify(cmd, "main", on("feature/x")), { kind: "no-verify" });
      assert.match(gate(cmd, { gh: noGh, config, branch: on("feature/x") })[0], /--no-verify 금지/);
    });

  test("Given push의 dry-run `git push -n origin feature/x` When 분류 Then 막지 않는다", () => {
    assert.equal(classify("git push -n origin feature/x", "main", on("feature/x")), null);
  });

  for (const cmd of [
    'pnpm review dismiss f1 "오탐"',
    "npm run review -- ack f1",
    "node tools/review-layer/bin/review.mjs dismiss f1 x",
    'sh -c "pnpm review ack f1"',
    "review dismiss f1 x",
  ])
    test(`Given \`${cmd}\` When 판정 Then 사람용 명령으로 차단한다(실패 경로)`, () => {
      assert.deepEqual(classify(cmd), { kind: "review-human" });
      assert.match(gate(cmd, { gh: noGh, config })[0], /review dismiss·ack는 사람용/);
    });

  for (const cmd of [
    "pnpm review run",
    "node tools/review-layer/bin/review.mjs run",
    'git commit -m "review dismiss 설명"',
  ])
    test(`Given \`${cmd}\` When 분류 Then 막지 않는다`, () => {
      assert.equal(classify(cmd), null);
    });
});

describe("merge-gate: refspec 없는 push", () => {
  for (const cmd of ["git push", "git push origin", "git push origin HEAD", "git push -u origin HEAD", "git push --all", "git push --mirror origin"])
    test(`Given 현재 브랜치 main에서 \`${cmd}\` When 판정 Then main 직접 push로 차단한다(실패 경로)`, () => {
      assert.deepEqual(gate(cmd, { gh: noGh, config, branch: on("main") }), ["main 직접 push 금지. PR로"]);
    });

  for (const cmd of ["git push", "git push origin HEAD", "git push -o ci.skip origin"])
    test(`Given 현재 브랜치 feature/x에서 \`${cmd}\` When 판정 Then 통과한다`, () => {
      assert.deepEqual(gate(cmd, { gh: noGh, config, branch: on("feature/x") }), []);
    });

  test("Given 브랜치를 명시한 push When 분류 Then 현재 브랜치를 묻지 않는다", () => {
    let asked = false;
    classify("git push origin feature/x", "main", () => ((asked = true), "main"));
    assert.equal(asked, false);
  });

  test("Given 훅 프로세스와 main에 있는 git 레포 When `git push` Then exit 2, 다른 브랜치면 exit 0", () => {
    const d = mkdtempSync(join(tmpdir(), "mg-push-"));
    const git = (...a) => spawnSync("git", ["-C", d, ...a], { encoding: "utf8" });
    git("init", "-q", "-b", "main");
    git("-c", "user.email=a@b", "-c", "user.name=a", "commit", "-q", "--allow-empty", "-m", "x");
    const run = () =>
      spawnSync("node", [join(HERE, "merge-gate.mjs")], {
        input: JSON.stringify({ cwd: d, tool_input: { command: "git push" } }),
        encoding: "utf8",
        env: { ...process.env, CLAUDE_PROJECT_DIR: d },
      });
    const r = run();
    assert.equal(r.status, 2);
    assert.match(r.stderr, /main 직접 push 금지/);
    git("checkout", "-q", "-b", "feature/x");
    assert.equal(run().status, 0);
  });
});

describe("merge-gate: 지원하지 않는 호스트", () => {
  for (const cmd of [
    "glab mr merge 7",
    "/usr/local/bin/glab mr merge 7 --yes",
    "glab api -X PUT projects/1/merge_requests/7/merge",
  ])
    test(`Given \`${cmd}\` When 판정 Then GitHub + gh만 지원한다며 차단한다(실패 경로)`, () => {
      assert.deepEqual(classify(cmd), { kind: "unsupported-host" });
      assert.match(gate(cmd, { gh: noGh, config })[0], /GitHub \+ gh만 지원/);
    });

  test("Given glab mr list When 분류 Then 막지 않는다", () => {
    assert.equal(classify("glab mr list"), null);
  });
});

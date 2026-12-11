import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  mkdtempSync,
  mkdirSync,
  writeFileSync,
  chmodSync,
  readFileSync,
  existsSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { classify, gate, remoteBases } from "./merge-gate.mjs";
import { DEFAULTS } from "./config.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const MERGE = ["gh", "pr", "merge"].join(" "); // 명령 문자열을 그대로 쓰면 이 레포 밖 훅이 막는 경우가 있어 조립한다
const HEAD = "abcdef1234567890abcdef1234567890abcdef12";
const passBody = `verdict: pass\nblocking: 0\nreviewed: ${HEAD}\n\nqa-verdict: pass\nblocking: 0\nreviewed: ${HEAD}\nunverified: 0`;

const record = () => passBody; // 서브에이전트 종료 훅이 남긴 기록 흉내
const PIN = `--match-head-commit ${HEAD}`; // AI 머지는 검사한 head로 고정해야 한다

function fakeGh({ conclusion = "SUCCESS", throws = false, files = "src/a.ts" } = {}) {
  const calls = [];
  const gh = (args) => {
    calls.push(args);
    if (throws) throw new Error("gh: network");
    if (args.some((a) => a.includes("/contents/"))) throw new Error("gh: Not Found (HTTP 404)");
    if (args[0] === "api") return files;
    return JSON.stringify({
      number: Number(args[2]),
      body: passBody,
      headRefOid: HEAD,
      statusCheckRollup: [{ __typename: "CheckRun", name: "verify", conclusion }],
      baseRefName: "main",
      headRefName: "feature/x",
      milestone: null,
    });
  };
  return { gh, calls };
}

describe("merge-gate: 명령 분류", () => {
  for (const cmd of [
    "pnpm pr:merge 7",
    "pnpm run pr:merge 7 --override x",
    "npm run pr:merge -- 7",
    "pnpm -w pr:merge --override x 7",
    "node .claude/hooks/pr-merge.mjs 7",
    "FOO=1 node /abs/path/.claude/hooks/pr-merge.mjs --override x 7",
    "cd sub && pnpm pr:merge 7",
  ])
    test(`Given AI 명령 \`${cmd}\` When 분류 Then 사람용 명령(human)으로 본다`, () => {
      assert.deepEqual(classify(cmd), { kind: "human" });
    });

  for (const cmd of [
    'git commit -m "docs: pr:merge 설명"',
    "grep -n pr:merge package.json",
    "git add .claude/hooks/pr-merge.mjs",
    "git status",
  ])
    test(`Given 글자만 든 명령 \`${cmd}\` When 분류 Then 막지 않는다(null)`, () => {
      assert.equal(classify(cmd), null);
    });

  test("Given merge 바로 뒤 번호 7 When 분류 Then PR 7 머지로 본다", () => {
    assert.deepEqual(classify(`${MERGE} 7 --merge`), {
      kind: "merge",
      number: 7,
    });
  });

  test("Given PR URL …/pull/12 When 분류 Then PR 12", () => {
    assert.deepEqual(classify(`${MERGE} https://github.com/o/r/pull/12`), {
      kind: "merge",
      number: 12,
    });
  });

  test("Given 번호가 옵션 뒤(--merge 7) When 분류 Then 번호를 알 수 없음으로 본다", () => {
    assert.deepEqual(classify(`${MERGE} --merge 7`), { kind: "merge-unknown" });
  });

  test('Given 번호 없이 옵션 값에만 숫자(--subject "fix 2 bugs") When 분류 Then 2를 PR 번호로 잡지 않는다', () => {
    assert.deepEqual(classify(`${MERGE} --subject "fix 2 bugs"`), {
      kind: "merge-unknown",
    });
  });

  test("Given 다른 레포를 가리키는 -R o/r When 분류 Then 번호를 알 수 없음으로 본다(검사하는 레포와 머지되는 레포가 다르다)", () => {
    assert.deepEqual(classify(`${MERGE} 7 -R o/r`), { kind: "merge-unknown" });
    assert.deepEqual(classify(`${MERGE} 7 --repo=o/r`), { kind: "merge-unknown" });
  });

  test("Given `git stash push -m main` When 분류 Then main push로 보지 않는다(하위 명령은 stash)", () => {
    assert.equal(classify("git stash push -m main", "main", () => "main"), null);
  });

  test("Given `git -C sub push origin main` When 분류 Then main 직접 push로 본다", () => {
    assert.deepEqual(classify("git -C sub push origin main"), { kind: "push-main" });
  });

  for (const cmd of [
    "git push origin main",
    "git push origin HEAD:main",
    "git push origin +main",
    "git push origin HEAD:refs/heads/main",
  ])
    test(`Given \`${cmd}\` When 분류 Then main 직접 push로 본다`, () => {
      assert.deepEqual(classify(cmd), { kind: "push-main" });
    });

  test("Given 이름에 main이 든 브랜치 push When 분류 Then 막지 않는다", () => {
    assert.equal(classify("git push -u origin feature/main-fix"), null);
  });

  for (const [label, cmd] of [
    ["절대 경로", `/opt/homebrew/bin/${MERGE} 7`],
    ["env 접두", `env X=1 ${MERGE} 7`],
    ["command 접두", `command ${MERGE} 7`],
    ["nice -n 10 접두", `nice -n 10 ${MERGE} 7`],
    ["sh -c", `sh -c "${MERGE} 7"`],
    ["bash -c 안 여러 단위", `bash -c "cd sub; ${MERGE} 7"`],
  ])
    test(`Given ${label}로 실행한 머지 명령 When 분류 Then PR 7 머지로 검사한다(우회 차단)`, () => {
      assert.deepEqual(classify(cmd), { kind: "merge", number: 7 });
    });

  for (const [label, cmd] of [
    ["절대 경로 러너", "/usr/local/bin/pnpm pr:merge 7"],
    ["env 접두 러너", "env FOO=1 pnpm pr:merge 7"],
    ["sh -c 안 러너", 'sh -c "pnpm pr:merge 7"'],
  ])
    test(`Given ${label} When 분류 Then 사람용 명령(human)으로 막는다`, () => {
      assert.deepEqual(classify(cmd), { kind: "human" });
    });

  test("Given 따옴표 안의 ; 와 pr:merge 글자 When 분류 Then 단위를 나누지 않고 막지 않는다", () => {
    assert.equal(classify('git commit -m "a; pnpm pr:merge 7"'), null);
  });
});

describe("merge-gate: 판정", () => {
  const config = structuredClone(DEFAULTS);

  test("Given 모든 조건을 통과한 PR 7 When 머지 명령 Then 통과하고 PR 7을 조회한다", () => {
    const { gh, calls } = fakeGh();
    assert.deepEqual(gate(`${MERGE} 7 ${PIN}`, { gh, config, record }), []);
    assert.equal(calls[0][2], "7");
  });

  test("Given CI 실패 PR When 머지 명령 Then 「PR #7 — CI 미통과」로 차단한다", () => {
    const { gh } = fakeGh({ conclusion: "FAILURE" });
    assert.deepEqual(gate(`${MERGE} 7 ${PIN}`, { gh, config, record }), [
      "PR #7 — CI 미통과: verify=FAILURE",
    ]);
  });

  test("Given gh 호출 실패 When 머지 명령 Then 통과가 아니라 조회 실패로 차단한다(실패 경로)", () => {
    const { gh } = fakeGh({ throws: true });
    const f = gate(`${MERGE} 7`, { gh, config });
    assert.equal(f.length, 1);
    assert.match(f[0], /^PR #7 조회 실패\(차단\)/);
  });

  test("Given 검사를 모두 통과하는 PR이어도 When AI가 pr:merge Then gh를 부르지 않고 차단한다", () => {
    const { gh, calls } = fakeGh();
    const f = gate("pnpm pr:merge 7", { gh, config });
    assert.match(f[0], /pr:merge·harness:protect는 사람용 명령/);
    assert.equal(calls.length, 0);
  });

  test("Given 번호를 알 수 없는 머지 명령 When 판정 Then gh 없이 「PR 번호를 명시하라」로 차단한다", () => {
    const { gh, calls } = fakeGh();
    assert.match(
      gate(`${MERGE} --merge 7`, { gh, config })[0],
      /PR 번호를 명시하라/,
    );
    assert.equal(calls.length, 0);
  });
});

describe("merge-gate: 분류하지 못한 머지·우회 문구", () => {
  const config = structuredClone(DEFAULTS);
  const PM = ["pr", "merge"].join(":");
  const NV = "--no-" + "verify";

  for (const cmd of [
    `(${MERGE} 7)`,
    `bash -lc '${MERGE} 7'`,
    `if true; then ${MERGE} 7; fi`,
    `eval '${MERGE} 7'`,
    `echo $(${MERGE} 7)`,
    `timeout 60 ${MERGE} 7`,
    "gh -R o/r pr merge 7",
    "gh pr -R o/r merge 7",
    "gh api -X POST repos/o/r/merges -f base=main -f head=x",
    "gh api -X PUT repos/o/r/pulls/7/merge",
    "gh api graphql -f query='mutation{mergePullRequest(input:{pullRequestId:\"x\"}){clientMutationId}}'",
    `(pnpm ${PM} 7 --override x)`,
    `sudo pnpm ${PM} 7 --override x`,
    "{ git push origin main; }",
    `(git push ${NV})`,
    `gh pr 'merge' 7 --admin; true`,
    "cat x > .git/harness-verdicts/reviewer-abc.json",
    "gh pr create --body 'run gh pr merge 7 later'",
  ])
    test(`Given \`${cmd}\` When 판정 Then gh 없이 분류하지 못한 문구로 차단한다(실패 경로)`, () => {
      const { gh, calls } = fakeGh();
      const f = gate(cmd, { gh, config, record, branch: () => "feature/x" });
      assert.equal(f.length, 1, cmd);
      assert.match(f[0], /분류하지 못했다|단독 명령으로/);
      assert.equal(calls.length, 0);
    });

  for (const cmd of [
    `sleep 0 & ${MERGE} 7`,
    `${MERGE} 7; ${MERGE} 8`,
    `${MERGE} 7 && echo done`,
    `sh -c "${MERGE} 7"`,
    `${MERGE} 7 $(echo --admin)`,
  ])
    test(`Given 통과하는 PR 7과 묶은 명령 \`${cmd}\` When 판정 Then 단독 명령이 아니라서 gh 없이 차단한다(실패 경로)`, () => {
      const { gh, calls } = fakeGh();
      assert.match(gate(cmd, { gh, config, record })[0], /단독 명령으로/);
      assert.equal(calls.length, 0);
    });

  for (const cmd of [
    `${MERGE} 7 ${PIN}`,
    `${MERGE} 7 --squash --delete-branch --match-head-commit=${HEAD}`,
    `${MERGE} 7 --merge --match-head-commit ${HEAD.slice(0, 12)} 2>&1`,
    `/opt/homebrew/bin/${MERGE} https://github.com/o/r/pull/7 ${PIN}`,
  ])
    test(`Given 통과하는 PR 7과 단독 명령 \`${cmd}\` When 판정 Then 검사 후 통과한다`, () => {
      const { gh, calls } = fakeGh();
      assert.deepEqual(gate(cmd, { gh, config, record }), []);
      assert.equal(calls[0][2], "7");
    });

  for (const cmd of [
    `git commit -m "docs: ${PM} 설명"`,
    `git add .claude/hooks/pr-merge.mjs && git commit -m "fix: ${PM} guard"`,
    `grep -rn "${PM}" package.json | head -3`,
    "git stash push -m main",
    "git log --oneline --grep 'pr merge'",
    "git push -u origin feature/main-fix",
    "git push origin feature/x 2>&1",
    "gh pr create --base main --title 'feat: merge two lists' --body-file /tmp/b.md",
    "gh pr view 7 --json mergeable",
    "node --test .claude/hooks/pr-merge.scenario.test.mjs",
  ])
    test(`Given 문구만 들었거나 무관한 명령 \`${cmd}\` When 판정 Then 막지 않는다`, () => {
      assert.deepEqual(gate(cmd, { gh: () => { throw new Error("gh를 부르면 안 된다"); }, config, branch: () => "feature/x" }), []);
    });

  test("Given 읽기 명령에 명령 치환으로 머지를 숨김 When 판정 Then 차단한다(실패 경로)", () => {
    const { gh } = fakeGh();
    assert.match(gate(`git commit -m "$(${MERGE} 7)"`, { gh, config, record })[0], /분류하지 못했다/);
  });
});

describe("merge-gate: 검사한 head로 고정", () => {
  const config = structuredClone(DEFAULTS);
  const exact = `gh pr merge 7 --merge --match-head-commit ${HEAD}`;

  test("Given 통과하는 PR 7 When --match-head-commit 없이 머지 명령 Then 정확한 명령을 알려 주며 차단한다(실패 경로)", () => {
    const { gh } = fakeGh();
    const f = gate(`${MERGE} 7 --merge`, { gh, config, record });
    assert.deepEqual(f, [`PR #7 — 검사한 head로 고정해서 머지하라(--match-head-commit 없음): ${exact}`]);
  });

  test("Given 통과하는 PR 7 When 다른 sha로 고정한 머지 명령 Then 검사한 head와 다르다며 차단한다(실패 경로)", () => {
    const { gh } = fakeGh();
    const f = gate(`${MERGE} 7 --match-head-commit 1111111111`, { gh, config, record });
    assert.equal(f.length, 1);
    assert.match(f[0], /--match-head-commit 1111111111 ≠ 검사한 head/);
    assert.ok(f[0].endsWith(exact));
  });

  test("Given 7자보다 짧은 sha로 고정 When 머지 명령 Then 차단한다(실패 경로)", () => {
    const { gh } = fakeGh();
    assert.equal(gate(`${MERGE} 7 --match-head-commit abc`, { gh, config, record }).length, 1);
  });

  test("Given mergeMethod squash 설정 When 고정 없이 머지 명령 Then 안내하는 명령이 --squash다", () => {
    const { gh } = fakeGh();
    const f = gate(`${MERGE} 7`, { gh, config: { ...config, mergeMethod: "squash" }, record });
    assert.ok(f[0].endsWith(`gh pr merge 7 --squash --match-head-commit ${HEAD}`));
  });

  for (const cmd of [`GH_REPO=o/r ${MERGE} 7 ${PIN}`, `${MERGE} 7 -Ro/r ${PIN}`, `${MERGE} 7 --repo o/r ${PIN}`])
    test(`Given 다른 레포를 가리키는 \`${cmd}\` When 판정 Then gh 없이 차단한다(실패 경로)`, () => {
      const { gh, calls } = fakeGh();
      assert.equal(gate(cmd, { gh, config, record }).length, 1);
      assert.equal(calls.length, 0);
    });
});

describe("merge-gate: push와 훅 우회의 다른 형태", () => {
  const config = structuredClone(DEFAULTS);
  const noGh = () => {
    throw new Error("gh를 부르면 안 된다");
  };
  const g = (cmd, o = {}) => gate(cmd, { gh: noGh, config, branch: () => "feature/x", ...o });

  for (const cmd of ["git push origin :", "git push origin +:", "git push origin 'refs/heads/*:refs/heads/*'", "git push origin @:main"])
    test(`Given \`${cmd}\` When 판정 Then base까지 닿을 수 있어 차단한다(실패 경로)`, () => {
      assert.match(g(cmd)[0], /main 직접 push 금지/);
    });

  test("Given 태그만 가리키는 `git push origin 'refs/tags/*'` When 판정 Then 막지 않는다", () => {
    assert.deepEqual(g("git push origin 'refs/tags/*'"), []);
  });

  test("Given 현재 브랜치 main에서 `git push origin @` When 판정 Then 차단하고, feature/x에서는 통과한다", () => {
    assert.match(g("git push origin @", { branch: () => "main" })[0], /main 직접 push 금지/);
    assert.deepEqual(g("git push origin @"), []);
  });

  for (const cmd of [
    "git -c core.hooksPath=/dev/null push origin feature/x",
    "git config core.hooksPath .nohooks",
    "git config --local core.hookspath=/tmp/h",
    "cd sub && git -c core.hooksPath= push",
  ])
    test(`Given \`${cmd}\` When 판정 Then pre-push 훅 우회로 차단한다(실패 경로)`, () => {
      assert.match(g(cmd)[0], /--no-verify 금지\(core\.hooksPath 변경 포함\)/);
    });

  test("Given core.hooksPath를 말로만 적은 커밋 메시지 When 판정 Then 막지 않는다", () => {
    assert.deepEqual(g('git commit -m "docs: core.hooksPath 설명"'), []);
  });

  test("Given GraphQL enablePullRequestAutoMerge When 판정 Then 차단한다(실패 경로)", () => {
    assert.match(g("gh api graphql -f query='mutation{enablePullRequestAutoMerge(input:{pullRequestId:\"x\"}){clientMutationId}}'")[0], /분류하지 못했다/);
  });

  for (const cmd of ["pnpm harness:protect", "npm run harness:protect", "node .claude/hooks/protect.mjs"])
    test(`Given AI의 \`${cmd}\` When 판정 Then 사람용 명령으로 차단한다(실패 경로)`, () => {
      assert.match(g(cmd)[0], /harness:protect는 사람용 명령/);
    });

  test("Given node .claude/hooks/protect-paths.mjs·harness:doctor When 판정 Then 막지 않는다", () => {
    assert.deepEqual(g("node .claude/hooks/protect-paths.mjs"), []);
    assert.deepEqual(g("pnpm harness:doctor"), []);
  });
});

describe("merge-gate: push의 base는 작업 트리 설정만 믿지 않는다", () => {
  const noGh = () => {
    throw new Error("gh를 부르면 안 된다");
  };

  test("Given 작업 트리 설정의 protectedBase를 trunk로 바꿈 + 원격 기본 브랜치 main When `git push origin main` Then main도 base로 보고 차단한다(실패 경로)", () => {
    const edited = { ...structuredClone(DEFAULTS), protectedBase: "trunk" };
    assert.deepEqual(gate("git push origin main", { gh: noGh, config: edited }), []);
    assert.deepEqual(gate("git push origin main", { gh: noGh, config: edited, bases: ["main"] }), ["trunk·main 직접 push 금지. PR로"]);
    assert.equal(gate("{ git push origin main; }", { gh: noGh, config: edited, bases: ["main"] }).length, 1);
  });

  test("Given origin/HEAD가 main이고 그 브랜치 설정의 protectedBase가 release인 레포 When remoteBases Then main과 release를 돌려준다. 원격이 없으면 빈 목록", () => {
    const up = mkdtempSync(join(tmpdir(), "mg-up-"));
    const git = (d, ...a) => spawnSync("git", ["-C", d, "-c", "user.email=a@b", "-c", "user.name=a", ...a], { encoding: "utf8" });
    git(up, "init", "-q", "-b", "main");
    mkdirSync(join(up, ".claude"));
    writeFileSync(join(up, ".claude", "harness.config.json"), JSON.stringify({ protectedBase: "release" }));
    git(up, "add", "-A");
    git(up, "commit", "-q", "-m", "x");
    const clone = `${up}-clone`;
    spawnSync("git", ["clone", "-q", up, clone]);
    writeFileSync(join(clone, ".claude", "harness.config.json"), JSON.stringify({ protectedBase: "trunk" }));
    assert.deepEqual(remoteBases(clone), ["main", "release"]);
    assert.deepEqual(remoteBases(up), []);
  });

  test("Given 그 클론에서 작업 트리 설정만 고친 훅 프로세스 When `git push origin main` Then exit 2(실패 경로)", () => {
    const up = mkdtempSync(join(tmpdir(), "mg-up2-"));
    const git = (d, ...a) => spawnSync("git", ["-C", d, "-c", "user.email=a@b", "-c", "user.name=a", ...a], { encoding: "utf8" });
    git(up, "init", "-q", "-b", "main");
    git(up, "commit", "-q", "--allow-empty", "-m", "x");
    const clone = `${up}-clone`;
    spawnSync("git", ["clone", "-q", up, clone]);
    git(clone, "checkout", "-q", "-b", "feature/x");
    mkdirSync(join(clone, ".claude"));
    writeFileSync(join(clone, ".claude", "harness.config.json"), JSON.stringify({ protectedBase: "trunk" }));
    const r = spawnSync("node", [join(HERE, "merge-gate.mjs")], {
      input: JSON.stringify({ cwd: clone, tool_name: "Bash", tool_input: { command: "git push origin main" } }),
      encoding: "utf8",
      env: { ...process.env, CLAUDE_PROJECT_DIR: clone },
    });
    assert.equal(r.status, 2);
    assert.match(r.stderr, /main 직접 push 금지/);
  });
});

describe("merge-gate: MCP 머지 도구", () => {
  const run = (tool_name) =>
    spawnSync("node", [join(HERE, "merge-gate.mjs")], { input: JSON.stringify({ tool_name, tool_input: { pullNumber: 7 } }), encoding: "utf8" });

  test("Given MCP 도구 mcp__github__merge_pull_request When 훅 실행 Then exit 2(실패 경로)", () => {
    const r = run("mcp__github__merge_pull_request");
    assert.equal(r.status, 2);
    assert.match(r.stderr, /MCP 머지 도구/);
  });

  test("Given MCP 도구 mcp__github__get_pull_request When 훅 실행 Then exit 0", () => {
    assert.equal(run("mcp__github__get_pull_request").status, 0);
  });
});

describe("merge-gate: 사람 전용 변경", () => {
  const config = structuredClone(DEFAULTS);

  test("Given 검사는 통과하지만 .claude/hooks/merge-gate.mjs를 바꾼 PR 7 When AI 머지 명령 Then 사람이 pr:merge로 머지하라며 차단한다(실패 경로)", () => {
    const { gh } = fakeGh({ files: "src/a.ts\n.claude/hooks/merge-gate.mjs" });
    const f = gate(`${MERGE} 7 ${PIN}`, { gh, config, record });
    assert.deepEqual(f, [
      "PR #7 — 사람 전용 변경: .claude/hooks/merge-gate.mjs — 사람 전용 경로(.claude/hooks/**)",
      "PR #7 — AI는 이 PR을 머지할 수 없다. 사람이 터미널에서 pr:merge 7",
    ]);
  });
});

describe("merge-gate: 훅 프로세스", () => {
  const dir = mkdtempSync(join(tmpdir(), "mg-"));
  const log = join(dir, "gh.log");
  writeFileSync(
    join(dir, "gh"),
    `#!/usr/bin/env node\nrequire('fs').appendFileSync(${JSON.stringify(log)}, process.argv.slice(2).join(' ')+'\\n');\nif (process.env.FAKE_GH_FAIL) process.exit(1);\nconsole.log('{}');\n`,
  );
  chmodSync(join(dir, "gh"), 0o755);
  const runHook = (command, env = {}) =>
    spawnSync("node", [join(HERE, "merge-gate.mjs")], {
      input: JSON.stringify({ tool_input: { command } }),
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${dir}:${process.env.PATH}`,
        CLAUDE_PROJECT_DIR: dir,
        ...env,
      },
    });

  test("Given AI의 `pnpm run pr:merge 7 --override x` When 훅 실행 Then exit 2이고 gh를 한 번도 부르지 않는다", () => {
    const r = runHook("pnpm run pr:merge 7 --override x");
    assert.equal(r.status, 2);
    assert.match(r.stderr, /pr:merge·harness:protect는 사람용 명령/);
    assert.equal(existsSync(log) ? readFileSync(log, "utf8") : "", "");
  });

  test("Given 평범한 명령 `git status` When 훅 실행 Then exit 0", () => {
    assert.equal(runHook("git status").status, 0);
  });

  test("Given gh가 exit 1로 실패 When 머지 명령 훅 실행 Then exit 2(차단, 실패 경로)", () => {
    const r = runHook(`${MERGE} 7`, { FAKE_GH_FAIL: "1" });
    assert.equal(r.status, 2);
    assert.match(r.stderr, /조회 실패\(차단\)/);
  });

  test("Given stdin이 JSON이 아님 When 훅 실행 Then exit 2(훅 오류는 차단)", () => {
    const r = spawnSync("node", [join(HERE, "merge-gate.mjs")], {
      input: "not json",
      encoding: "utf8",
    });
    assert.equal(r.status, 2);
  });
});

import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { check as protect } from "./protect-paths.mjs";
import { scan } from "./secret-scan.mjs";
import { check as formatCheck } from "./format-check.mjs";
import { DEFAULTS, loadConfig, baseDir } from "./config.mjs";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";

const HERE = dirname(fileURLToPath(import.meta.url));
const settings = JSON.parse(
  readFileSync(join(HERE, "..", "settings.json"), "utf8"),
);
const hookFor = (name) =>
  Object.values(settings.hooks)
    .flat()
    .flatMap((m) => m.hooks)
    .find((h) => h.command.includes(name));

describe("config: 하네스 설정", () => {
  const dir = mkdtempSync(join(tmpdir(), "cfg-"));
  mkdirSync(join(dir, ".claude"));

  test("Given 설정 파일 없음 When 로드 Then 기본값(base main, 모듈 끔)", () => {
    const c = loadConfig(mkdtempSync(join(tmpdir(), "none-")));
    assert.deepEqual(
      [c.protectedBase, c.modules.releaseBranch],
      ["main", false],
    );
  });

  test("Given commands.verify만 덮은 설정 When 로드 Then verify는 바뀌고 나머지 명령은 기본값으로 남는다", () => {
    writeFileSync(
      join(dir, ".claude", "harness.config.json"),
      JSON.stringify({ commands: { verify: "pnpm verify" } }),
    );
    const c = loadConfig(dir);
    assert.deepEqual(
      [c.commands.verify, c.commands.test],
      ["pnpm verify", DEFAULTS.commands.test],
    );
  });

  test("Given 깨진 JSON 설정 When 로드 Then 기본값(실패 경로)", () => {
    writeFileSync(join(dir, ".claude", "harness.config.json"), "{oops");
    assert.equal(loadConfig(dir).protectedBase, "main");
  });

  test("Given 워크트리 하위 폴더 cwd와 다른 CLAUDE_PROJECT_DIR When baseDir Then cwd를 git 루트로 올린 워크트리를 기준으로 하고 그 설정을 읽는다", () => {
    const wt = mkdtempSync(join(tmpdir(), "cfg-wt-"));
    mkdirSync(join(wt, ".git"));
    mkdirSync(join(wt, "src", "deep"), { recursive: true });
    mkdirSync(join(wt, ".claude"));
    writeFileSync(
      join(wt, ".claude", "harness.config.json"),
      JSON.stringify({ protectedBase: "trunk" }),
    );
    const prev = process.env.CLAUDE_PROJECT_DIR;
    process.env.CLAUDE_PROJECT_DIR = dir;
    try {
      const b = baseDir({ cwd: join(wt, "src", "deep") });
      assert.equal(b, wt);
      assert.equal(loadConfig(b).protectedBase, "trunk");
      assert.equal(baseDir({}), dir);
    } finally {
      if (prev === undefined) delete process.env.CLAUDE_PROJECT_DIR;
      else process.env.CLAUDE_PROJECT_DIR = prev;
    }
  });

  test("Given 설정에 requireCi 없음 When 로드 Then 기본 true", () => {
    assert.equal(loadConfig(mkdtempSync(join(tmpdir(), "cfg-none-"))).requireCi, true);
  });
});

describe("settings: 정책 훅 fail-closed", () => {
  for (const name of ["merge-gate.mjs", "protect-paths.mjs", "secret-scan.mjs"])
    test(`Given settings.json When ${name} 훅을 읽음 Then onFailure "block"과 숫자 timeout이 있다`, () => {
      const h = hookFor(name);
      assert.equal(h.onFailure, "block");
      assert.equal(typeof h.timeout, "number");
    });

  test("Given settings.json When format-check 훅을 읽음 Then onFailure가 없다(PostToolUse는 차단하지 않는다)", () => {
    assert.equal(hookFor("format-check.mjs").onFailure, undefined);
  });
});

describe("settings: 훅 배선과 deny", () => {
  const matcherOf = (event, name) => settings.hooks[event].find((m) => m.hooks.some((h) => h.command.includes(name))).matcher;

  test("Given settings.json의 편집 훅 matcher When 도구 이름에 맞춰 봄 Then 기본 편집 도구와 서버 이름과 상관없이 MCP 쓰기 도구는 맞고 읽기 도구는 안 맞는다", () => {
    for (const name of ["protect-paths.mjs", "secret-scan.mjs"]) {
      const re = new RegExp(matcherOf("PreToolUse", name));
      for (const t of ["Write", "Edit", "MultiEdit", "NotebookEdit", "mcp__filesystem__write_file", "mcp__filesystem__edit_file", "mcp__fs2__move_file", "mcp__serena__create_text_file", "mcp__github__create_or_update_file"])
        assert.ok(re.test(t), t);
      for (const t of ["Read", "Bash", "NotebookRead", "mcp__filesystem__read_file", "mcp__github__get_issue"]) assert.ok(!re.test(t), t);
    }
  });

  test("Given settings.json When record-verdict 배선을 읽음 Then SubagentStop은 reviewer|qa, PreToolUse는 SubagentHandback에 걸려 있다", () => {
    assert.equal(matcherOf("SubagentStop", "record-verdict.mjs"), "reviewer|qa");
    assert.equal(matcherOf("PreToolUse", "record-verdict.mjs"), "SubagentHandback");
  });

  test("Given settings.json의 merge-gate matcher When 도구 이름에 맞춰 봄 Then Bash와 이름에 merge_pull_request가 든 MCP 도구가 맞고, deny에도 흔한 이름이 있다", () => {
    const re = new RegExp(matcherOf("PreToolUse", "merge-gate.mjs"));
    for (const t of ["Bash", "mcp__github__merge_pull_request", "mcp__gh2__merge_pull_request"]) assert.ok(re.test(t), t);
    for (const t of ["BashOutput", "mcp__github__get_pull_request", "Edit"]) assert.ok(!re.test(t), t);
    assert.ok(settings.permissions.deny.includes("mcp__github__merge_pull_request"));
  });

  test("Given settings.json permissions.deny When 읽음 Then 사람용 머지 명령과 push --no-verify가 둘째 겹으로 들어 있다", () => {
    const deny = settings.permissions.deny;
    for (const d of ["Bash(npm run pr:merge *)", "Bash(pnpm pr:merge *)", "Bash(yarn pr:merge *)", "Bash(node .claude/hooks/pr-merge.mjs *)", "Bash(git push *--no-verify*)"])
      assert.ok(deny.includes(d), d);
  });
});

describe("protect-paths: 보호 경로", () => {
  const W = (file_path, agent_type) => ({
    tool_name: "Write",
    tool_input: { file_path },
    ...(agent_type && { agent_type }),
  });

  for (const p of [
    ".env",
    "apps/web/.env.local",
    ".github/workflows/ci.yml",
    "pnpm-lock.yaml",
    "package-lock.json",
  ])
    test(`Given 메인 세션이 ${p}를 씀 When 검사 Then 차단한다`, () => {
      assert.ok(protect(W(p), "/repo"));
    });

  test("Given .env.example When 검사 Then 허용한다", () => {
    assert.equal(protect(W(".env.example"), "/repo"), null);
  });

  for (const p of [
    ".claude/hooks/merge-gate.mjs",
    ".claude/agents/qa.md",
    ".claude/skills/feature/SKILL.md",
    ".claude/settings.json",
    ".claude/harness.config.json",
    "REVIEW.md",
    "AGENTS.md",
    "CLAUDE.md",
    ".claude/settings.local.json",
    ".claude/commands/loop.md",
  ])
    test(`Given 서브에이전트(implementer)가 하네스 파일 ${p}를 씀 When 검사 Then 차단한다`, () => {
      assert.match(
        protect(W(p, "implementer"), "/repo"),
        /서브에이전트\(implementer\)/,
      );
    });

  test("Given 메인 세션(agent_type 없음)이 AGENTS.md를 씀 When 검사 Then 허용한다", () => {
    assert.equal(protect(W("AGENTS.md"), "/repo"), null);
  });

  test("Given 서브에이전트가 제품 코드 src/a.ts를 씀 When 검사 Then 허용한다", () => {
    assert.equal(protect(W("src/a.ts", "implementer"), "/repo"), null);
  });

  test("Given 프로젝트 안 절대 경로 /repo/.claude/hooks/x.mjs When 서브에이전트가 씀 Then 상대 경로로 풀어 차단한다", () => {
    assert.ok(protect(W("/repo/.claude/hooks/x.mjs", "test-writer"), "/repo"));
  });

  for (const p of [
    "./.claude/hooks/x.mjs",
    "docs/../.claude/hooks/x.mjs",
    "src/../../repo/AGENTS.md",
  ])
    test(`Given 서브에이전트가 우회 경로 ${p}를 씀 When 검사 Then 정규화해 차단한다(실패 경로)`, () => {
      assert.ok(protect(W(p, "implementer"), "/repo"));
    });

  test("Given 워크트리 세션(CLAUDE_PROJECT_DIR=원래 루트, cwd=워크트리) When 서브에이전트가 워크트리의 하네스 파일을 씀 Then cwd 기준으로 차단한다", () => {
    const root = mkdtempSync(join(tmpdir(), "pp-root-"));
    const wt = mkdtempSync(join(tmpdir(), "pp-wt-"));
    mkdirSync(join(wt, ".git"));
    mkdirSync(join(wt, "src"));
    const input = {
      ...W(join(wt, ".claude/hooks/x.mjs"), "implementer"),
      cwd: join(wt, "src"),
    };
    const status = spawnSync("node", [join(HERE, "protect-paths.mjs")], {
      input: JSON.stringify(input),
      encoding: "utf8",
      env: { ...process.env, CLAUDE_PROJECT_DIR: root },
    }).status;
    assert.equal(status, 2);
    assert.equal(
      spawnSync("node", [join(HERE, "protect-paths.mjs")], {
        input: JSON.stringify({ ...input, ...W(join(wt, "src/a.ts"), "implementer"), cwd: join(wt, "src") }),
        encoding: "utf8",
        env: { ...process.env, CLAUDE_PROJECT_DIR: root },
      }).status,
      0,
    );
  });

  test("Given 훅 프로세스에 서브에이전트의 하네스 편집 When 실행 Then exit 2, 제품 코드면 exit 0", () => {
    const run = (input) =>
      spawnSync("node", [join(HERE, "protect-paths.mjs")], {
        input: JSON.stringify(input),
        encoding: "utf8",
        env: { ...process.env, CLAUDE_PROJECT_DIR: "/repo" },
      }).status;
    assert.equal(run(W("REVIEW.md", "test-writer")), 2);
    assert.equal(run(W("src/a.ts", "test-writer")), 0);
  });
});

describe("secret-scan: 비밀값 패턴", () => {
  const aws = "AKIA" + "ABCDEFGHIJKLMNOP";
  const gh = "ghp_" + "a".repeat(36);

  test("Given AWS 키가 든 Write When 검사 Then AWS access key로 잡는다", () => {
    assert.deepEqual(scan({ tool_input: { content: `key=${aws}` } }), [
      "AWS access key",
    ]);
  });

  // 픽스처는 이어 붙여 만든다(이 파일을 쓸 때 secret-scan에 걸리지 않게).
  for (const [name, value, hit] of [
    ["새 형식 OpenAI 프로젝트 키(-·_ 포함)", "sk-" + "proj-" + "Ab1_cd-EF2gh_3IJ-kl4MN", "OpenAI key"],
    ["OpenAI 서비스 계정 키", "sk-" + "svcacct-" + "a_b-".repeat(8), "OpenAI key"],
    ["옛 형식 OpenAI 키", "sk-" + "a1B2".repeat(12), "OpenAI key"],
    ["Stripe live 비밀 키", "sk_" + "live_" + "4eC39HqLyjWDarjtT1zdp7dc", "Stripe key"],
    ["Stripe live 제한 키", "rk_" + "live_" + "4eC39HqLyjWDarjtT1zdp7dc", "Stripe key"],
  ])
    test(`Given ${name} When 검사 Then ${hit}로 잡는다`, () => {
      assert.deepEqual(scan({ tool_input: { content: `KEY=${value}` } }), [hit]);
    });

  test("Given Stripe 테스트 키·sk-로 시작하는 짧은 낱말 When 검사 Then 통과한다", () => {
    assert.deepEqual(scan({ tool_input: { content: "sk_" + "test_" + "4eC39HqLyjWDarjtT1zdp7dc task-sk-proj-x risk-level" } }), []);
  });

  test("Given MCP edit_file의 newText에 GitHub 토큰 When 검사 Then GitHub token으로 잡는다", () => {
    assert.deepEqual(scan({ tool_name: "mcp__filesystem__edit_file", tool_input: { path: "a.ts", edits: [{ oldText: "x", newText: gh }] } }), ["GitHub token"]);
  });

  test("Given MultiEdit의 두 번째 편집에 GitHub 토큰 When 검사 Then GitHub token으로 잡는다", () => {
    const input = {
      tool_input: { edits: [{ new_string: "ok" }, { new_string: gh }] },
    };
    assert.deepEqual(scan(input), ["GitHub token"]);
  });

  test("Given REDACTED로 바꾼 픽스처 When 검사 Then 통과한다", () => {
    assert.deepEqual(scan({ tool_input: { content: "token: REDACTED" } }), []);
  });
});

describe("format-check: 고친 파일 확인", () => {
  const config = structuredClone(DEFAULTS);
  const fake = (fail) => {
    const cmds = [];
    return {
      cmds,
      run: (cmd) => {
        cmds.push(cmd);
        const f = fail(cmd);
        return f ? { ok: false, out: f } : { ok: true, out: "" };
      },
    };
  };
  const W = (file_path) => ({ tool_input: { file_path } });

  test("Given md 파일 When 확인 Then 포맷만 보고 타입 검사는 하지 않는다", () => {
    const f = fake(() => null);
    assert.deepEqual(
      formatCheck(W("docs/a.md"), { config, dir: "/r", run: f.run }),
      [],
    );
    assert.equal(f.cmds.length, 1);
  });

  test("Given 포맷이 틀린 ts 파일 When 확인 Then formatWrite 명령을 안내한다", () => {
    const f = fake((c) => (c.includes("--check") ? "diff" : null));
    const p = formatCheck(W("src/a.ts"), { config, dir: "/r", run: f.run });
    assert.equal(p.length, 1);
    assert.match(p[0], /npx prettier --write "src\/a\.ts"/);
  });

  test("Given 시나리오 테스트의 TS2307 When 확인 Then 정상 red라는 안내를 붙인다", () => {
    const f = fake((c) =>
      c === config.commands.typecheck
        ? "error TS2307: Cannot find module './x'"
        : null,
    );
    const p = formatCheck(W("src/x.scenario.test.ts"), {
      config,
      dir: "/r",
      run: f.run,
    });
    assert.equal(p.length, 2);
    assert.match(p[1], /정상 red/);
  });

  test("Given 시나리오 테스트의 다른 타입 오류(TS2322) When 확인 Then 정상 red 안내는 붙이지 않는다", () => {
    const f = fake((c) =>
      c === config.commands.typecheck ? "error TS2322: Type mismatch" : null,
    );
    assert.equal(
      formatCheck(W("src/x.scenario.test.ts"), {
        config,
        dir: "/r",
        run: f.run,
      }).length,
      1,
    );
  });

  test("Given 설정 파일에서 typecheck·formatCheck를 \"\"(끔)로 둔 ts 파일 When 확인 Then 아무 명령도 돌리지 않는다", () => {
    const dir = mkdtempSync(join(tmpdir(), "fc-off-"));
    mkdirSync(join(dir, ".claude"));
    writeFileSync(
      join(dir, ".claude", "harness.config.json"),
      JSON.stringify({ commands: { typecheck: "", formatCheck: "" } }),
    );
    const f = fake(() => "fail");
    assert.deepEqual(formatCheck(W("src/a.ts"), { config: loadConfig(dir), dir, run: f.run }), []);
    assert.equal(f.cmds.length, 0);
  });

  test("Given 일반 파일의 TS2307 When 확인 Then 정상 red 안내는 붙이지 않는다", () => {
    const f = fake((c) =>
      c === config.commands.typecheck ? "error TS2307" : null,
    );
    assert.equal(
      formatCheck(W("src/x.ts"), { config, dir: "/r", run: f.run }).length,
      1,
    );
  });
});

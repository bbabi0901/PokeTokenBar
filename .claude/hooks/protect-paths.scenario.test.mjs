// protect-paths 우회 경로 회귀 시험. 기본 동작은 policy-hooks.scenario.test.mjs에 있다.
import { test, describe, after } from "node:test";
import assert from "node:assert/strict";
import { check as protect } from "./protect-paths.mjs";
import { DEFAULTS } from "./config.mjs";

const W = (p, agent) => ({
  tool_name: "Write",
  tool_input: { file_path: p },
  ...(agent ? { agent_type: agent } : {}),
});

describe("protect-paths: 대소문자 우회", () => {
  for (const p of [
    "agents.md",
    "Review.md",
    "claude.MD",
    ".Claude/hooks/x.mjs",
    ".CLAUDE/settings.json",
  ])
    test(`Given 서브에이전트가 대소문자만 바꾼 하네스 경로 ${p}를 씀 When 검사 Then 차단한다(실패 경로)`, () => {
      assert.match(protect(W(p, "implementer"), "/repo"), /서브에이전트/);
    });

  for (const p of [".ENV", ".Github/Workflows/ci.yml", "PNPM-LOCK.yaml"])
    test(`Given 누구든 대소문자만 바꾼 보호 경로 ${p}를 씀 When 검사 Then 차단한다(실패 경로)`, () => {
      assert.ok(protect(W(p), "/repo"));
    });

  test("Given 서브에이전트가 docs/setup.md를 씀 When 검사 Then 허용한다", () => {
    assert.equal(protect(W("docs/setup.md", "implementer"), "/repo"), null);
  });
});

describe("protect-paths: 저장소 밖 작업 디렉터리", () => {
  const prev = process.env.CLAUDE_PROJECT_DIR;
  process.env.CLAUDE_PROJECT_DIR = "/repo";
  after(() => {
    if (prev === undefined) delete process.env.CLAUDE_PROJECT_DIR;
    else process.env.CLAUDE_PROJECT_DIR = prev;
  });

  for (const p of ["/repo/AGENTS.md", "/repo/.claude/hooks/x.mjs"])
    test(`Given 저장소 밖 워크트리(/elsewhere)의 서브에이전트가 원래 루트의 ${p}를 절대 경로로 씀 When 검사 Then 차단한다(실패 경로)`, () => {
      assert.match(protect(W(p, "implementer"), "/elsewhere"), /서브에이전트/);
    });

  for (const p of ["/REPO/AGENTS.md", "/Repo/.claude/agents/qa.md"])
    test(`Given 서브에이전트가 루트 대소문자만 바꾼 절대 경로 ${p}를 씀 When 검사 Then 차단한다(실패 경로)`, () => {
      assert.match(protect(W(p, "implementer"), "/repo"), /서브에이전트/);
      assert.match(protect(W(p, "implementer"), "/elsewhere"), /서브에이전트/);
    });

  test("Given 저장소 밖 워크트리의 서브에이전트가 자기 워크트리의 src/a.ts를 씀 When 검사 Then 허용한다", () => {
    assert.equal(protect(W("src/a.ts", "implementer"), "/elsewhere"), null);
  });

  test("Given 원래 루트의 /repo/.env를 저장소 밖에서 씀 When 검사 Then 누구든 차단한다(실패 경로)", () => {
    assert.ok(protect(W("/repo/.env"), "/elsewhere"));
  });
});

describe("protect-paths: review-layer 설정", () => {
  for (const p of [
    ".review/config.json",
    ".review/equivalent-mutants.json",
    "tools/review-layer/bin/review.mjs",
    ".Review/config.json",
  ])
    test(`Given 서브에이전트가 ${p}를 씀 When 검사 Then 차단한다(실패 경로)`, () => {
      assert.match(protect(W(p, "test-writer"), "/repo"), /서브에이전트/);
    });

  test("Given 메인 세션이 .review/equivalent-mutants.json을 씀 When 검사 Then 허용한다", () => {
    assert.equal(protect(W(".review/equivalent-mutants.json"), "/repo"), null);
  });

  test("Given 서브에이전트가 이름만 비슷한 src/review/x.ts를 씀 When 검사 Then 허용한다", () => {
    assert.equal(protect(W("src/review/x.ts", "implementer"), "/repo"), null);
  });
});

describe("protect-paths: 역할별 규칙", () => {
  for (const p of ["src/login.scenario.test.ts", "docs/product.md", "docs/decisions/0002-x.md", "docs/design/home/spec.md", "Docs/Product.md"])
    test(`Given implementer가 ${p}를 씀 When 검사 Then 차단한다(실패 경로)`, () => {
      assert.match(protect(W(p, "implementer"), "/repo"), /implementer가 고칠 수 없다/);
    });

  for (const p of ["src/login.ts", "src/login.test.ts", "docs/setup.md", "docs/product.md.bak"])
    test(`Given implementer가 ${p}를 씀 When 검사 Then 허용한다`, () => {
      assert.equal(protect(W(p, "implementer"), "/repo"), null);
    });

  test("Given scenarioGlob *_scenario_test.go·planningDocs spec/ 설정 When implementer가 그 경로를 씀 Then 차단, 기본 이름은 허용", () => {
    const c = { ...structuredClone(DEFAULTS), scenarioGlob: "*_scenario_test.go", planningDocs: ["spec/"] };
    assert.ok(protect(W("pkg/x_scenario_test.go", "implementer"), "/repo", c));
    assert.ok(protect(W("spec/a.md", "implementer"), "/repo", c));
    assert.equal(protect(W("src/x.scenario.test.ts", "implementer"), "/repo", c), null);
  });

  for (const agent of ["reviewer", "qa"])
    for (const p of ["src/a.ts", "README.md", "src/a.scenario.test.ts", "/repo/tmp/mutant.ts"])
      test(`Given ${agent}가 저장소 안 ${p}를 씀 When 검사 Then 차단한다(실패 경로)`, () => {
        assert.match(protect(W(p, agent), "/repo"), /판정만 한다/);
      });

  test("Given qa가 저장소 밖 임시 폴더의 사본을 씀 When 검사 Then 허용한다(변이 시험)", () => {
    assert.equal(protect(W("/tmp/qa-copy/src/a.ts", "qa"), "/repo"), null);
  });

  for (const agent of ["test-writer", "senior-dev"])
    test(`Given ${agent}가 시나리오 테스트와 제품 코드를 씀 When 검사 Then 허용한다(그대로 둔다)`, () => {
      assert.equal(protect(W("src/a.scenario.test.ts", agent), "/repo"), null);
      assert.equal(protect(W("src/a.ts", agent), "/repo"), null);
    });

  test("Given 메인 세션이 기획 문서를 씀 When 검사 Then 허용한다", () => {
    assert.equal(protect(W("docs/product.md"), "/repo"), null);
  });
});

describe("protect-paths: MCP filesystem 쓰기 도구", () => {
  const M = (tool, tool_input, agent) => ({ tool_name: `mcp__filesystem__${tool}`, tool_input, ...(agent ? { agent_type: agent } : {}) });

  test("Given mcp write_file로 .env를 씀 When 검사 Then 누구든 차단한다(실패 경로)", () => {
    assert.ok(protect(M("write_file", { path: "/repo/.env", content: "x" }), "/repo"));
  });

  test("Given 서브에이전트가 mcp edit_file로 AGENTS.md를 고침 When 검사 Then 차단한다(실패 경로)", () => {
    assert.match(protect(M("edit_file", { path: "AGENTS.md", edits: [] }, "implementer"), "/repo"), /서브에이전트/);
  });

  test("Given mcp move_file로 다른 파일을 CI 워크플로 자리에 옮김·워크플로를 다른 곳으로 옮김 When 검사 Then 둘 다 차단한다(실패 경로)", () => {
    assert.ok(protect(M("move_file", { source: "/repo/x.yml", destination: "/repo/.github/workflows/ci.yml" }), "/repo"));
    assert.ok(protect(M("move_file", { source: "/repo/.github/workflows/ci.yml", destination: "/repo/x.yml" }), "/repo"));
  });

  test("Given qa가 mcp write_file로 저장소 안 파일을 씀 When 검사 Then 차단한다(실패 경로)", () => {
    assert.match(protect(M("write_file", { path: "/repo/src/a.ts", content: "" }, "qa"), "/repo"), /판정만 한다/);
  });

  test("Given mcp read_file·mcp write_file로 제품 코드 When 검사 Then 허용한다", () => {
    assert.equal(protect(M("read_file", { path: "/repo/.env" }), "/repo"), null);
    assert.equal(protect(M("write_file", { path: "/repo/src/a.ts", content: "" }, "implementer"), "/repo"), null);
  });
});

describe("protect-paths: git 내부 파일", () => {
  for (const p of [".git/hooks/pre-push", ".git/harness-verdicts/reviewer-abc.json", "/repo/.git/config"])
    test(`Given 메인 세션이 ${p}를 씀 When 검사 Then 누구든 차단한다(실패 경로)`, () => {
      assert.match(protect(W(p), "/repo"), /git 내부 파일/);
    });

  test("Given 워크트리 세션이 원래 저장소의 .git/harness-verdicts/qa-abc.json을 절대 경로로 씀 When 검사 Then 차단한다(실패 경로)", () => {
    assert.ok(protect(W("/repo/.git/harness-verdicts/qa-abc.json"), "/elsewhere/wt"));
  });

  test("Given .gitignore·.github/ISSUE_TEMPLATE/task.md When 검사 Then 허용한다", () => {
    assert.equal(protect(W(".gitignore"), "/repo"), null);
    assert.equal(protect(W(".github/ISSUE_TEMPLATE/task.md"), "/repo"), null);
  });
});

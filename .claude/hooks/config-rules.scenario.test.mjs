// 프로젝트 규칙을 훅 수정 없이 harness.config.json으로 더하는 키의 시험(protect·secretPatterns·format·scenarioGlob).
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { DEFAULTS, globRe } from "./config.mjs";
import { check as protect } from "./protect-paths.mjs";
import { scan } from "./secret-scan.mjs";
import { check as formatCheck } from "./format-check.mjs";

const cfg = (over) => ({ ...structuredClone(DEFAULTS), ...over });
const W = (p, agent, tool = "Write") => ({
  tool_name: tool,
  tool_input: { file_path: p },
  ...(agent ? { agent_type: agent } : {}),
});

describe("config: 템플릿 설정과 기본값", () => {
  test("Given 템플릿 harness.config.json When DEFAULTS와 비교 Then 키가 같다(--upgrade가 템플릿에서 새 키를 채운다)", () => {
    const here = dirname(fileURLToPath(import.meta.url));
    const tpl = JSON.parse(readFileSync(join(here, "..", "harness.config.json"), "utf8"));
    delete tpl.harnessVersion;
    assert.deepEqual(Object.keys(tpl).sort(), Object.keys(DEFAULTS).sort());
  });

  for (const [glob, yes, no] of [
    ["*.scenario.test.*", "src/a/x.scenario.test.ts", "src/x.test.ts"],
    ["*_scenario_test.go", "pkg/x_scenario_test.go", "pkg/x_test.go"],
    ["test_*_scenario.py", "tests/test_login_scenario.py", "tests/test_login.py"],
    ["docs/rules/**", "docs/rules/a/b.md", "x/docs/rules/a.md"],
    ["**/migrations/*.sql", "migrations/001.sql", "migrations/a/001.sql"],
  ])
    test(`Given glob ${glob} When 매칭 Then ${yes}는 맞고 ${no}는 안 맞는다`, () => {
      assert.ok(globRe(glob).test(yes));
      assert.ok(!globRe(glob).test(no));
    });
});

describe("protect-paths: 설정으로 더한 규칙", () => {
  const dir = mkdtempSync(join(tmpdir(), "prot-cfg-"));
  mkdirSync(join(dir, "migrations"));
  writeFileSync(join(dir, "migrations", "001.sql"), "select 1;");
  const c = cfg({
    protect: {
      ...DEFAULTS.protect,
      harnessExtra: ["docs/rules/**"],
      immutable: ["**/migrations/*.sql"],
      lockfiles: ["Cargo.lock", "poetry.lock", "go.sum"],
    },
  });

  test("Given harnessExtra docs/rules/** When 서브에이전트가 docs/rules/db.md를 씀 Then 차단, 메인 세션은 허용", () => {
    assert.match(protect(W("docs/rules/db.md", "implementer"), dir, c), /서브에이전트/);
    assert.equal(protect(W("docs/rules/db.md"), dir, c), null);
  });

  test("Given immutable 마이그레이션 When 이미 있는 001.sql을 Edit·Write Then 누구든 차단한다(실패 경로)", () => {
    assert.match(protect(W("migrations/001.sql", null, "Edit"), dir, c), /immutable/);
    assert.match(protect(W("migrations/001.sql"), dir, c), /immutable/);
  });

  test("Given immutable 마이그레이션 When 새 002.sql을 Write Then 허용, Edit이면 차단", () => {
    assert.equal(protect(W("migrations/002.sql", "implementer"), dir, c), null);
    assert.ok(protect(W("migrations/002.sql", null, "Edit"), dir, c));
  });

  test("Given lockfiles를 Cargo.lock·poetry.lock·go.sum으로 바꿈 When 각각과 pnpm-lock.yaml을 씀 Then 셋은 차단, pnpm-lock은 허용", () => {
    for (const p of ["Cargo.lock", "svc/poetry.lock", "go.sum"])
      assert.match(protect(W(p), dir, c), /lockfile/, p);
    assert.equal(protect(W("pnpm-lock.yaml"), dir, c), null);
  });

  test("Given 기본 설정 When pnpm-lock.yaml·하위 폴더 package-lock.json을 씀 Then 차단한다(기존 동작)", () => {
    for (const p of ["pnpm-lock.yaml", "web/package-lock.json"])
      assert.match(protect(W(p), dir, cfg({})), /lockfile/, p);
  });

  test("Given 설정 파일의 protect.harnessExtra When 훅이 cwd에서 설정을 읽음 Then 그 경로를 막고 기본 lockfile도 유지한다", () => {
    const d = mkdtempSync(join(tmpdir(), "prot-file-"));
    mkdirSync(join(d, ".git"));
    mkdirSync(join(d, ".claude"));
    writeFileSync(join(d, ".claude", "harness.config.json"), JSON.stringify({ protect: { harnessExtra: ["docs/rules/**"] } }));
    assert.match(protect({ ...W("docs/rules/x.md", "implementer"), cwd: d }), /서브에이전트/);
    assert.match(protect({ ...W("pnpm-lock.yaml"), cwd: d }), /lockfile/);
  });
});

// 픽스처는 문자열을 이어 붙여 만든다(이 파일을 쓸 때 secret-scan에 걸리지 않게).
describe("secret-scan: 기본 패턴과 secretPatterns", () => {
  const S = (content, c = cfg({})) => scan({ tool_input: { content } }, c);
  const pk = "-----BEGIN " + "PRIVATE KEY-----";
  const pg = (pw) => "postgres" + "://app:" + pw + "@db:5432/x";

  test("Given GCP 서비스 계정 JSON When 검사 Then private key로 잡는다", () => {
    const json = JSON.stringify({ type: "service_account", ["private" + "_key"]: `${pk}\nMIIE` });
    assert.deepEqual(S(json), ["private key"]);
  });

  test("Given 비밀번호가 든 postgres URL When 검사 Then 잡는다, 비밀번호가 REDACTED·${VAR}이거나 없으면 통과", () => {
    assert.deepEqual(S(`DATABASE_URL=${pg("s3cret")}`), ["DB connection string with password"]);
    assert.deepEqual(S(`${pg("REDACTED")} ${pg("${DB_PASS}")} postgres://db/x`), []);
  });

  test("Given secretPatterns에 사내 토큰 패턴 When 그 값을 씀 Then 이름으로 잡는다", () => {
    const c = cfg({ secretPatterns: [{ name: "corp token", re: "\\bcorp_[a-z0-9]{16}\\b" }] });
    assert.deepEqual(S("t = corp_abcdef0123456789", c), ["corp token"]);
    assert.deepEqual(S("t = corp_short", c), []);
  });

  test("Given secretPatterns의 깨진 정규식 When 검사 Then 예외를 던진다(훅은 fail-closed로 차단, 실패 경로)", () => {
    assert.throws(() => S("x", cfg({ secretPatterns: [{ name: "bad", re: "(" }] })));
  });
});

describe("format-check: format.ext·scenarioGlob", () => {
  test("Given format.ext에 go만 When .go와 .ts를 고침 Then .go만 포맷 검사한다", () => {
    const cmds = [];
    const run = (cmd) => (cmds.push(cmd), { ok: true, out: "" });
    const config = cfg({ commands: { ...DEFAULTS.commands, typecheck: "" }, format: { ext: ["go"] } });
    for (const f of ["a.go", "a.ts"]) formatCheck({ tool_input: { file_path: f } }, { config, dir: "/r", run });
    assert.deepEqual(cmds, [`${DEFAULTS.commands.formatCheck} "a.go"`]);
  });

  test("Given scenarioGlob *.spec.ts When 그 파일의 TS2307 Then 정상 red 안내, 기본 이름(.scenario.test.ts)은 안내 없음", () => {
    const config = cfg({ scenarioGlob: "*.spec.ts" });
    const run = () => ({ ok: false, out: "error TS2307" });
    const red = (f) => formatCheck({ tool_input: { file_path: f } }, { config, dir: "/r", run }).some((p) => /정상 red/.test(p));
    assert.equal(red("src/x.spec.ts"), true);
    assert.equal(red("src/x.scenario.test.ts"), false);
  });
});

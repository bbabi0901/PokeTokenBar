// 서버 쪽 강제(harness:protect)와 읽기 전용 점검(harness:doctor) 시험. gh는 가짜다(실제 API는 부르지 않는다).
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, chmodSync, existsSync, cpSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { run as protect, desired, current, ACTIONS_APP_ID } from "./protect.mjs";
import { diagnose } from "./doctor.mjs";
import { DEFAULTS } from "./config.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const cfg = (over = {}) => ({ ...structuredClone(DEFAULTS), ...over });
const io = () => {
  const out = [];
  const err = [];
  return { out, err, o: (l) => out.push(l), e: (l) => err.push(l) };
};
// GitHub가 GET …/protection으로 돌려주는 모양
const serverShape = (checks, { admins = true, strict = true } = {}) => ({
  required_status_checks: { strict, contexts: checks, checks: checks.map((context) => ({ context, app_id: ACTIONS_APP_ID })) },
  enforce_admins: { enabled: admins },
  required_pull_request_reviews: { required_approving_review_count: 0, dismiss_stale_reviews: false },
  allow_force_pushes: { enabled: false },
  allow_deletions: { enabled: false },
});
function fakeGh(state) {
  const calls = [];
  const gh = (args, input) => {
    calls.push({ args, input });
    if (args.includes("PUT")) return ((state.value = input), "{}");
    if (state.error) throw new Error(state.error);
    if (state.value === undefined) throw new Error("gh: Branch not protected (HTTP 404)");
    return typeof state.value === "string" ? JSON.stringify(serverOf(JSON.parse(state.value))) : JSON.stringify(state.value);
  };
  return { gh, calls };
}
// PUT으로 보낸 본문을 서버가 GET에서 돌려줄 모양으로 바꾼다
const serverOf = (b) => serverShape((b.required_status_checks?.checks ?? []).map((c) => c.context), { admins: b.enforce_admins });

describe("harness:protect", () => {
  test("Given 보호가 없는 main과 requiredChecks verify·review When 사람이 실행 Then PR 필수·Actions 앱으로 고정한 필수 체크·관리자 적용·force push와 삭제 금지를 PUT한다", () => {
    const state = {};
    const { gh, calls } = fakeGh(state);
    const x = io();
    assert.equal(protect({ gh, out: x.o, err: x.e, config: cfg({ requiredChecks: ["verify", "review"] }) }), 0);
    const put = calls.find((c) => c.args.includes("PUT"));
    assert.deepEqual(put.args, ["api", "-X", "PUT", "repos/{owner}/{repo}/branches/main/protection", "--input", "-"]);
    assert.deepEqual(JSON.parse(put.input), {
      required_status_checks: { strict: true, checks: [{ context: "verify", app_id: 15368 }, { context: "review", app_id: 15368 }] },
      enforce_admins: true,
      required_pull_request_reviews: { required_approving_review_count: 0 },
      restrictions: null,
      allow_force_pushes: false,
      allow_deletions: false,
    });
    assert.match(x.out.join("\n"), /필수 체크\(GitHub Actions 앱, base와 최신\): verify, review/);
  });

  test("Given 방금 건 보호 When 다시 실행 Then 같은 설정이라 PUT하지 않는다(여러 번 돌려도 같다)", () => {
    const state = {};
    const first = fakeGh(state);
    protect({ gh: first.gh, out: () => {}, err: () => {}, config: cfg() });
    const again = fakeGh(state);
    const x = io();
    assert.equal(protect({ gh: again.gh, out: x.o, err: x.e, config: cfg() }), 0);
    assert.equal(again.calls.some((c) => c.args.includes("PUT")), false);
    assert.match(x.out.join("\n"), /이미 같은 설정/);
  });

  test("Given 관리자에게 적용되지 않는 기존 보호 When 실행 Then 고쳐서 PUT한다", () => {
    const state = { value: serverShape(["verify"], { admins: false }) };
    const { gh, calls } = fakeGh(state);
    assert.equal(protect({ gh, out: () => {}, err: () => {}, config: cfg() }), 0);
    assert.equal(JSON.parse(calls.find((c) => c.args.includes("PUT")).input).enforce_admins, true);
  });

  test("Given protectedBase release/1.0·requireCi false When 실행 Then 그 브랜치에 걸고 필수 체크는 null이다", () => {
    const { gh, calls } = fakeGh({});
    protect({ gh, out: () => {}, err: () => {}, config: cfg({ protectedBase: "release/1.0", requireCi: false }) });
    const put = calls.find((c) => c.args.includes("PUT"));
    assert.equal(put.args[3], "repos/{owner}/{repo}/branches/release%2F1.0/protection");
    assert.equal(JSON.parse(put.input).required_status_checks, null);
  });

  test("Given human false(AI 세션 또는 비TTY) When 실행 Then gh를 부르지 않고 1(실패 경로)", () => {
    const { gh, calls } = fakeGh({});
    const x = io();
    assert.equal(protect({ gh, out: x.o, err: x.e, config: cfg(), human: false }), 1);
    assert.equal(calls.length, 0);
    assert.match(x.err[0], /사람용 명령/);
  });

  test("Given 보호 조회가 403(플랜·권한) When 실행 Then PUT하지 않고 Pro 안내와 1(실패 경로)", () => {
    const { gh, calls } = fakeGh({ error: "gh: Upgrade to GitHub Pro or make this repository public to enable this feature. (HTTP 403)" });
    const x = io();
    assert.equal(protect({ gh, out: x.o, err: x.e, config: cfg() }), 1);
    assert.equal(calls.some((c) => c.args.includes("PUT")), false);
    assert.match(x.err.join("\n"), /GitHub Pro 이상/);
  });

  test("Given CLAUDECODE=1 When CLI로 실행 Then exit 1이고 gh를 한 번도 부르지 않는다(실패 경로)", () => {
    const bin = mkdtempSync(join(tmpdir(), "hp-bin-"));
    const log = join(bin, "gh.log");
    writeFileSync(join(bin, "gh"), `#!/bin/sh\necho "$@" >> "${log}"\necho '{}'\n`);
    chmodSync(join(bin, "gh"), 0o755);
    const r = spawnSync("node", [join(HERE, "protect.mjs")], { encoding: "utf8", cwd: bin, env: { ...process.env, PATH: `${bin}:${process.env.PATH}`, CLAUDECODE: "1" } });
    assert.equal(r.status, 1);
    assert.match(r.stderr, /사람용 명령/);
    assert.equal(existsSync(log), false);
  });

  test("Given desired와 서버 응답 When current로 줄임 Then 같은 모양이 된다(contexts 등 다른 칸은 버린다)", () => {
    const want = desired(cfg());
    assert.deepEqual(current(serverOf(want)), want);
  });
});

describe("harness:doctor", () => {
  // 템플릿 settings.json을 쓴 git 레포
  function target({ settings = true } = {}) {
    const d = mkdtempSync(join(tmpdir(), "hd-"));
    spawnSync("git", ["-C", d, "init", "-q", "-b", "main"]);
    mkdirSync(join(d, ".claude"));
    if (settings) cpSync(join(HERE, "..", "settings.json"), join(d, ".claude", "settings.json"));
    return d;
  }
  // GET …/branches/<base>가 돌려주는 모양(읽기 권한이면 보인다)
  const protectedGh = (checks, admins = true, app_id = ACTIONS_APP_ID) => () =>
    JSON.stringify({
      name: "main",
      protected: true,
      protection: {
        enabled: true,
        required_status_checks: { enforcement_level: admins ? "everyone" : "non_admins", contexts: checks, checks: checks.map((context) => ({ context, app_id })) },
      },
    });
  const warn = (r) => r.filter((x) => !x.ok).map((x) => x.msg);

  test("Given 훅이 연결되고 base가 보호됐고 판정 기록이 있는 레포 When 점검 Then 경고가 없다", () => {
    const d = target();
    mkdirSync(join(d, ".git", "harness-verdicts"));
    writeFileSync(join(d, ".git", "harness-verdicts", "reviewer-abc.json"), "{}");
    const r = diagnose({ dir: d, gh: protectedGh(["verify"]), config: cfg(), node: "22.3.0" });
    assert.deepEqual(warn(r), []);
    assert.equal(r.length, 4);
  });

  test("Given 막 설치한 레포(판정 기록 없음, 보호 없음) When 점검 Then 그 둘만 경고한다", () => {
    const gh = () => JSON.stringify({ name: "main", protected: false, protection: { enabled: false, required_status_checks: { enforcement_level: "off", contexts: [], checks: [] } } });
    const w = warn(diagnose({ dir: target(), gh, config: cfg(), node: "24.0.0" }));
    assert.equal(w.length, 2);
    assert.match(w[0], /판정 기록이 아직 없다/);
    assert.match(w[1], /main에 브랜치 보호가 없거나 확인하지 못했다/);
  });

  test("Given 보호는 있지만 필수 체크에 review가 빠지고 관리자에게 적용되지 않음 When 점검 Then 둘 다 경고한다(실패 경로)", () => {
    const w = warn(diagnose({ dir: target(), gh: protectedGh(["verify"], false), config: cfg({ requiredChecks: ["verify", "review"] }), node: "22.0.0" }));
    assert.ok(w.some((m) => /필수 체크가 빠졌다: review/.test(m)));
    assert.ok(w.some((m) => /관리자에게는 적용되지 않는다/.test(m)));
  });

  test("Given 필수 체크가 Actions 앱으로 고정되지 않은 보호(app_id null) When 점검 Then 커밋 status로 채울 수 있다고 경고한다(실패 경로)", () => {
    const w = warn(diagnose({ dir: target(), gh: protectedGh(["verify"], true, null), config: cfg(), node: "22.0.0" }));
    assert.ok(w.some((m) => /GitHub Actions 앱으로 고정되지 않았다: verify/.test(m)), w.join(" / "));
  });

  test("Given gh 조회가 실패 When 점검 Then 보호를 확인하지 못했다고 경고한다(실패 경로)", () => {
    const gh = () => {
      throw new Error("gh: HTTP 401");
    };
    assert.ok(warn(diagnose({ dir: target(), gh, config: cfg(), node: "22.0.0" })).some((m) => /확인하지 못했다/.test(m)));
  });

  test("Given record-verdict 배선이 빠진 settings.json When 점검 Then 빠진 훅을 이름으로 경고한다(실패 경로)", () => {
    const d = target();
    const s = JSON.parse(readFileSync(join(d, ".claude", "settings.json"), "utf8"));
    delete s.hooks.SubagentStop;
    writeFileSync(join(d, ".claude", "settings.json"), JSON.stringify(s));
    const w = warn(diagnose({ dir: d, gh: null, config: cfg(), node: "22.0.0" }));
    assert.ok(w.some((m) => /훅이 빠졌다: SubagentStop record-verdict\.mjs\./.test(m)), w.join(" / "));
  });

  test("Given settings.json이 없음·Node 20 When 점검 Then 훅 다섯 개와 Node를 경고한다(실패 경로)", () => {
    const w = warn(diagnose({ dir: target({ settings: false }), gh: null, config: cfg(), node: "20.11.0" }));
    assert.ok(w.some((m) => /^Node 20\.11\.0/.test(m)));
    assert.ok(w.some((m) => /PreToolUse merge-gate\.mjs, PreToolUse protect-paths\.mjs, PreToolUse secret-scan\.mjs, PreToolUse record-verdict\.mjs, SubagentStop record-verdict\.mjs/.test(m)));
  });

  test("Given review-layer를 켰는데 review.yml이 없음 When 점검 Then 경고하고, 있으면 경고하지 않는다", () => {
    const d = target();
    const c = cfg({ modules: { ...DEFAULTS.modules, reviewLayer: true } });
    assert.ok(warn(diagnose({ dir: d, gh: null, config: c, node: "22.0.0" })).some((m) => /review\.yml이 없다/.test(m)));
    mkdirSync(join(d, ".github", "workflows"), { recursive: true });
    writeFileSync(join(d, ".github", "workflows", "review.yml"), "name: review\n");
    assert.ok(!warn(diagnose({ dir: d, gh: null, config: c, node: "22.0.0" })).some((m) => /review\.yml/.test(m)));
  });

  test("Given gh 없이(--no-remote) When CLI 실행 Then exit 0이고 ✓·⚠ 줄을 내며 보호는 묻지 않는다", () => {
    const d = target();
    const r = spawnSync("node", [join(HERE, "doctor.mjs"), "--no-remote"], { encoding: "utf8", cwd: d });
    assert.equal(r.status, 0);
    assert.match(r.stdout, /✓ \.claude\/settings\.json 훅 연결/);
    assert.match(r.stdout, /⚠ 판정 기록이 아직 없다/);
    assert.doesNotMatch(r.stdout, /브랜치 보호/);
  });
});

// 사람용: `npm run harness:protect`. protectedBase에 GitHub 브랜치 보호를 건다. 머지를 막는 경계는 이 서버 설정이고,
// merge-gate 같은 로컬 훅은 그 앞의 빠른 피드백이다. 비공개 레포는 GitHub Pro 이상이어야 한다.
// 거는 것: PR 필수(승인 0명) · 필수 체크 = requiredChecks(GitHub Actions 앱의 check run으로 고정, base와 최신 상태여야 함)
//          · 관리자에게도 적용 · force push 금지 · 브랜치 삭제 금지.
// 필수 체크를 Actions 앱으로 고정하는 이유: 고정하지 않으면 쓰기 권한 토큰으로 같은 이름의 커밋 status를 올려 충족할 수 있다.
// 지금 설정을 읽어 같으면 아무것도 하지 않는다(여러 번 돌려도 같다). AI 세션·비터미널에서는 실행을 거부한다(pr:merge와 같은 조건).
// 설정은 작업 트리의 harness.config.json을 쓴다(사람이 실행하므로). requireCi가 false면 필수 체크는 걸지 않는다.
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { realpathSync } from "node:fs";
import { loadConfig, baseDir, isHuman } from "./config.mjs";

export const ACTIONS_APP_ID = 15368; // GitHub Actions 앱(github-actions)

export function desired(config) {
  const checks = config.requireCi === false ? [] : (config.requiredChecks ?? []);
  return {
    required_status_checks: checks.length
      ? { strict: true, checks: checks.map((context) => ({ context, app_id: ACTIONS_APP_ID })) }
      : null,
    enforce_admins: true,
    required_pull_request_reviews: { required_approving_review_count: 0 },
    restrictions: null,
    allow_force_pushes: false,
    allow_deletions: false,
  };
}

// GET …/protection 응답을 desired와 같은 모양으로 줄인다(비교용).
export function current(p) {
  const rsc = p.required_status_checks;
  return {
    required_status_checks: rsc
      ? {
          strict: rsc.strict === true,
          checks: (rsc.checks ?? []).map(({ context, app_id }) => ({ context, app_id })),
        }
      : null,
    enforce_admins: p.enforce_admins?.enabled === true,
    required_pull_request_reviews: p.required_pull_request_reviews
      ? { required_approving_review_count: p.required_pull_request_reviews.required_approving_review_count ?? 0 }
      : null,
    restrictions: p.restrictions ?? null,
    allow_force_pushes: p.allow_force_pushes?.enabled === true,
    allow_deletions: p.allow_deletions?.enabled === true,
  };
}

const sortChecks = (d) =>
  JSON.stringify({
    ...d,
    required_status_checks: d.required_status_checks && {
      ...d.required_status_checks,
      checks: [...d.required_status_checks.checks].sort((a, b) => a.context.localeCompare(b.context)),
    },
  });

export function run({ gh, out = console.log, err = console.error, config, human = true }) {
  if (!human) {
    err("[harness:protect] 사람용 명령이에요. AI 세션(CLAUDECODE)이나 터미널이 아닌 곳에서는 실행하지 않아요. 터미널에서 직접 실행하세요");
    return 1;
  }
  const branch = config.protectedBase;
  const path = `repos/{owner}/{repo}/branches/${encodeURIComponent(branch)}/protection`;
  const want = desired(config);
  out(`[harness:protect] ${branch}에 걸 보호:`);
  out(`- PR 필수(승인 ${want.required_pull_request_reviews.required_approving_review_count}명)`);
  out(
    want.required_status_checks
      ? `- 필수 체크(GitHub Actions 앱, base와 최신): ${want.required_status_checks.checks.map((c) => c.context).join(", ")}`
      : "- 필수 체크 없음(requireCi false 또는 requiredChecks 비어 있음)",
  );
  out("- 관리자에게도 적용 · force push 금지 · 브랜치 삭제 금지");
  let have = null;
  try {
    have = current(JSON.parse(gh(["api", path])));
  } catch (e) {
    if (!/404|Not Found|not protected/i.test(String(e.message))) {
      err(`[harness:protect] 지금 보호 설정을 읽지 못했어요: ${String(e.message).split("\n").filter(Boolean).at(-1)}`);
      err("비공개 레포의 브랜치 보호는 GitHub Pro 이상에서만 돼요. 레포 관리자 권한도 필요해요");
      return 1;
    }
  }
  if (have && sortChecks(have) === sortChecks(want)) {
    out("[harness:protect] 이미 같은 설정이에요. 바꾸지 않았어요");
    return 0;
  }
  try {
    gh(["api", "-X", "PUT", path, "--input", "-"], JSON.stringify(want));
  } catch (e) {
    err(`[harness:protect] 적용 실패: ${String(e.message).split("\n").filter(Boolean).at(-1)}`);
    return 1;
  }
  out(`[harness:protect] ${branch} 보호를 ${have ? "고쳤어요" : "켰어요"}. 확인: harness:doctor`);
  return 0;
}

const isMain = () => {
  try {
    return (
      import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href
    );
  } catch {
    return false;
  }
};

if (isMain()) {
  const dir = baseDir({ cwd: process.cwd() });
  const gh = (args, input) =>
    execFileSync("gh", args, { encoding: "utf8", cwd: dir, input, stdio: ["pipe", "pipe", "pipe"] });
  process.exit(run({ gh, config: loadConfig(dir), human: isHuman() }));
}

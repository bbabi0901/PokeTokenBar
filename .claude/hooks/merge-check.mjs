// 머지 조건 검사(순수 함수). merge-gate(AI 경로)와 pr-merge(사람 경로)가 같이 쓴다.
// 조건: 필수 CI 체크 SUCCESS · reviewer/qa 판정이 pass이고 blocking 0 · 판정의 reviewed sha = PR head · qa unverified 0 · base 규칙.
// 이 검사는 로컬에서 도는 빠른 피드백이다. 경계는 GitHub 브랜치 보호(harness:protect)다. base가 보호되지 않았으면 notes에 알린다.
// - 판정은 PR 본문이 아니라 서브에이전트 종료 훅이 남긴 기록(record-verdict.mjs)에서 읽는다(verdict.source "record").
//   본문 블록은 사람이 읽는 표시일 뿐이다. `record(role, headSha)`는 그 head의 판정 원문 또는 null.
// - 설정은 PR base 브랜치의 `.claude/harness.config.json`을 쓴다(작업 트리 설정을 고쳐 조건을 푸는 것을 막는다).
//   base에 파일이 없을 때만 넘겨받은 config(작업 트리)를 쓰되, requireCi·verdict.source는 기본값으로 되돌린다
//   (작업 트리 파일로 CI 요구를 끄거나 판정 출처를 PR 본문으로 바꾸지 못하게).
// - humanOnly: 사람만 머지할 수 있는 변경(humanOnlyPaths·review-layer risk.high·package.json scripts). failures와 따로 돌려준다.
//   AI 경로(merge-gate)는 막고, 사람 경로(pr-merge)는 알리기만 한다.
// gh는 주입받는 동기 함수 `(args) => stdout`이고 실패하면 throw한다. checkPr도 그대로 throw한다(호출자가 차단 처리).
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { loadConfig, mergeConfig, globRe, projectDir, DEFAULTS } from "./config.mjs";

const CI_OK = new Set(["SUCCESS", "NEUTRAL", "SKIPPED"]);

// 본문에서 `label` 줄로 시작하는 판정 블록을 찾아 이어지는 줄의 필드를 읽는다(다음 판정 머리말이나 펜스에서 멈춤).
export function parseVerdict(body, label, labels) {
  const lines = String(body ?? "").split("\n");
  const head = (l) => labels.find((x) => l.trim().startsWith(x));
  const i = lines.findIndex((l) => head(l) === label);
  if (i < 0) return null;
  const v = {
    verdict: lines[i].trim().slice(label.length).trim().split(/\s/)[0],
  };
  for (const l of lines.slice(i + 1)) {
    const t = l.trim();
    if (head(l) || t.startsWith("```")) break;
    const m = t.match(/^(blocking|reviewed|unverified):\s*(\S+)/);
    // 숫자 칸은 정수만 받는다(`2개`·목록·빈 값은 NaN → 통과하지 못한다).
    if (m && !(m[1] in v))
      v[m[1]] =
        m[1] === "reviewed" ? m[2] : /^\d+$/.test(m[2]) ? Number(m[2]) : NaN;
  }
  return v;
}

const shaMatch = (reviewed, head) =>
  typeof reviewed === "string" &&
  reviewed.length >= 7 &&
  String(head).startsWith(reviewed);

// `ref` 시점의 레포 파일 내용. 없으면(404) null, 그 밖의 gh 실패는 throw.
function fileAt(gh, path, ref) {
  try {
    return gh([
      "api",
      "-H",
      "Accept: application/vnd.github.raw+json",
      `repos/{owner}/{repo}/contents/${path}?ref=${encodeURIComponent(ref)}`,
    ]);
  } catch (e) {
    if (/404|Not Found/i.test(String(e.message))) return null;
    throw e;
  }
}

const scriptsOf = (text) =>
  JSON.stringify(Object.entries(JSON.parse(text ?? "{}").scripts ?? {}).sort());

export function checkPr({
  gh,
  number,
  config = loadConfig(),
  record = () => null,
  dir = projectDir(),
}) {
  const pr = JSON.parse(
    gh([
      "pr",
      "view",
      ...(number ? [String(number)] : []),
      "--json",
      "number,title,body,headRefOid,statusCheckRollup,baseRefName,headRefName,milestone",
    ]),
  );
  const files = gh([
    "api",
    "--paginate",
    `repos/{owner}/{repo}/pulls/${pr.number}/files`,
    "--jq",
    ".[].filename",
  ])
    .split("\n")
    .filter(Boolean);
  const baseCfg = fileAt(gh, ".claude/harness.config.json", pr.baseRefName);
  if (baseCfg !== null) config = mergeConfig(JSON.parse(baseCfg));
  else
    config = {
      ...config,
      requireCi: DEFAULTS.requireCi,
      verdict: { ...config.verdict, source: DEFAULTS.verdict.source },
    };
  const failures = [];
  const hit = (globs, f) => (globs ?? []).find((g) => globRe(g).test(f));

  const notes = [];
  // 보호 여부는 브랜치 조회의 protected로 본다(…/protection은 관리자만 읽을 수 있다). 아니거나 조회가 실패하면 알리기만 한다.
  let guarded = false;
  try {
    guarded =
      gh(["api", `repos/{owner}/{repo}/branches/${encodeURIComponent(pr.baseRefName)}`, "--jq", ".protected"]).trim() === "true";
  } catch {
    // 아래에서 알린다.
  }
  if (!guarded)
    notes.push(
      `base ${pr.baseRefName}에 브랜치 보호가 없거나 확인하지 못했다. 이 검사는 로컬 훅일 뿐이라 웹 UI·다른 도구의 머지는 막지 못한다(사람이 harness:protect)`,
    );
  if (config.requireCi === false) {
    notes.push("CI 미요구(requireCi: false) — CI 검사를 건너뜀");
  } else {
    const checks = pr.statusCheckRollup ?? [];
    const result = (c) => c.conclusion || c.state || c.status;
    if (!checks.length) failures.push("CI 결과 없음");
    for (const c of checks) {
      if (!CI_OK.has(result(c)))
        failures.push(`CI 미통과: ${c.name ?? c.context}=${result(c)}`);
    }
    // 이름으로 지정한 체크는 있어야 하고 SUCCESS여야 한다(미리보기 배포 하나의 성공·전부 SKIPPED로는 안 된다).
    // check run만 센다. 커밋 status(StatusContext)는 쓰기 권한 토큰으로 누구나 같은 이름으로 올릴 수 있다.
    for (const name of checks.length ? (config.requiredChecks ?? []) : []) {
      const mine = checks.filter((c) => c.__typename === "CheckRun" && c.name === name);
      if (!mine.length) failures.push(`필수 체크 없음: ${name}`);
      for (const c of mine)
        if (CI_OK.has(result(c)) && result(c) !== "SUCCESS")
          failures.push(`필수 체크 미통과: ${name}=${result(c)}`);
    }
  }

  const { reviewer, qa, unverifiedLabel } = config.verdict;
  const fromBody = config.verdict.source === "body";
  const docsOnly = files.every((f) => hit(config.qaSkipPaths, f));
  const head7 = String(pr.headRefOid).slice(0, 7);
  const labels = [reviewer, qa].sort((a, b) => b.length - a.length); // 긴 머리말 먼저(qa-verdict: ⊃ verdict:)
  for (const [role, label] of [
    ["reviewer", reviewer],
    ["qa", qa],
  ]) {
    const text = fromBody ? pr.body : record(role, pr.headRefOid);
    const v = text == null ? null : parseVerdict(text, label, labels);
    if (!v) {
      if (role === "qa" && docsOnly)
        notes.push("qa 생략: 바뀐 파일이 전부 qaSkipPaths(문서·비코드)");
      else
        failures.push(
          fromBody
            ? `${role} 판정 블록 없음`
            : `${role} 판정 기록 없음: head ${head7}에서 ${role} 서브에이전트가 낸 판정이 없다(커밋이 더 붙었으면 다시 판정)`,
        );
      continue;
    }
    const skipped = role === "qa" && v.verdict === "skipped";
    if (skipped && !docsOnly)
      failures.push(
        "qa skipped는 바뀐 파일이 전부 qaSkipPaths일 때만 받는다. 코드가 바뀌었다",
      );
    else if (v.verdict !== "pass" && !skipped)
      failures.push(`${role} 판정이 pass가 아니다(${v.verdict || "없음"})`);
    if (v.blocking !== 0)
      failures.push(`${role} blocking ${v.blocking ?? "?"}건 남음`);
    // 기록은 HEAD로 찾지만 리뷰어가 본 커밋은 블록의 reviewed다. 둘 다 PR head여야 한다.
    if (!shaMatch(v.reviewed, pr.headRefOid))
      failures.push(
        `${role} 판정 sha(${v.reviewed ?? "없음"}) ≠ PR head(${head7})`,
      );
    if (role === "qa" && v.unverified > 0)
      failures.push(
        `${unverifiedLabel} 항목 ${v.unverified}개 — 사람이 확인하고 직접 머지`,
      );
    else if (role === "qa" && v.unverified !== 0)
      failures.push(`${unverifiedLabel} 값이 없거나 정수가 아니다(0이어야 한다)`);
  }

  // 위험 등급은 작성자가 아니라 변경이 정한다. 아래에 닿은 PR은 사람만 머지한다.
  const humanOnly = [];
  const humanGlobs = [...(config.humanOnlyPaths ?? [])];
  if (config.modules?.reviewLayer) {
    try {
      const raw =
        fileAt(gh, ".review/config.json", pr.baseRefName) ??
        readFileSync(join(dir, ".review", "config.json"), "utf8");
      humanGlobs.push(...(JSON.parse(raw).risk?.high ?? []));
    } catch (e) {
      if (e.code !== "ENOENT")
        humanOnly.push(".review/config.json의 risk.high를 읽지 못했다");
    }
  }
  for (const f of files) {
    const g = hit(humanGlobs, f);
    if (g) humanOnly.push(`${f} — 사람 전용 경로(${g})`);
  }
  // 검사가 실제로 돌리는 명령은 package.json scripts에 있다. base와 head를 비교한다.
  for (const f of files.filter((x) => /(^|\/)package\.json$/.test(x)))
    if (
      scriptsOf(fileAt(gh, f, pr.baseRefName)) !==
      scriptsOf(fileAt(gh, f, pr.headRefOid))
    )
      humanOnly.push(`${f} — scripts 변경`);

  const base = pr.baseRefName;
  const milestone = pr.milestone?.title;
  if (config.modules?.releaseBranch) {
    const re = new RegExp(config.releaseBranch.pattern);
    const rel = base.match(re) ?? String(pr.headRefName).match(re);
    if (base !== config.protectedBase && !re.test(base))
      failures.push(
        `base ${base}는 ${config.protectedBase} 또는 릴리스 브랜치여야 한다`,
      );
    if (rel && milestone !== rel[1])
      failures.push(
        `마일스톤(${milestone ?? "없음"})이 릴리스 ${rel[1]}와 다르다`,
      );
    const hot = (config.releaseBranch.hotfixPaths ?? []).map(
      (p) => new RegExp(p),
    );
    if (
      !rel &&
      base === config.protectedBase &&
      files.some((f) => hot.some((r) => r.test(f)))
    )
      if (!/^\d+\.\d+\.x$/.test(milestone ?? ""))
        failures.push(
          `${config.protectedBase}로 가는 제품 경로 변경은 핫픽스 마일스톤(<major>.<minor>.x)이어야 한다`,
        );
  } else if (base !== config.protectedBase) {
    failures.push(`base ${base} ≠ ${config.protectedBase}`);
  }

  return {
    number: pr.number,
    title: pr.title,
    headRefOid: pr.headRefOid,
    files,
    failures,
    humanOnly,
    notes,
  };
}

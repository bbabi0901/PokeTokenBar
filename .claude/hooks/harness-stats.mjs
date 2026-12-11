// 재작업 지표 집계: `npm run harness:stats -- [--label L] [--after YYYY-MM-DD | --before YYYY-MM-DD]`.
// 입력은 이슈 코멘트의 상태 블록(언어 태그 `harness` 펜스 안 JSON 한 줄). 블록의 issue가 이슈 번호와 같을 때만 상태로 인정한다
// (문서에 예시로 붙인 블록을 세지 않기 위해. issue 키가 없는 블록도 세지 않는다). 가장 나중 정상 블록이 현재 상태다.
// 깨진 블록(JSON 오류·null·비객체)이 하나라도 있으면 그 이슈는 「형식 오류」에 올리고, 정상 블록이 있으면 정식 집계에도 넣는다.
// 블록이 없는 옛 이슈는 코멘트의 `round: K`·`round K` 최댓값으로 「추정」 집계한다.
// tokens(이슈의 서브에이전트 토큰 합)가 있는 이슈는 재작업 없음/있음으로 나눠 평균을 낸다.
// ponytail: 메인 세션이 적는 값이고 메인 세션 자신의 토큰은 빠진다. 정확한 비용이 필요해지면 SubagentStop 훅이 트랜스크립트의 usage를 직접 적게 바꾼다.
// 출력: 재작업률·최대 회차 분포·senior-dev 투입률과 투입 뒤 결과(해결·멈춤·미정)·blocked_test 비율·평균 회차 + blocking 출처(reviewer/qa/ci)·3a 재위임 수·리드타임.
// 머지 표(PR 기준, 전체 기간. --label·기준일과 무관): 우회 머지 수·되돌림 비율·판정 통과→머지 시간.
// 사람이 쓴 시간을 재고, 되돌림과 우회를 안전망 지표로 본다.
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { realpathSync } from "node:fs";

const LIMIT = 500;
const BLOCK = /```harness[^\S\n]*\n([\s\S]*?)```/g;
const ROUND = /\bround:?\s*(\d+)/gi;
const isObj = (x) => x !== null && typeof x === "object" && !Array.isArray(x);

export function aggregate(issues) {
  const formal = {
    count: 0,
    rework: 0,
    seniorDev: 0,
    seniorResolved: 0,
    seniorStuck: 0,
    blockedTest: 0,
    roundDist: {},
    rounds: 0,
    blockingBy: { reviewer: 0, qa: 0, ci: 0 },
    redelegations: 0,
    leadHours: [],
    tokens: { clean: [], rework: [] },
    lanes: {},
    laneSwitched: 0,
  };
  const estimated = { count: 0, roundDist: {} };
  const formatErrors = [];
  for (const issue of issues) {
    const good = [];
    let bad = false;
    for (const c of issue.comments ?? []) {
      for (const m of String(c.body ?? "").matchAll(BLOCK)) {
        let v;
        try {
          v = JSON.parse(m[1]);
        } catch {
          bad = true;
          continue;
        }
        if (!isObj(v)) {
          bad = true;
          continue;
        }
        if (v.issue !== issue.number) continue; // issue 키가 없거나 다른 이슈면 상태가 아니다(예시 블록)
        good.push({ ...v, at: c.createdAt });
      }
    }
    if (bad) formatErrors.push(issue.number);
    if (good.length) {
      const last = good.at(-1);
      const round = Number(last.round) || 0;
      formal.count++;
      formal.rounds += round;
      formal.roundDist[round] = (formal.roundDist[round] ?? 0) + 1;
      if (round >= 1) formal.rework++;
      if (Number.isFinite(last.tokens) && last.tokens > 0)
        formal.tokens[round >= 1 ? "rework" : "clean"].push(last.tokens);
      // 경로(lane)별 건수·재작업·토큰. 이슈의 경로는 lane을 적은 가장 나중 블록의 값이다(나중 블록이 키를 빠뜨려도 경로가 바뀐 것은 아니다).
      // 어느 블록에도 없으면 「미기록」. direct로 시작해 바뀐 이슈는 따로 센다(direct 기준이 느슨하다는 신호).
      const lane = good.findLast((b) => typeof b.lane === "string")?.lane ?? "미기록";
      const L = (formal.lanes[lane] ??= { count: 0, rework: 0, tokens: [] });
      L.count++;
      if (round >= 1) L.rework++;
      if (Number.isFinite(last.tokens) && last.tokens > 0) L.tokens.push(last.tokens);
      if (lane !== "direct" && good.some((b) => b.lane === "direct")) formal.laneSwitched++;
      if (last.senior_dev === true) {
        formal.seniorDev++;
        // 투입 뒤 결과는 첫 senior_dev 블록(넘길 때 남긴 것. 앞 회차의 block 판정이 실려 있다) 뒤의 블록으로만 본다.
        // 뒤 블록이 없거나 판정 전이면 미정(투입 − 해결 − 멈춤). reviewer만 통과하고 qa가 아직이면 판정 전이다.
        const after = good.slice(good.findIndex((b) => b.senior_dev === true) + 1).at(-1);
        if (after?.reviewer?.verdict === "block" || after?.qa?.verdict === "block" || after?.ci === "fail")
          formal.seniorStuck++;
        else if (after?.reviewer?.verdict === "pass" && ["pass", "skipped"].includes(after?.qa?.verdict))
          formal.seniorResolved++;
      }
      if (Number(last.blocked_test) > 0) formal.blockedTest++;
      for (const b of good) {
        if (b.reviewer?.verdict === "block") formal.blockingBy.reviewer++;
        if (b.qa?.verdict === "block") formal.blockingBy.qa++;
        if (b.ci === "fail") formal.blockingBy.ci++;
      }
      const scen = new Set(good.map((b) => b.scenario).filter(Boolean));
      formal.redelegations += Math.max(0, scen.size - 1);
      const t0 = Date.parse(good[0].at);
      const t1 = Date.parse(last.at);
      if (Number.isFinite(t0) && Number.isFinite(t1))
        formal.leadHours.push((t1 - t0) / 3_600_000);
      continue;
    }
    if (bad) continue; // 블록은 있었지만 전부 깨짐 — 추정으로 돌리지 않는다
    const rounds = (issue.comments ?? []).flatMap((c) =>
      [...String(c.body ?? "").matchAll(ROUND)].map((m) => Number(m[1])),
    );
    if (rounds.length) {
      const r = Math.max(...rounds);
      estimated.count++;
      estimated.roundDist[r] = (estimated.roundDist[r] ?? 0) + 1;
    }
  }
  return { formal, estimated, formatErrors };
}

// 머지 지표. prs: gh pr list --json number,title,body,mergedAt,comments
// - overrides: `pr:merge --override` 코멘트 수(pr-merge.mjs가 남긴다).
// - reverts/merged: 머지된 PR 가운데 제목이 revert로 시작하는 것(GitHub의 `Revert "…"`, `revert: …`).
// - waitHours: PR 본문의 `Closes #N` 이슈에서 가장 나중 통과 상태 블록(reviewer pass, qa block 아님) 시각 → mergedAt.
export function mergeStats(prs, issues) {
  const passAt = new Map();
  for (const issue of issues)
    for (const c of issue.comments ?? [])
      for (const m of String(c.body ?? "").matchAll(BLOCK)) {
        let v;
        try {
          v = JSON.parse(m[1]);
        } catch {
          continue;
        }
        if (isObj(v) && v.issue === issue.number && v.reviewer?.verdict === "pass" && v.qa?.verdict !== "block")
          passAt.set(issue.number, c.createdAt);
      }
  const merged = prs.filter((p) => p.mergedAt);
  const waitHours = [];
  for (const p of merged) {
    const n = String(p.body ?? "").match(/\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)\s+#(\d+)/i);
    const h = (Date.parse(p.mergedAt) - Date.parse(passAt.get(Number(n?.[1])))) / 3_600_000;
    if (h >= 0) waitHours.push(h);
  }
  return {
    overrides: prs.flatMap((p) => p.comments ?? []).filter((c) => String(c.body ?? "").startsWith("pr:merge --override:")).length,
    merged: merged.length,
    reverts: merged.filter((p) => /^revert\b/i.test(p.title ?? "")).length,
    waitHours,
  };
}

export function mergeTable(m) {
  const wait = m.waitHours.length
    ? `${(m.waitHours.reduce((a, b) => a + b, 0) / m.waitHours.length).toFixed(1)}시간 (PR ${m.waitHours.length}개)`
    : "-";
  return [
    "## 머지 (PR 기준, 전체 기간)",
    "| 지표 | 값 |",
    "| --- | --- |",
    `| 우회 머지(pr:merge --override) | ${m.overrides} |`,
    `| 되돌림(revert PR/머지된 PR) | ${pct(m.reverts, m.merged)} |`,
    `| 평균 판정 통과→머지 | ${wait} |`,
  ].join("\n");
}

// 'YYYY-MM-DD'는 KST 자정으로 본다.
export function toTime(s) {
  if (typeof s !== "string") return NaN;
  return Date.parse(/^\d{4}-\d{2}-\d{2}$/.test(s) ? `${s}T00:00:00+09:00` : s);
}

export function aggregateByPeriod(issues, cut) {
  const t = toTime(cut);
  return {
    before: aggregate(issues.filter((i) => Date.parse(i.createdAt) < t)),
    after: aggregate(issues.filter((i) => Date.parse(i.createdAt) >= t)),
  };
}

const pct = (n, d) => (d ? `${n}/${d} (${Math.round((n / d) * 100)}%)` : "-");
const dist = (o) =>
  Object.keys(o)
    .sort((a, b) => a - b)
    .map((k) => `${k}:${o[k]}`)
    .join(" ") || "-";

const avgK = (a) => (a.length ? `${Math.round(a.reduce((x, y) => x + y, 0) / a.length / 1000)}k (이슈 ${a.length}개)` : "-");

export function table(title, r) {
  const f = r.formal;
  const lead = f.leadHours.length
    ? `${(f.leadHours.reduce((a, b) => a + b, 0) / f.leadHours.length).toFixed(1)}시간`
    : "-";
  const lines = [
    `## ${title}`,
    "| 지표 | 값 |",
    "| --- | --- |",
    `| 정식 집계 이슈 | ${f.count} |`,
    `| 재작업률 | ${pct(f.rework, f.count)} |`,
    `| 최대 회차 분포 | ${dist(f.roundDist)} |`,
    `| senior-dev 투입률 | ${pct(f.seniorDev, f.count)} |`,
    `| senior-dev 투입 뒤 | 해결 ${f.seniorResolved} · 멈춤 ${f.seniorStuck} · 미정 ${f.seniorDev - f.seniorResolved - f.seniorStuck} |`,
    `| blocked_test 비율 | ${pct(f.blockedTest, f.count)} |`,
    `| 평균 회차 | ${f.count ? (f.rounds / f.count).toFixed(2) : "-"} |`,
    `| blocking 출처 | reviewer ${f.blockingBy.reviewer} · qa ${f.blockingBy.qa} · ci ${f.blockingBy.ci} |`,
    `| 3a 재위임 | ${f.redelegations} |`,
    `| 평균 서브에이전트 토큰/이슈 | 재작업 없음 ${avgK(f.tokens.clean)} · 재작업 있음 ${avgK(f.tokens.rework)} |`,
    `| 평균 리드타임(첫→마지막 블록) | ${lead} |`,
    `| 경로별 | ${Object.keys(f.lanes).sort().map((k) => `${k} ${f.lanes[k].count}건(재작업 ${f.lanes[k].rework}, 평균 ${avgK(f.lanes[k].tokens)})`).join(" · ") || "-"} |`,
    `| direct→standard 전환 | ${f.laneSwitched} |`,
    `| 추정(옛 코멘트) 이슈 | ${r.estimated.count} (회차 분포 ${dist(r.estimated.roundDist)}) |`,
  ];
  if (r.formatErrors.length)
    lines.push(
      "",
      `형식 오류 이슈: ${r.formatErrors.map((n) => `#${n}`).join(" ")}`,
    );
  return lines.join("\n");
}

export async function run(
  argv,
  { gh, out = console.log, err = console.error },
) {
  const opt = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (["--label", "--after", "--before"].includes(a))
      opt[a.slice(2)] = argv[++i];
    else {
      err(`harness-stats: 알 수 없는 플래그: ${a}`);
      return 1;
    }
  }
  if (opt.after !== undefined && opt.before !== undefined) {
    err(
      "harness-stats: --after와 --before는 함께 쓸 수 없다(같은 기준일로 이전/이후를 나눈다)",
    );
    return 1;
  }
  const cut = opt.after ?? opt.before;
  if (cut !== undefined && !Number.isFinite(toTime(cut))) {
    err(`harness-stats: 유효한 날짜가 아니다: ${cut}`);
    return 1;
  }
  let issues;
  let prs;
  try {
    prs = JSON.parse(
      await gh(["pr", "list", "--state", "all", "--limit", String(LIMIT), "--json", "number,title,body,mergedAt,comments"]),
    );
    const args = [
      "issue",
      "list",
      "--state",
      "all",
      "--limit",
      String(LIMIT),
      "--json",
      "number,createdAt,comments",
    ];
    if (opt.label) args.push("--label", opt.label);
    issues = JSON.parse(await gh(args));
  } catch (e) {
    err(`harness-stats: gh 조회 실패: ${String(e.message).split("\n")[0]}`);
    return 1;
  }
  if (issues.length >= LIMIT)
    err(`harness-stats: 이슈가 ${LIMIT}개 이상이라 잘렸을 수 있다`);
  if (cut === undefined) out(table("전체", aggregate(issues)));
  else {
    const p = aggregateByPeriod(issues, cut);
    out(
      `${table(`기준일(${cut}) 이전`, p.before)}\n\n${table(`기준일(${cut}) 이후`, p.after)}`,
    );
  }
  out(`\n${mergeTable(mergeStats(prs, issues))}`);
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
  // ponytail: gh issue list --json comments가 이슈당 댓글을 약 100개까지만 줄 수 있다(미확인). 댓글이 그보다 많은 이슈가 생기면 gh api --paginate로 바꾼다.
  const gh = (args) =>
    execFileSync("gh", args, {
      encoding: "utf8",
      maxBuffer: 256 * 1024 * 1024,
    });
  process.exit(await run(process.argv.slice(2), { gh }));
}

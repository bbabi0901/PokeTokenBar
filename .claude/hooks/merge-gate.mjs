// PreToolUse(Bash) 훅: AI 세션의 머지와 main 직접 push를 막는다.
// - 일반 머지 명령은 `merge` 바로 뒤 위치 인자(번호 또는 …/pull/N URL)만 PR 번호로 인정한다. 없거나 모호하면 차단.
// 경계는 GitHub 브랜치 보호다(harness:protect). 이 훅은 그 앞에서 빨리 알려 주는 장치이고, 보호가 없는 레포에서는 약한 대안이다.
// - 머지는 단독 명령 `gh pr merge <N> --match-head-commit <검사한 head sha>`일 때만 검사 후 통과시킨다.
//   sha가 없거나 검사한 head와 다르면 정확한 명령을 알려 주며 차단한다(검사와 머지 사이에 커밋이 붙어도 그 커밋은 머지되지 않는다).
//   다른 명령과 묶거나 `-R`·`GH_REPO=`로 다른 레포를 가리키면 차단.
// - push의 base는 작업 트리 설정만 믿지 않는다. 원격 기본 브랜치와 그 브랜치의 설정에 적힌 protectedBase도 base로 본다.
// - MCP 도구 이름에 merge_pull_request가 있으면 차단한다(settings.json이 그 matcher로 이 훅을 부른다).
// - 검사를 통과해도 사람 전용 변경(merge-check의 humanOnly)이 있으면 AI는 머지하지 못한다. 사람이 pr:merge로.
// - 분류하지 못했는데 명령 글자에 머지·우회 문구(SUSPECT)가 있으면 차단한다: 서브셸·`bash -lc`·`eval`·`timeout`·`sudo`·
//   `gh api …/merge(s)`·GraphQL mergePullRequest 등 형태를 하나씩 쫓지 않는다. 읽기 명령(git commit·grep 등)만 예외.
// - 사람용 `pr:merge`는 러너(npm/pnpm/yarn/npx/node/bun)로 실행될 때 무조건 차단(글자만 든 git commit -m·grep은 통과).
// - 사람만 하는 것: `git push --no-verify`, review-layer의 `review dismiss|ack`(review 스크립트·review.mjs 직접 실행 포함).
// - refspec 없는 push(`git push`, `git push origin HEAD`)는 현재 브랜치가 protectedBase면 직접 push로 본다. `--all`·`--mirror`도.
// - `glab mr merge`·`glab api …/merge`는 지원하지 않는 호스트의 머지로 차단(하네스는 GitHub + gh만 지원).
// - gh 실패·예외는 exit 2(차단). settings.json의 onFailure: block과 함께 fail-closed.
// - 실행 토큰은 basename으로 보고(절대 경로), env·command·exec·time·nice·nohup 감싸개와 sh|bash|zsh -c "…"를 벗겨 분류한다.
// 한계: 변수로 조립하거나 스크립트 파일에 숨기면 글자 검사로는 못 잡는다. 웹 UI 머지는 막지 못한다.
//       둘째 겹: pr-merge.mjs가 AI 세션(CLAUDECODE)·비TTY에서 스스로 거부하고, settings.json permissions.deny가 흔한 형태를 막는다.
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { realpathSync } from "node:fs";
import { checkPr } from "./merge-check.mjs";
import { readRecord } from "./record-verdict.mjs";
import { loadConfig, mergeConfig, baseDir, readStdin } from "./config.mjs";

const RUNNERS = new Set(["npm", "pnpm", "yarn", "npx", "node", "bun"]);
// 앞에 붙어도 실제 실행 대상은 뒤 토큰인 감싸개. 뒤의 옵션(-n 10 등)도 벗긴다.
const WRAPPERS = new Set(["env", "command", "exec", "time", "nice", "nohup"]);
const SHELLS = new Set(["sh", "bash", "zsh"]);
const ARG_FLAGS = new Set(["-n", "-u"]); // 값을 하나 더 받는 감싸개 옵션(nice -n, env -u)
const basename = (x) => x.split("/").pop();
const PUSH_ARG_FLAGS = new Set(["-o", "--push-option", "--repo", "--receive-pack", "--exec"]);
// git 하위 명령의 위치(`git -C dir push`의 push). `git stash push`의 push는 하위 명령이 아니다.
const GIT_ARG_FLAGS = new Set(["-C", "-c", "--git-dir", "--work-tree"]);
const gitSub = (t) => {
  let i = 1;
  while (i < t.length && t[i].startsWith("-")) i += GIT_ARG_FLAGS.has(t[i]) ? 2 : 1;
  return i;
};
// 머지·우회 문구가 들어 있어도 실행하지 않는 명령. 이 밖의 단위에 문구가 있으면 차단한다.
const SAFE_GIT = new Set(["commit", "add", "log", "diff", "show", "status", "grep", "blame", "stash", "restore", "rm", "mv"]);
const SAFE = new Set(["grep", "rg", "cd", "ls", "cat", "head", "tail", "wc"]);
const SUBST = /`|\$\(|[<>]\(/; // 명령 치환·프로세스 치환

// 명령 글자에 머지·우회 문구가 있는가(따옴표·역슬래시는 지우고 본다).
export function suspect(cmd, base = "main") {
  const raw = String(cmd).replace(/["'\\]/g, "");
  const b = base.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return (
    /\bpr(\s+-\S+(\s+[^-\s]\S*)?)*\s+merge\b|pulls\/\d+\/merge\b|repos\/\S+\/merges\b|mergePullRequest|enablePullRequestAutoMerge|pr:merge|pr-merge\.mjs|harness:protect|--no-verify|core\.hooksPath|harness-verdicts/i.test(
      raw,
    ) ||
    new RegExp(
      `\\bgit\\b[^;&|\\n]*\\bpush\\b[^;&|\\n]*(?<![\\w/.-])\\+?(\\S*:)?(refs/heads/)?${b}(?![\\w/.-])`,
    ).test(raw)
  );
}

// 명령을 실행 단위로 나눈다. 따옴표 안의 ; | && 는 나누지 않는다.
// 단위마다 앞의 `VAR=x` 대입과 감싸개(env·command·exec·time·nice·nohup)를 벗기고,
// 첫 토큰은 basename으로 바꾼다(/opt/homebrew/bin/gh → gh).
export function units(cmd) {
  const toks =
    String(cmd).match(
      /"[^"]*"|'[^']*'|\d*>&[\d-]+|&>>?|&&|\|\||[;|&\n]|[^\s;|&]+/g,
    ) ?? [];
  const out = [[]];
  for (const t of toks) {
    if (/^(&&|\|\||[;|&\n])$/.test(t)) out.push([]);
    else out.at(-1).push(t.replace(/^(["'])([\s\S]*)\1$/, "$2"));
  }
  return out
    .map((t) => {
      for (;;) {
        while (t.length && /^[A-Za-z_][A-Za-z0-9_]*=/.test(t[0])) t.shift();
        if (!t.length || !WRAPPERS.has(basename(t[0]))) break;
        t.shift();
        while (t.length && t[0].startsWith("-"))
          if (ARG_FLAGS.has(t.shift())) t.shift();
      }
      if (t.length) t[0] = basename(t[0]);
      return t;
    })
    .filter((t) => t.length);
}

// 판정: { kind: 'human' | 'no-verify' | 'review-human' | 'push-main' | 'merge-unknown' | 'unsupported-host' }
//       | { kind: 'merge', number } | null
// branch: 현재 브랜치를 돌려주는 함수. refspec 없는 push일 때만 부른다.
export function classify(cmd, base = "main", branch = () => null) {
  for (const t of units(cmd)) {
    // sh|bash|zsh -c "<문자열>" 은 안쪽 문자열을 다시 분류한다.
    if (SHELLS.has(t[0]) && t[1] === "-c" && t[2]) {
      const inner = classify(t[2], base, branch);
      if (inner) return inner;
      continue;
    }
    if (
      RUNNERS.has(t[0]) &&
      t.some((x) => x === "pr:merge" || x === "harness:protect" || /(^|\/)(pr-merge|protect)\.mjs$/.test(x))
    )
      return { kind: "human" };
    if (
      (t[0] === "review" ||
        (RUNNERS.has(t[0]) &&
          t.some(
            (x) => x === "review" || /(^|\/)review-layer\/bin\/review\.mjs$/.test(x),
          ))) &&
      t.some((x) => x === "dismiss" || x === "ack")
    )
      return { kind: "review-human" };
    // git 훅 폴더를 바꾸면 pre-push가 돌지 않는다. --no-verify와 같은 우회다(`-c core.hooksPath=`·`git config core.hooksPath`).
    if (t[0] === "git" && t.some((x) => /^core\.hookspath(=\S*)?$/i.test(x)))
      return { kind: "no-verify" };
    if (t[0] === "git" && t[gitSub(t)] === "push") {
      const args = t.slice(gitSub(t) + 1);
      if (args.includes("--no-verify")) return { kind: "no-verify" };
      const ref = new RegExp(
        `^(\\+?${base}|[^:]*:(refs/heads/)?${base}|refs/heads/${base})$`,
      );
      if (args.some((x) => ref.test(x) || x === "--all" || x === "--mirror"))
        return { kind: "push-main" };
      const pos = args.filter(
        (x, i) => !x.startsWith("-") && !PUSH_ARG_FLAGS.has(args[i - 1]),
      );
      // `:`(이름이 같은 브랜치 전부)와 `*`가 든 refspec은 base까지 닿을 수 있다(태그만 가리키는 것은 제외).
      if (pos.slice(1).some((x) => /^\+?:$/.test(x) || (x.includes("*") && !/^\+?refs\/tags\//.test(x))))
        return { kind: "push-main" };
      // refspec 없음(또는 HEAD·@뿐)이면 현재 브랜치가 올라간다.
      if (pos.slice(1).every((x) => /^\+?(HEAD|@)$/.test(x)) && branch() === base)
        return { kind: "push-main" };
    }
    if (
      t[0] === "glab" &&
      ((t[1] === "mr" && t[2] === "merge") ||
        (t[1] === "api" &&
          t.some((x) => /merge_requests\/[^/]+\/merge\b/.test(x))))
    )
      return { kind: "unsupported-host" };
    if (t[0] === "gh" && t[1] === "pr" && t[2] === "merge") {
      const arg = t[3] ?? "";
      const n = arg.match(/^#?(\d+)$/) ?? arg.match(/\/pull\/(\d+)\/?$/);
      // -R/--repo면 검사하는 레포와 머지되는 레포가 달라진다(-Ro/r처럼 붙여 쓴 형태 포함).
      if (!n || t.some((x) => /^(-R|--repo)/.test(x))) return { kind: "merge-unknown" };
      const i = t.findIndex((x) => /^--match-head-commit(=|$)/.test(x));
      const pin = i < 0 ? null : t[i].includes("=") ? t[i].split("=")[1] : t[i + 1];
      return { kind: "merge", number: Number(n[1]), ...(pin ? { pin } : {}) };
    }
  }
  return null;
}

// bases: 작업 트리 설정 밖에서 알아낸 base 이름들(원격 기본 브랜치, 그 브랜치 설정의 protectedBase). 어느 하나로든 push면 막는다.
export function gate(cmd, { gh, config = loadConfig(), branch, record, dir, bases = [] }) {
  const all = [...new Set([config.protectedBase, ...bases])];
  let c = null;
  for (const b of all) if ((c = classify(cmd, b, branch))) break;
  const us = units(cmd);
  if (!c) {
    if (!all.some((b) => suspect(cmd, b))) return [];
    const safe = (t) =>
      t[0] === "git" ? SAFE_GIT.has(t[gitSub(t)]) : SAFE.has(t[0]);
    // 판정 기록 폴더는 읽기 명령의 리다이렉트로도 쓸 수 있어 예외를 두지 않는다.
    if (!/harness-verdicts/.test(cmd) && !SUBST.test(cmd) && us.every(safe))
      return [];
    return [
      "머지·게이트 우회 문구가 든 명령을 분류하지 못했다. 머지는 `gh pr merge <N>` 단독 명령으로, 본문·메시지는 파일(--body-file·-F)로 넘긴다",
    ];
  }
  if (c.kind === "human")
    return ["pr:merge·harness:protect는 사람용 명령 — AI는 gh pr merge <N> --match-head-commit <sha> 경로로 머지한다"];
  if (c.kind === "no-verify")
    return ["git push --no-verify 금지(core.hooksPath 변경 포함) — pre-push 훅 우회는 사람이 판단한다"];
  if (c.kind === "review-human")
    return ["review dismiss·ack는 사람용 명령 — 오탐이면 사용자에게 보고한다"];
  if (c.kind === "unsupported-host")
    return ["glab 머지 차단 — 하네스는 GitHub + gh만 지원한다. 사람이 머지한다"];
  if (c.kind === "push-main")
    return [`${all.join("·")} 직접 push 금지. PR로`];
  if (c.kind === "merge-unknown")
    return ["PR 번호를 명시하라: merge 바로 뒤에 번호(또는 PR URL). -R/--repo는 쓰지 않는다"];
  // 한 명령에 머지가 둘이면 첫 번째만 검사하게 된다. 단독 명령만 받는다.
  if (us.length !== 1 || us[0][0] !== "gh" || SUBST.test(cmd) || /\bGH_(REPO|HOST)=/.test(cmd))
    return ["머지는 단독 명령으로: `gh pr merge <N> --match-head-commit <sha>`만(다른 명령과 묶거나 셸로 감싸거나 GH_REPO로 레포를 바꾸지 않는다)"];
  try {
    const r = checkPr({ gh, number: c.number, config, record, dir });
    // 검사한 head로 고정해야 한다. 검사와 머지 사이에 붙은 커밋은 검사받지 않았다.
    const pinned = c.pin && c.pin.length >= 7 && String(r.headRefOid).startsWith(c.pin);
    return [
      ...r.failures,
      ...(pinned
        ? []
        : [
            `검사한 head로 고정해서 머지하라(${c.pin ? `--match-head-commit ${c.pin} ≠ 검사한 head` : "--match-head-commit 없음"}): gh pr merge ${c.number} --${config.mergeMethod ?? "merge"} --match-head-commit ${r.headRefOid}`,
          ]),
      ...r.humanOnly.map((h) => `사람 전용 변경: ${h}`),
      ...(r.humanOnly.length
        ? [`AI는 이 PR을 머지할 수 없다. 사람이 터미널에서 pr:merge ${c.number}`]
        : []),
    ].map((f) => `PR #${c.number} — ${f}`);
  } catch (e) {
    return [
      `PR #${c.number} 조회 실패(차단): ${String(e.message).split("\n")[0]} — gh 인증·네트워크를 확인해 한 번 다시 시도하고, 계속 실패하면 사용자에게 보고한다`,
    ];
  }
}

// 원격 기본 브랜치(origin/HEAD)의 이름과, 그 브랜치에 커밋된 설정의 protectedBase. 로컬 ref만 읽는다(네트워크 없음).
// 작업 트리의 harness.config.json에서 protectedBase를 바꿔 base push를 여는 것을 막는다. 읽지 못하면 빈 목록(작업 트리 값만 쓴다).
export function remoteBases(cwd) {
  const git = (args) =>
    execFileSync("git", args, { encoding: "utf8", cwd, stdio: ["ignore", "pipe", "ignore"] }).trim();
  const out = [];
  try {
    out.push(git(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"]).replace(/^origin\//, ""));
    out.push(mergeConfig(JSON.parse(git(["show", "origin/HEAD:.claude/harness.config.json"]))).protectedBase);
  } catch {
    // origin/HEAD가 없거나 그 브랜치에 설정 파일이 없다.
  }
  return out;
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
  try {
    const input = JSON.parse(await readStdin());
    const dir = baseDir(input);
    const gh = (args) => execFileSync("gh", args, { encoding: "utf8", cwd: dir });
    const branch = () =>
      execFileSync("git", ["rev-parse", "--abbrev-ref", "HEAD"], {
        encoding: "utf8",
        cwd: input.cwd || dir,
      }).trim();
    if (/merge_pull_request/i.test(input.tool_name ?? "")) {
      console.error(
        `[merge-gate] 차단: MCP 머지 도구(${input.tool_name})는 검사를 거치지 않는다. 머지는 gh pr merge <N> --match-head-commit <sha>로`,
      );
      process.exit(2);
    }
    const cmd = input.tool_input?.command ?? "";
    const failures = gate(cmd, {
      gh,
      branch,
      config: loadConfig(dir),
      record: readRecord(dir),
      dir,
      bases: /push/.test(cmd) ? remoteBases(input.cwd || dir) : [],
    });
    if (failures.length) {
      for (const f of failures) console.error(`[merge-gate] 차단: ${f}`);
      process.exit(2);
    }
    process.exit(0);
  } catch (e) {
    console.error(`[merge-gate] 훅 오류로 차단: ${e.message}`);
    process.exit(2);
  }
}

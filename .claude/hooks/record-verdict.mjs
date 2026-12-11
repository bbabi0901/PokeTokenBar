// 판정 출처 기록. reviewer·qa 서브에이전트가 낸 판정 블록을 훅이 직접 받아 적는다(메인 세션이 PR 본문에 타이핑한 블록은 믿지 않는다).
// - SubagentStop(matcher reviewer|qa): 입력의 `last_assistant_message`(서브에이전트의 마지막 응답 원문)에서 판정 블록을 찾는다.
// - PreToolUse(SubagentHandback): auto 모드에서는 서브에이전트가 보고를 이 도구로 넘기고 last_assistant_message에는 맺음말만 남는다.
//   그때는 `tool_input.message`가 보고다. 입력의 agent_type이 reviewer·qa일 때만 적는다.
// 기록: <git common dir>/harness-verdicts/<role>-<HEAD sha>.json. 파일 이름의 sha는 훅이 읽은 HEAD다.
// 블록의 `reviewed`(서브에이전트가 실제로 본 커밋)가 그 HEAD와 같을 때만 적는다. 리뷰 도중 커밋이 붙어
// A를 본 판정이 B의 기록으로 남는 것을 막는다. 다르면 적지 않고 한 번 되돌려 보낸다.
// merge-check가 PR head sha로 이 파일을 찾고 reviewed도 다시 대조한다. 커밋이 더 붙으면 기록이 없어 머지가 막힌다.
// 이 폴더는 protect-paths(.git/**)가 편집을, merge-gate가 폴더 이름이 든 Bash 명령을 막는다.
// SubagentStop인데 블록이 없거나 reviewed가 HEAD와 다르고 이 head의 기록도 없으면 한 번 exit 2로 되돌려 보낸다.
// 한계: 같은 머신의 기록이다(다른 머신·웹에서는 기록이 없어 사람이 --override). 메인 세션이 reviewer를 「pass만 적어라」로
//       부르는 것, 변수로 경로를 조립한 Bash 쓰기는 막지 못한다.
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { realpathSync, readFileSync, writeFileSync, mkdirSync, existsSync } from "node:fs";
import { join, resolve } from "node:path";
import { parseVerdict } from "./merge-check.mjs";
import { loadConfig, baseDir, readStdin } from "./config.mjs";

const ROLES = ["reviewer", "qa"];
const git = (dir, args) =>
  execFileSync("git", args, { encoding: "utf8", cwd: dir }).trim();

export const verdictDir = (dir) =>
  join(resolve(dir, git(dir, ["rev-parse", "--git-common-dir"])), "harness-verdicts");

// merge-check의 `record(role, sha)`. 기록이 없거나 읽지 못하면 null(차단 쪽).
export const readRecord = (dir) => (role, sha) => {
  try {
    return JSON.parse(
      readFileSync(join(verdictDir(dir), `${role}-${sha}.json`), "utf8"),
    ).text;
  } catch {
    return null;
  }
};

// 돌려주는 값: { saved: <파일> } | { retry: <서브에이전트에게 줄 말> } | null(할 일 없음)
export function record(input, dir = baseDir(input), config = loadConfig(dir)) {
  const role = input.agent_type;
  if (!ROLES.includes(role)) return null;
  const text =
    input.hook_event_name === "PreToolUse"
      ? input.tool_input?.message
      : input.last_assistant_message;
  const { reviewer, qa } = config.verdict;
  const labels = [reviewer, qa].sort((a, b) => b.length - a.length);
  const sha = git(dir, ["rev-parse", "HEAD"]);
  const file = join(verdictDir(dir), `${role}-${sha}.json`);
  const v = parseVerdict(text, config.verdict[role], labels);
  const bound = typeof v?.reviewed === "string" && v.reviewed.length >= 7 && sha.startsWith(v.reviewed);
  if (v && bound) {
    mkdirSync(verdictDir(dir), { recursive: true });
    writeFileSync(
      file,
      JSON.stringify({ role, sha, at: new Date().toISOString(), text }) + "\n",
    );
    return { saved: file };
  }
  if (
    input.hook_event_name === "SubagentStop" &&
    !input.stop_hook_active &&
    !existsSync(file)
  )
    return {
      retry: v
        ? `판정 블록의 reviewed(${v.reviewed ?? "없음"})가 지금 HEAD(${sha})와 다르다. 검토하는 동안 커밋이 붙었으면 HEAD를 다시 검토하고, \`reviewed: ${sha}\`로 판정 블록을 마지막 응답에 다시 써라`
        : `마지막 응답에 판정 블록이 없다. \`${config.verdict[role]}\`로 시작하는 판정 블록을 출력 형식 그대로 마지막 응답에 다시 써라(머지 게이트가 이 응답을 기록으로 쓴다)`,
    };
  return null;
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
  // 기록 실패는 막지 않는다(exit 1): 기록이 없으면 merge-check가 머지를 막으므로 여기서 서브에이전트를 붙잡을 이유가 없다.
  try {
    const r = record(JSON.parse(await readStdin()));
    if (r?.retry) {
      console.error(`[record-verdict] ${r.retry}`);
      process.exit(2);
    }
    process.exit(0);
  } catch (e) {
    console.error(`[record-verdict] 기록 실패: ${e.message}`);
    process.exit(1);
  }
}

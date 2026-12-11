// PreToolUse(Write|Edit|MultiEdit|NotebookEdit·MCP filesystem 쓰기 도구) 훅: 보호 경로 편집 차단(exit 2).
// 1) 누구도: .env(예시 제외)·CI 워크플로·.git/**(git 훅·판정 기록)·lockfile(protect.lockfiles)·이미 있는 protect.immutable 파일(새 파일 Write만 허용).
// 2) 서브에이전트(hook 입력에 agent_type이 있음)는 하네스 자체를 못 고친다:
//    .claude/hooks·agents·skills·commands/**, .claude/settings.json·settings.local.json·harness.config.json, REVIEW.md, AGENTS.md, CLAUDE.md,
//    review-layer의 .review/**(설정·등가 변이 목록)·tools/review-layer/**, 그리고 protect.harnessExtra.
//    규칙을 지키는 쪽이 규칙을 고칠 수 없게 하기 위해서다. 메인 세션(agent_type 없음)은 허용.
// 3) 역할별(agent_type): implementer는 시나리오 테스트(scenarioGlob)와 기획 문서(planningDocs)를 못 고친다.
//    reviewer·qa는 저장소 안의 어떤 파일도 못 고친다(판정만 한다. qa의 변이 시험 사본은 저장소 밖).
//    test-writer·senior-dev는 2)까지만 적용된다(senior-dev는 원인 (b)일 때 시나리오 테스트를 고친다).
// 경로 비교는 대소문자를 무시한다(macOS 기본 파일 시스템에서 agents.md = AGENTS.md).
// 기준은 작업 디렉터리와 원래 프로젝트 루트 둘이다. 저장소 밖 워크트리에서 원래 루트를 절대 경로로 써도 막는다.
// 한계: Bash로 파일을 쓰는 경로(sed·리다이렉트)는 이 훅이 보지 않는다.
import { relative, resolve, isAbsolute } from "node:path";
import { pathToFileURL } from "node:url";
import { existsSync, realpathSync } from "node:fs";
import { baseDir, projectDir, loadConfig, globRe, readStdin } from "./config.mjs";

const ALWAYS = [
  {
    re: /(^|\/)\.env(?!\.example$)[^/]*$/i,
    why: ".env 파일은 편집 금지. 값은 비밀번호 관리자에",
  },
  {
    re: /(^|\/)\.github\/workflows\//i,
    why: "CI 워크플로는 사람이 리뷰한 PR로만 변경",
  },
  {
    re: /(^|\/)\.git\//i,
    why: "git 내부 파일(훅·판정 기록)은 편집 금지",
  },
];
const HARNESS =
  /^(\.claude\/(hooks|agents|skills|commands)\/|\.claude\/(settings|settings\.local|harness\.config)\.json$|REVIEW\.md$|AGENTS\.md$|CLAUDE\.md$|\.review\/|tools\/review-layer\/)/i;

// MCP 쓰기 도구: 서버 이름과 상관없이 도구 이름에 write·edit·move·create·append·copy가 든 것. 경로 인자는 path·source·destination.
// 경로 인자가 없는 도구(이슈 만들기 등)는 볼 것이 없어 그대로 통과한다.
const MCP_WRITE = /^mcp__.*(write|edit|append|move|copy|create)/i;

export function check(input, dir = baseDir(input), config = loadConfig(dir)) {
  const name = input.tool_name ?? "";
  if (
    !["Write", "Edit", "MultiEdit", "NotebookEdit"].includes(name) &&
    !MCP_WRITE.test(name)
  )
    return null;
  const t = input.tool_input ?? {};
  for (const raw of [t.file_path, t.notebook_path, t.path, t.source, t.destination]) {
    const why = typeof raw === "string" && raw ? checkPath(raw, input, dir, config) : null;
    if (why) return why;
  }
  return null;
}

function checkPath(raw, input, dir, config) {
  // ./·.. 우회를 막으려고 기준 디렉터리에서 절대 경로로 푼 뒤 각 기준에 대한 상대 경로로 만든다.
  // 루트 부분의 대소문자만 바꾼 절대 경로도 같은 파일이므로 소문자로 맞춘 뒤 비교한다.
  const abs = resolve(dir, raw.replace(/\\/g, "/"));
  const rels = [...new Set([dir, projectDir()])].map((base) =>
    relative(base.toLowerCase(), abs.toLowerCase()).replace(/\\/g, "/"),
  );
  const { lockfiles, immutable, harnessExtra } = config.protect;
  const hit = (globs, rel) => globs.some((g) => globRe(g).test(rel));
  for (const rel of rels) {
    for (const { re, why } of ALWAYS)
      if (re.test(rel)) return `${rel} — ${why}`;
    if (hit(lockfiles, rel))
      return `${rel} — lockfile은 패키지 매니저 명령으로만 갱신`;
    if (hit(immutable, rel) && (input.tool_name !== "Write" || existsSync(abs)))
      return `${rel} — 이미 있는 파일은 수정 금지(protect.immutable). 새 파일을 만들 것`;
    if (input.agent_type && (HARNESS.test(rel) || hit(harnessExtra, rel)))
      return `${rel} — 하네스 파일은 서브에이전트(${input.agent_type})가 고칠 수 없다. 메인 세션이 사용자와 고친다`;
    const inRepo = !rel.startsWith("..") && !isAbsolute(rel);
    if (["reviewer", "qa"].includes(input.agent_type) && inRepo)
      return `${rel} — ${input.agent_type}는 판정만 한다. 저장소 파일을 고칠 수 없다(사본은 저장소 밖 임시 폴더에)`;
    if (input.agent_type === "implementer") {
      if (hit([config.scenarioGlob], rel))
        return `${rel} — 시나리오 테스트는 implementer가 고칠 수 없다. 틀렸으면 blocked: test로 돌려보낸다`;
      const plan = (config.planningDocs ?? []).map((p) => p.toLowerCase().replace(/\/+$/, ""));
      if (plan.some((p) => rel === p || rel.startsWith(`${p}/`)))
        return `${rel} — 기획 문서는 implementer가 고칠 수 없다. 바꿔야 하면 blocked로 돌려보낸다`;
    }
  }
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
  try {
    const why = check(JSON.parse(await readStdin()));
    if (why) {
      console.error(`[protect-paths] 차단: ${why}`);
      process.exit(2);
    }
    process.exit(0);
  } catch (e) {
    console.error(`[protect-paths] 훅 오류로 차단: ${e.message}`);
    process.exit(2);
  }
}

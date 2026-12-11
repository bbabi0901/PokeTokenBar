// `node .claude/hooks/check-unchanged.mjs <명령> …`: /feature 3a·4단계의 불변 확인을 커밋으로 한다(메인 세션이 돌린다. 읽기 전용).
//   tests-only --from <sha>                        3a: <sha> 뒤 커밋이 시나리오 테스트(scenarioGlob)만 바꿨는가
//   impl --base <sha> [--scenario <sha>] [--allow <파일>]…   4(b)(c): 기획 문서·시나리오 테스트·package.json의 test 스크립트가 그대로인가
//     --scenario가 없으면(direct 경로) 기준 sha로 본다. --allow는 senior-dev의 `scenario tests changed`에 적힌 파일.
// exit 0 = 그대로, 1 = 바뀐 것이 있음(stderr에 한 줄씩), 2 = 확인하지 못함(잘못된 인자·없는 sha). 2를 통과로 읽지 않는다.
// 이름 바꾸기는 삭제+추가로 본다(--no-renames). 시나리오 테스트를 다른 이름으로 옮겨 빼는 것도 잡힌다.
// 한계: 커밋만 본다. 커밋하지 않은 변경은 보지 않는다. 메인 세션이 부를 때만 돈다(머지 게이트는 이 결과를 모른다).
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { realpathSync } from "node:fs";
import { parseArgs } from "node:util";
import { loadConfig, baseDir, globRe } from "./config.mjs";

const git = (dir, args) =>
  execFileSync("git", args, { cwd: dir, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });

// 없는 sha면 throw한다(빈 diff로 보여 통과하지 않게).
const commit = (dir, ref) => git(dir, ["rev-parse", "--verify", "--end-of-options", `${ref}^{commit}`]).trim();

const changed = (dir, from) =>
  git(dir, ["diff", "--no-renames", "--name-only", "-z", commit(dir, from), "HEAD"]).split("\0").filter(Boolean);

// 그 커밋의 package.json test 스크립트. 파일이 없으면 null.
function testScript(dir, ref, file) {
  if (!git(dir, ["ls-tree", "--name-only", commit(dir, ref), "--", file]).trim()) return null;
  return JSON.parse(git(dir, ["show", `${commit(dir, ref)}:${file}`])).scripts?.test ?? null;
}

export function testsOnly({ dir, from, config = loadConfig(dir) }) {
  const files = changed(dir, from);
  if (!files.length) return [`${from} 뒤에 커밋된 변경이 없다`];
  const re = globRe(config.scenarioGlob);
  return files.filter((f) => !re.test(f)).map((f) => `시나리오 테스트가 아닌 파일이 바뀌었다: ${f}`);
}

export function implUnchanged({ dir, base, scenario = base, allow = [], config = loadConfig(dir) }) {
  const plan = (config.planningDocs ?? []).map((p) => p.toLowerCase().replace(/\/+$/, ""));
  const isPlan = (f) => plan.some((p) => f.toLowerCase() === p || f.toLowerCase().startsWith(`${p}/`));
  const re = globRe(config.scenarioGlob);
  const since = changed(dir, scenario);
  return [
    ...changed(dir, base).filter(isPlan).map((f) => `기획 문서가 바뀌었다(4b): ${f}`),
    ...since.filter((f) => re.test(f) && !allow.includes(f)).map((f) => `시나리오 테스트가 바뀌었다(4c): ${f}`),
    ...since
      .filter((f) => /(^|\/)package\.json$/.test(f) && testScript(dir, scenario, f) !== testScript(dir, "HEAD", f))
      .map((f) => `test 스크립트가 바뀌었다(4c): ${f}`),
  ];
}

const USAGE = "사용법: tests-only --from <sha> | impl --base <sha> [--scenario <sha>] [--allow <파일>]…";

export function main(argv, dir) {
  const { values: v, positionals } = parseArgs({
    args: argv,
    allowPositionals: true,
    options: {
      from: { type: "string" },
      base: { type: "string" },
      scenario: { type: "string" },
      allow: { type: "string", multiple: true },
    },
  });
  const [cmd, ...rest] = positionals;
  if (!rest.length && cmd === "tests-only" && v.from) return testsOnly({ dir, from: v.from });
  if (!rest.length && cmd === "impl" && v.base) return implUnchanged({ dir, ...v });
  throw new Error(USAGE);
}

const isMain = () => {
  try {
    return import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href;
  } catch {
    return false;
  }
};

if (isMain()) {
  try {
    const problems = main(process.argv.slice(2), baseDir({ cwd: process.cwd() }));
    for (const p of problems) console.error(`[check-unchanged] ${p}`);
    if (!problems.length) console.log("[check-unchanged] 그대로다");
    process.exit(problems.length ? 1 : 0);
  } catch (e) {
    console.error(`[check-unchanged] 확인하지 못했다: ${String(e.stderr || e.message).trim().split("\n")[0]}`);
    process.exit(2);
  }
}

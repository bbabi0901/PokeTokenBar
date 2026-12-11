// PostToolUse(Write|Edit|MultiEdit) 훅: 고친 파일의 포맷과(TS면) 타입을 확인한다. 실패하면 exit 2로 메시지를 돌려줄 뿐
// 편집을 되돌리지는 않는다(PostToolUse는 차단하지 못한다). 명령은 harness.config.json의 commands.formatCheck·typecheck.
// 포맷 검사 대상 확장자는 format.ext. 시나리오 테스트(scenarioGlob)가 아직 없는 모듈을 부르는 TS2307은 정상 red다(test-writer는 우회하지 않는다).
import { spawnSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { realpathSync } from "node:fs";
import { extname } from "node:path";
import { loadConfig, baseDir, globRe, readStdin } from "./config.mjs";

const TS_EXT = /\.(m|c)?tsx?$/;

// 명령을 돌려 { ok, out }. 명령이 없으면(127) 건너뛴 것으로 본다. 시작하지 못했거나 시간 초과면 failed에 이유를 담는다.
function sh(cmd, cwd) {
  const r = spawnSync(cmd, {
    cwd,
    shell: true,
    encoding: "utf8",
    timeout: 170_000,
  });
  if (r.error) return { ok: false, failed: r.error.code ?? r.error.message, out: "" };
  if (r.status === 127) return { ok: true, skipped: true, out: "" };
  return { ok: r.status === 0, out: `${r.stdout ?? ""}${r.stderr ?? ""}` };
}

export function check(
  input,
  { dir = baseDir(input), config = loadConfig(dir), run = sh } = {},
) {
  const file = input.tool_input?.file_path ?? "";
  if (!file) return [];
  const problems = [];
  const ext = extname(file).slice(1).toLowerCase();
  if (config.format.ext.includes(ext) && config.commands.formatCheck) {
    const r = run(`${config.commands.formatCheck} "${file}"`, dir);
    if (r.failed)
      problems.push(
        `포맷 검사를 실행하지 못했다(${r.failed}). 포맷이 틀렸다는 뜻이 아니다. verify에서 다시 확인된다: ${config.commands.formatCheck} "${file}"`,
      );
    else if (!r.ok)
      problems.push(
        `포맷 불일치: ${config.commands.formatWrite || config.commands.formatCheck} "${file}"`,
      );
  }
  if (TS_EXT.test(file) && config.commands.typecheck) {
    const r = run(config.commands.typecheck, dir);
    if (!r.ok) {
      const lines = r.out.trim().split("\n");
      const cut = lines.length > 15 ? `(앞 ${lines.length - 15}줄 생략. 전체: ${config.commands.typecheck})\n` : "";
      problems.push(`타입 검사 실패:\n${cut}${lines.slice(-15).join("\n")}`);
      if (globRe(config.scenarioGlob).test(file) && /TS2307/.test(r.out))
        problems.push(
          "시나리오 테스트가 아직 없는 모듈을 부르는 TS2307은 정상 red다. interface에 적은 경로면 그대로 두고, import를 바꾸거나 @ts-expect-error·any로 덮지 않는다",
        );
    }
  }
  return problems;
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
  const problems = check(JSON.parse(await readStdin()));
  if (problems.length) {
    console.error(`[format-check]\n${problems.join("\n")}`);
    process.exit(2);
  }
  process.exit(0);
}

// 사람용 머지 명령: `npm run pr:merge -- <N> [--override "사유"]`.
// merge-gate와 같은 검사(merge-check.mjs)를 거치고, 검사한 head로 고정해 머지한다(--match-head-commit). 방식은 config.mergeMethod.
// 검사가 실패하면 머지하지 않는다. --override "사유"면 사유를 PR 코멘트로 먼저 남기고 머지한다(우회 기록).
// AI 세션에서는 merge-gate가 이 명령 자체를 막는다. 훅이 놓친 셸 형태로 불려도 스스로 거부한다:
// 환경변수 CLAUDECODE가 있거나 stdin이 TTY가 아니면 사람이 아니다(`human: false`, config.mjs의 isHuman).
// 그 둘은 pty를 만들고 환경변수를 지우면 넘을 수 있어서, 머지 직전에 PR 번호를 다시 입력받는다(`confirm`).
// 이것도 같은 머신·같은 계정 안의 확인일 뿐이다. 브랜치 보호를 켜고 에이전트에 별도 봇 계정을 주면
// 사람 계정의 머지가 서버가 확인하는 승인이 된다(봇 계정은 이 템플릿이 만들지 않는다).
// 사람 전용 변경(merge-check의 humanOnly)은 알리기만 하고 머지한다. 그 판단을 하라고 있는 명령이다.
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { realpathSync } from "node:fs";
import { checkPr } from "./merge-check.mjs";
import { createInterface } from "node:readline/promises";
import { loadConfig, baseDir, isHuman } from "./config.mjs";
import { readRecord } from "./record-verdict.mjs";

export function parseArgs(argv) {
  const i = argv.indexOf("--override");
  const reason = i >= 0 ? argv[i + 1] : undefined;
  const number = argv.find(
    (a, j) => /^\d+$/.test(a) && !(i >= 0 && j === i + 1),
  );
  return { number: number && Number(number), override: i >= 0, reason };
}

export async function run({
  argv,
  gh,
  out = console.log,
  err = console.error,
  config = loadConfig(baseDir({ cwd: process.cwd() })),
  record,
  dir,
  human = true,
  confirm = null, // async (질문) => 답. CLI가 넘긴다. null이면 묻지 않는다(라이브러리 호출·시험).
}) {
  const { number, override, reason } = parseArgs(argv);
  if (!number) {
    err('PR 번호가 필요해요: npm run pr:merge -- <N> [--override "사유"]');
    return 1;
  }
  if (override && !reason) {
    err("--override에는 사유가 필요해요");
    return 1;
  }
  if (!human) {
    err("[pr:merge] 사람용 명령이에요. AI 세션(CLAUDECODE)이나 터미널이 아닌 곳에서는 실행하지 않아요. 터미널에서 직접 실행하세요");
    return 1;
  }
  const method = config.mergeMethod ?? "merge";
  if (!["merge", "squash", "rebase"].includes(method)) {
    err(`harness.config.json의 mergeMethod는 merge|squash|rebase여야 해요: ${method}`);
    return 1;
  }
  let r;
  try {
    r = checkPr({ gh, number, config, record, dir });
  } catch (e) {
    err(`[pr:merge] 중단: ${String(e.message).split("\n")[0]}`);
    return 1;
  }
  for (const n of r.notes ?? []) out(`[pr:merge] ${n}`);
  for (const h of r.humanOnly ?? []) out(`[pr:merge] 사람 전용 변경: ${h}`);
  const ask = async () => {
    if (!confirm) return true;
    const a = await confirm(
      `PR #${number} 「${r.title ?? ""}」 (${String(r.headRefOid).slice(0, 7)})을 머지합니다. 계속하려면 PR 번호를 입력하세요: `,
    );
    return String(a ?? "").trim().replace(/^#/, "") === String(number);
  };
  if (r.failures.length) {
    err(`[pr:merge] PR #${number} 검사 실패:`);
    for (const f of r.failures) err(`- ${f}`);
    if (!override) {
      err('머지하지 않았어요. 확인한 뒤 우회하려면 --override "사유"');
      return 1;
    }
  }
  if (!(await ask())) {
    err("[pr:merge] 입력한 번호가 PR 번호와 달라 머지하지 않았어요");
    return 1;
  }
  if (r.failures.length) {
    try {
      gh([
        "pr",
        "comment",
        String(number),
        "--body",
        `pr:merge --override: ${reason}\n\n건너뛴 검사:\n${r.failures.map((f) => `- ${f}`).join("\n")}`,
      ]);
    } catch (e) {
      err(
        `[pr:merge] 우회 코멘트를 남기지 못해 머지하지 않았어요: ${String(e.message).split("\n")[0]}`,
      );
      return 1;
    }
  }
  try {
    gh([
      "pr",
      "merge",
      String(number),
      `--${method}`,
      "--match-head-commit",
      r.headRefOid,
    ]);
  } catch (e) {
    err(`[pr:merge] 머지 실패: ${String(e.message).split("\n")[0]}`);
    return 1;
  }
  out(
    `[pr:merge] PR #${number} 머지 완료 (${String(r.headRefOid).slice(0, 7)})`,
  );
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
  const gh = (args) => execFileSync("gh", args, { encoding: "utf8", cwd: dir });
  const confirm = async (q) => {
    const rl = createInterface({ input: process.stdin, output: process.stdout });
    try {
      return await rl.question(q);
    } finally {
      rl.close();
    }
  };
  process.exit(
    await run({
      argv: process.argv.slice(2),
      gh,
      record: readRecord(dir),
      dir,
      human: isHuman(),
      confirm,
    }),
  );
}

// PreToolUse(Write|Edit|MultiEdit|NotebookEdit·MCP filesystem 쓰기 도구) 훅: 파일에 쓰려는 내용에 비밀값 패턴이 있으면 차단(exit 2).
// 한 번 커밋되면 히스토리에 남아 지워도 늦다. 테스트 픽스처는 값을 REDACTED로 바꿔 넣는다.
// 프로젝트 패턴은 harness.config.json의 secretPatterns([{ name, re }])로 더한다.
// GCP 서비스 계정 JSON은 private_key 값의 "-----BEGIN PRIVATE KEY-----"로 잡힌다.
import { pathToFileURL } from "node:url";
import { realpathSync } from "node:fs";
import { readStdin, loadConfig, baseDir } from "./config.mjs";

export const PATTERNS = [
  { name: "AWS access key", re: /\bAKIA[0-9A-Z]{16}\b/ },
  { name: "private key", re: /-----BEGIN [A-Z ]*PRIVATE KEY-----/ },
  {
    name: "DB connection string with password",
    re: /\b(postgres(ql)?|mysql|mongodb(\+srv)?):\/\/[^\s'"/:@]+:(?!REDACTED@)[^\s'"@$]+@/,
  },
  {
    name: "GitHub token",
    re: /\b(ghp|gho|ghs|ghu|ghr)_[A-Za-z0-9]{36}\b|\bgithub_pat_[A-Za-z0-9_]{40,}/,
  },
  { name: "Anthropic key", re: /\bsk-ant-[A-Za-z0-9_-]{20,}/ },
  {
    name: "OpenAI key",
    re: /\bsk-(proj|svcacct|admin)-[A-Za-z0-9_-]{20,}|\bsk-[A-Za-z0-9]{32,}/,
  },
  { name: "Stripe key", re: /\b[sr]k_live_[A-Za-z0-9]{16,}/ },
  { name: "Google API key", re: /\bAIza[0-9A-Za-z_-]{35}\b/ },
  { name: "Slack token", re: /\bxox[abprs]-[A-Za-z0-9-]{10,}/ },
  {
    name: "JWT",
    re: /\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/,
  },
];

export function scan(input, config = loadConfig(baseDir(input))) {
  const t = input.tool_input ?? {};
  const texts = [
    t.content,
    t.new_string,
    t.new_source,
    ...(t.edits ?? []).flatMap((e) => [e.new_string, e.newText]), // newText: MCP edit_file
  ];
  const text = texts.filter((x) => typeof x === "string").join("\n");
  const extra = config.secretPatterns.map(({ name, re }) => ({ name, re: new RegExp(re) }));
  return [...PATTERNS, ...extra].filter((p) => p.re.test(text)).map((p) => p.name);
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
    const hits = scan(input);
    if (hits.length) {
      console.error(
        `[secret-scan] 차단: ${input.tool_input?.file_path ?? ""}에 비밀값 패턴(${hits.join(", ")}). 값은 환경변수·비밀 저장소로, 픽스처는 REDACTED로`,
      );
      process.exit(2);
    }
    process.exit(0);
  } catch (e) {
    console.error(`[secret-scan] 훅 오류로 차단: ${e.message}`);
    process.exit(2);
  }
}

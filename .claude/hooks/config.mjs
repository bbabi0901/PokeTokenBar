// 하네스 설정 로더. 훅은 이 파일로만 `.claude/harness.config.json`을 읽는다.
// 파일이 없거나 깨졌으면 기본값을 쓴다(기본값은 가장 엄격한 쪽: 모듈 끔, base는 main).
import { readFileSync, existsSync } from "node:fs";
import { join, resolve, dirname } from "node:path";

export const DEFAULTS = {
  v: 1,
  commands: {
    verify: "npm run verify",
    test: "npm test",
    typecheck: "npm run typecheck",
    formatWrite: "npx prettier --write",
    formatCheck: "npx prettier --check",
  },
  protectedBase: "main",
  requireCi: true,
  // 이 이름의 GitHub Actions 체크(check run)가 있고 SUCCESS여야 한다(ci.yml의 job 이름). 커밋 status·SKIPPED·다른 체크의 성공으로는 안 된다.
  // harness:protect가 이 목록을 브랜치 보호의 필수 체크로 건다.
  requiredChecks: ["verify"],
  mergeMethod: "merge",
  // 이 경로를 바꾼 PR은 AI가 머지하지 못한다(사람이 pr:merge). 기본은 게이트 자체와 검사가 무엇을 재는지 정하는 파일
  // (훅·에이전트·스킬·판정 기준·CI·review-layer·테스트 러너와 린트 설정). 프로젝트 경로(결제·인증·마이그레이션 등)를 더한다.
  humanOnlyPaths: [
    ".claude/hooks/**",
    ".claude/agents/**",
    ".claude/skills/**",
    ".claude/settings.json",
    ".claude/harness.config.json",
    ".github/workflows/**",
    "REVIEW.md",
    "AGENTS.md",
    "CLAUDE.md",
    ".review/**",
    "tools/review-layer/**",
    ".gitleaks*",
    "vitest.config.*",
    "jest.config.*",
    "eslint.config.*",
    ".eslintrc*",
    "tsconfig*.json",
  ],
  qaSkipPaths: ["**/*.md"], // 바뀐 파일이 전부 여기 맞을 때만 qa 생략(skipped)을 받는다. docs/ 아래 코드는 생략하지 않는다
  planningDocs: ["docs/product.md", "docs/decisions", "docs/design"],
  verdict: {
    reviewer: "verdict:",
    qa: "qa-verdict:",
    unverifiedLabel: "unverified:",
    // "record" = 서브에이전트 종료 훅(record-verdict.mjs)이 남긴 기록만 믿는다. "body" = PR 본문 블록(옛 방식, 자기 보고).
    source: "record",
  },
  modules: { releaseBranch: false, designFirst: false, e2eQa: false, reviewLayer: false },
  releaseBranch: { pattern: "^release/(\\d+\\.\\d+\\.0)$", hotfixPaths: [] },
  // 프로젝트 규칙은 훅을 고치지 말고 아래 키로 더한다(훅은 --upgrade 때 덮인다). glob은 globRe 규칙.
  scenarioGlob: "*.scenario.test.*",
  adrDir: "docs/decisions",
  notesFile: "docs/engineering-notes.md", // 공학 노트(다시 밟을 함정). 에이전트와 /feature가 본다. 훅은 쓰지 않는다
  protect: {
    harnessExtra: [], // 서브에이전트만 못 고치는 경로 더하기
    immutable: [], // 누구도 이미 있는 파일은 못 고친다(새 파일 Write만 허용)
    lockfiles: ["pnpm-lock.yaml", "package-lock.json", "yarn.lock"],
  },
  secretPatterns: [], // [{ "name": "...", "re": "<정규식 소스>" }] — 기본 패턴에 더한다
  format: { ext: ["js", "jsx", "ts", "tsx", "mjs", "mts", "cjs", "json", "md", "css", "yml", "yaml"] },
};

// glob → 대소문자 무시 RegExp. `**`는 여러 폴더, `*`·`?`는 한 폴더 안.
// `/`가 없는 glob은 어느 폴더에 있든 파일 이름에 맞는다(.gitignore처럼). 있으면 루트 기준.
export function globRe(glob) {
  const body = glob
    .replace(/[.+^${}()|[\]\\]/g, "\\$&")
    .replace(/\*\*\/|\*\*|\*|\?/g, (m) => ({ "**/": "(.*/)?", "**": ".*", "*": "[^/]*", "?": "[^/]" })[m]);
  return new RegExp(`${glob.includes("/") ? "^" : "(^|/)"}${body}$`, "i");
}

export const projectDir = () => process.env.CLAUDE_PROJECT_DIR || process.cwd();

// 훅 입력의 cwd(워크트리 세션이면 워크트리)를 git 루트로 올려 기준 디렉터리로 쓴다.
// CLAUDE_PROJECT_DIR는 워크트리에서도 원래 루트를 가리키므로 cwd가 있으면 그쪽이 우선이다.
export function baseDir(input) {
  if (!input?.cwd) return projectDir();
  const start = resolve(input.cwd);
  for (let p = start; ; p = dirname(p)) {
    if (existsSync(join(p, ".git"))) return p;
    if (dirname(p) === p) return start;
  }
}

export function loadConfig(dir = projectDir()) {
  try {
    return mergeConfig(
      JSON.parse(
        readFileSync(join(dir, ".claude", "harness.config.json"), "utf8"),
      ),
    );
  } catch {
    return structuredClone(DEFAULTS);
  }
}

// 읽은 설정 객체를 기본값 위에 얹는다(한 단계 깊이까지 병합).
export function mergeConfig(raw) {
  const out = structuredClone(DEFAULTS);
  for (const [k, v] of Object.entries(raw ?? {})) {
    out[k] =
      v && typeof v === "object" && !Array.isArray(v) ? { ...out[k], ...v } : v;
  }
  return out;
}

// 사람이 터미널에서 직접 실행했는가. 사람용 명령(pr:merge·harness:protect)이 같이 쓴다.
// AI 세션의 Bash는 CLAUDECODE가 있고 stdin이 TTY가 아니다. 확실한 경계는 아니다(pty를 만들면 넘는다).
export const isHuman = () => !process.env.CLAUDECODE && Boolean(process.stdin.isTTY);

export function readStdin() {
  return new Promise((res) => {
    let d = "";
    process.stdin.on("data", (c) => (d += c));
    process.stdin.on("end", () => res(d));
  });
}

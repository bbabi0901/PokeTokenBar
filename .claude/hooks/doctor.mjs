// 읽기 전용 점검: `npm run harness:doctor [-- --no-remote]`. 하네스가 실제로 걸려 있는지 본다. 고치지는 않는다.
// - Node 22 이상인가
// - .claude/settings.json에 훅이 연결돼 있는가(merge-gate·protect-paths·secret-scan, record-verdict는 SubagentStop과 PreToolUse 둘 다)
// - 판정 기록 폴더에 기록이 한 번이라도 남았는가(없으면 record-verdict가 실제로 도는지 아직 모른다)
// - base 브랜치가 보호돼 있고 requiredChecks가 필수 체크로 걸려 있는가(--no-remote면 건너뛴다)
// - review-layer를 켰으면 .github/workflows/review.yml이 있는가(없으면 필수 체크가 영영 안 돈다)
// init.sh가 끝에 돌려 결과를 경고로 보여 준다. 항상 exit 0이다(보고용).
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { realpathSync, readFileSync, readdirSync, existsSync } from "node:fs";
import { join } from "node:path";
import { loadConfig, baseDir } from "./config.mjs";
import { verdictDir } from "./record-verdict.mjs";

// 돌려주는 값: [{ ok: boolean, msg: string }]
export function diagnose({ dir, gh = null, config = loadConfig(dir), node = process.versions.node }) {
  const out = [];
  const add = (ok, msg) => out.push({ ok, msg });

  add(Number(node.split(".")[0]) >= 22, `Node ${node}(22 이상 필요)`);

  let hooks = {};
  try {
    hooks = JSON.parse(readFileSync(join(dir, ".claude", "settings.json"), "utf8")).hooks ?? {};
  } catch {
    // 아래에서 전부 「없음」으로 보고된다.
  }
  const wired = (event, name) =>
    (hooks[event] ?? []).some((m) => (m.hooks ?? []).some((h) => String(h.command ?? "").includes(name)));
  const missing = [
    ["PreToolUse", "merge-gate.mjs"],
    ["PreToolUse", "protect-paths.mjs"],
    ["PreToolUse", "secret-scan.mjs"],
    ["PreToolUse", "record-verdict.mjs"],
    ["SubagentStop", "record-verdict.mjs"],
  ].filter(([e, n]) => !wired(e, n));
  add(
    !missing.length,
    missing.length
      ? `.claude/settings.json에 훅이 빠졌다: ${missing.map(([e, n]) => `${e} ${n}`).join(", ")}. 템플릿 settings.json의 hooks를 병합할 것`
      : ".claude/settings.json 훅 연결(merge-gate·protect-paths·secret-scan·record-verdict)",
  );

  let recorded = 0;
  try {
    recorded = readdirSync(verdictDir(dir)).filter((f) => f.endsWith(".json")).length;
  } catch {
    // git 레포가 아니거나 폴더가 아직 없다.
  }
  add(
    recorded > 0,
    recorded
      ? `판정 기록 ${recorded}개(record-verdict가 돈 적 있음)`
      : "판정 기록이 아직 없다. /feature를 한 번 끝까지 돌린 뒤 다시 확인할 것. 그래도 없으면 README 「설치 뒤 확인」",
  );

  if (gh) {
    const base = config.protectedBase;
    try {
      // 브랜치 조회는 읽기 권한이면 된다(…/protection은 관리자만). protected·필수 체크·관리자 적용 여부가 여기 들어 있다.
      const b = JSON.parse(gh(["api", `repos/{owner}/{repo}/branches/${encodeURIComponent(base)}`]));
      if (b.protected !== true) throw new Error("not protected");
      const rsc = b.protection?.required_status_checks ?? {};
      const have = rsc.contexts ?? [];
      const need = config.requireCi === false ? [] : (config.requiredChecks ?? []);
      const lack = need.filter((c) => !have.includes(c));
      add(
        !lack.length,
        lack.length
          ? `${base}는 보호돼 있지만 필수 체크가 빠졌다: ${lack.join(", ")}. 사람이 harness:protect`
          : `${base} 브랜치 보호(필수 체크: ${have.join(", ") || "없음"})`,
      );
      const loose = (rsc.checks ?? []).filter((c) => need.includes(c.context) && c.app_id == null).map((c) => c.context);
      if (loose.length)
        add(false, `필수 체크가 GitHub Actions 앱으로 고정되지 않았다: ${loose.join(", ")}. 같은 이름의 커밋 status로 채울 수 있다. 사람이 harness:protect`);
      if (need.length && rsc.enforcement_level !== "everyone")
        add(false, `${base} 보호가 관리자에게는 적용되지 않는다(레포 주인은 우회할 수 있다). 사람이 harness:protect`);
    } catch {
      add(
        false,
        `${base}에 브랜치 보호가 없거나 확인하지 못했다. 로컬 훅만으로는 웹 UI 머지·직접 push를 막지 못한다. 사람이 harness:protect(비공개 레포는 GitHub Pro 이상)`,
      );
    }
  }

  if (config.modules?.reviewLayer && !existsSync(join(dir, ".github", "workflows", "review.yml")))
    add(false, "review-layer를 켰는데 .github/workflows/review.yml이 없다. 그 job이 필수 체크면 머지가 계속 막힌다(modules/review-layer/review.yml을 복사)");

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
  const dir = baseDir({ cwd: process.cwd() });
  const gh = process.argv.includes("--no-remote")
    ? null
    : (args) => execFileSync("gh", args, { encoding: "utf8", cwd: dir, stdio: ["ignore", "pipe", "ignore"] });
  for (const { ok, msg } of diagnose({ dir, gh })) console.log(`${ok ? "✓" : "⚠"} ${msg}`);
}

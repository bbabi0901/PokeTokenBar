#!/usr/bin/env bash
#
# test-gate.sh — 안정성 가드레일. 커밋/머지 전 수동 실행 (1인 로컬, CI 없음).
#
#   1) swift test 전체 통과
#   2) "로직 코어" 파일 집합의 라인 커버리지 >= THRESHOLD
#
# 로직 코어 = 결정적으로 단위 테스트 가능한 파일만 포함. ProcessRunner / PokeAPIClient /
# CcusageProvider / CodexRateLimitsProvider / OAuthLimitsProvider / UpdateChecker /
# BinaryLocator 는 실제 서브프로세스·네트워크·Keychain 의존이라 단위 커버리지 대상에서 제외
# (해당 부분은 파서/순수 헬퍼만 별도로 테스트됨).
#
# 사용:  ./scripts/test-gate.sh          # 게이트 실행
#        THRESHOLD=75 ./scripts/test-gate.sh   # 임계값 임시 상향
#
set -euo pipefail
cd "$(dirname "$0")/.."

THRESHOLD="${THRESHOLD:-75}"

LOGIC_CORE=(
  "Sources/PokeTokenBar/Core/CompanionModel.swift"
  "Sources/PokeTokenBar/Core/PokemonForm.swift"
  "Sources/PokeTokenBar/Core/CollectionWeight.swift"
  "Sources/PokeTokenBar/Core/KoreanParticle.swift"
  "Sources/PokeTokenBar/Core/CompanionStore.swift"
  "Sources/PokeTokenBar/Core/PartyBox.swift"
  "Sources/PokeTokenBar/Core/PartyStrip.swift"
  "Sources/PokeTokenBar/Core/EggPurchase.swift"
  "Sources/PokeTokenBar/Core/HomeProgressCaption.swift"
  "Sources/PokeTokenBar/Core/BoxGrid.swift"
  "Sources/PokeTokenBar/Core/Pokerus.swift"
  "Sources/PokeTokenBar/Core/PokerusStore.swift"
  "Sources/PokeTokenBar/Core/PokerusMark.swift"
  "Sources/PokeTokenBar/Core/PokerusText.swift"
  "Sources/PokeTokenBar/Core/ShopBagSearch.swift"
  "Sources/PokeTokenBar/Core/ItemText.swift"
  "Sources/PokeTokenBar/Core/FirstLaunchImport.swift"
  "Sources/PokeTokenBar/Core/ProblemReport.swift"
  "Sources/PokeTokenBar/Core/PokedexRegion.swift"
  "Sources/PokeTokenBar/Core/DexCell.swift"
  "Sources/PokeTokenBar/Core/SpeciesTypes.swift"
  "Sources/PokeTokenBar/Core/PokedexEntryText.swift"
  "Sources/PokeTokenBar/Core/PetSubjectPicker.swift"
  "Sources/PokeTokenBar/Core/HomePartyMenu.swift"
  "Sources/PokeTokenBar/Core/ExperienceGroup.swift"
  "Sources/PokeTokenBar/Core/SpeciesGrowth.swift"
  "Sources/PokeTokenBar/Core/ExpShare.swift"
  "Sources/PokeTokenBar/Core/EvolutionItems.swift"
  "Sources/PokeTokenBar/Core/ItemEvolutionStore.swift"
  "Sources/PokeTokenBar/Core/ItemEvolutionTable.swift"
  "Sources/PokeTokenBar/Core/HiddenEvolutions.swift"
  "Sources/PokeTokenBar/Core/HiddenEvolutionStore.swift"
  "Sources/PokeTokenBar/Core/HiddenEvolutionText.swift"
  "Sources/PokeTokenBar/Core/HiddenEvolutionTable.swift"
  "Sources/PokeTokenBar/Core/MoonPhase.swift"
  "Sources/PokeTokenBar/Core/SpecialEvolutionStore.swift"
  "Sources/PokeTokenBar/Core/ShopBagTabs.swift"
  "Sources/PokeTokenBar/Core/DexSpriteFacing.swift"
  "Sources/PokeTokenBar/Core/RegionalForms.swift"
  "Sources/PokeTokenBar/Core/RegionalEvolutions.swift"
  "Sources/PokeTokenBar/Core/RegionalEvolutionTable.swift"
  "Sources/PokeTokenBar/Core/MegaEvolutions.swift"
  "Sources/PokeTokenBar/Core/MegaEvolutionStore.swift"
  "Sources/PokeTokenBar/Core/MegaEvolutionTable.swift"
  "Sources/PokeTokenBar/Core/Gigantamax.swift"
  "Sources/PokeTokenBar/Core/GigantamaxStore.swift"
  "Sources/PokeTokenBar/Core/GigantamaxTable.swift"
  "Sources/PokeTokenBar/Core/SpecialEntry.swift"
  "Sources/PokeTokenBar/Core/SpriteContentFit.swift"
  "Sources/PokeTokenBar/Core/TradeReceive.swift"
  "Sources/PokeTokenBar/Core/TradeSession.swift"
  "Sources/PokeTokenBar/Core/TradeJournal.swift"
  "Sources/PokeTokenBar/Core/TradeWire.swift"
  "Sources/PokeTokenBar/Core/TradeChannel.swift"
  "Sources/PokeTokenBar/Core/TradeFraming.swift"
  "Sources/PokeTokenBar/Core/TradeFramedChannel.swift"
  "Sources/PokeTokenBar/Core/TradeGate.swift"
  "Sources/PokeTokenBar/Core/TradeHandshake.swift"
  "Sources/PokeTokenBar/Core/TradeNearby.swift"
  "Sources/PokeTokenBar/Core/TradeScreenModel.swift"
  "Sources/PokeTokenBar/Core/TradeScreenText.swift"
  "Sources/PokeTokenBar/Core/TrainerName.swift"
  "Sources/PokeTokenBar/Core/OriginalTrainerText.swift"
  "Sources/PokeTokenBar/Core/PokemonProfile.swift"
  "Sources/PokeTokenBar/Core/PokemonNameLocalization.swift"
  "Sources/PokeTokenBar/Core/LocalizationErrors.swift"
  "Sources/PokeTokenBar/Core/UsageStore.swift"
  "Sources/PokeTokenBar/Core/Models.swift"
  "Sources/PokeTokenBar/Core/UsageCost.swift"
  "Sources/PokeTokenBar/Core/TokenFormatter.swift"
  "Sources/PokeTokenBar/Core/UsageProvider.swift"
  "Sources/PokeTokenBar/Core/LocalUsageReader.swift"
  "Sources/PokeTokenBar/Core/LocalUsageCache.swift"
  "Sources/PokeTokenBar/Core/ModelPricing.swift"
  "Sources/PokeTokenBar/Core/CustomScanRoots.swift"
  "Sources/PokeTokenBar/Core/UsageRecap.swift"
  "Sources/PokeTokenBar/Core/AgentActivity.swift"
)

# llvm-cov silently skips a path that doesn't exist (stderr is hidden below), so a typo or a moved file
# would drop out of the measurement and the gate would still pass. Fail before the slow test run.
for f in "${LOGIC_CORE[@]}"; do
  [[ -f "$f" ]] || { echo "✗ LOGIC_CORE path does not exist: $f" >&2; exit 1; }
done

# A locked screen stalls Vision OCR (40-55 render tests then fail in a cascade) and a system sleep makes
# network and timing tests time out. Neither says anything about the code, so such a run is INVALID, not
# failed (#108: 5 of the broken full runs were a screen lock, 3 a system sleep). Only an explicit "true"
# counts as locked, so a machine without the key (or without ioreg) is never refused.
screen_locked() { ioreg -n Root -d1 -a 2>/dev/null | grep -A1 IOConsoleLocked | grep -q '<true/>'; }
slept_since() { pmset -g log 2>/dev/null | awk -v s="$1" '($1" "$2) >= s && /Entering Sleep/ { f=1 } END { exit !f }'; }
INVALID_EXIT=3

if screen_locked; then
  echo "✗ RUN INVALID: the screen is locked. Unlock it and rerun (OCR tests hang on a locked screen)." >&2
  exit "$INVALID_EXIT"
fi

RUN_START=$(date "+%Y-%m-%d %H:%M:%S")
LOCK_SEEN=$(mktemp)
( while sleep 5; do if screen_locked; then date "+%H:%M:%S" > "$LOCK_SEEN"; fi; done ) &
LOCK_WATCH=$!
trap 'kill "$LOCK_WATCH" 2>/dev/null || true; rm -f "$LOCK_SEEN"' EXIT

# caffeinate keeps the display and the system awake for the run (which also holds off the idle lock).
# It cannot stop a manual lock or a closed lid; the check after the run catches those.
KEEP_AWAKE=()
if command -v caffeinate >/dev/null 2>&1; then KEEP_AWAKE=(caffeinate -dims); fi

echo "▶ swift test (--enable-code-coverage)"
TEST_RC=0
${KEEP_AWAKE[@]+"${KEEP_AWAKE[@]}"} swift test --enable-code-coverage || TEST_RC=$?
kill "$LOCK_WATCH" 2>/dev/null || true

if [[ "$TEST_RC" -ne 0 ]]; then
  if [[ -s "$LOCK_SEEN" ]]; then
    echo "✗ RUN INVALID: the screen was locked during the run (seen at $(cat "$LOCK_SEEN")). Rerun with the screen unlocked." >&2
    exit "$INVALID_EXIT"
  fi
  if slept_since "$RUN_START"; then
    echo "✗ RUN INVALID: the system slept during the run. Rerun and keep the Mac awake." >&2
    exit "$INVALID_EXIT"
  fi
  exit "$TEST_RC"
fi

PROF=$(find .build -name 'default.profdata' | head -1)
# dSYM 안에도 같은 이름의 DWARF 바이너리가 있어 head -1 이 그걸 집으면 llvm-cov 가 실패한다 → 제외.
# Swift 6.4(Xcode 27)의 SwiftPM 은 `PokeTokenBarPackageTests` 대신 `PokeTokenBarTests.xctest` 번들을 만든다.
BIN=$(find .build \( -name 'PokeTokenBarPackageTests' -o -path '*/PokeTokenBarTests.xctest/Contents/MacOS/PokeTokenBarTests' \) \
  -type f ! -path '*.dSYM/*' | head -1)
if [[ -z "$PROF" || -z "$BIN" ]]; then
  echo "✗ 커버리지 산출물(profdata/binary)을 찾지 못했습니다." >&2
  exit 1
fi

# Coverage profile format is tied to the Swift/LLVM toolchain that produced it. Homebrew Swift 6.x
# profiles are newer than the llvm-cov bundled with older Xcode, so prefer the sibling llvm-cov.
SWIFT_TOOL_DIR=$(dirname "$(realpath "$(command -v swift)")")
if [[ -x "$SWIFT_TOOL_DIR/llvm-cov" ]]; then
  LLVM_COV="$SWIFT_TOOL_DIR/llvm-cov"
else
  LLVM_COV=$(xcrun --find llvm-cov)
fi

echo
echo "▶ 로직 코어 커버리지 (임계값 ${THRESHOLD}%)"
REPORT=$("$LLVM_COV" report "$BIN" -instr-profile="$PROF" "${LOGIC_CORE[@]}" 2>/dev/null)
echo "$REPORT"

# TOTAL 행의 라인 커버리지(%) 추출 — 컬럼: ... Lines MissedLines Cover(=$10)
COVER=$(echo "$REPORT" | awk '/^TOTAL/ { gsub("%","",$10); print $10 }')
if [[ -z "$COVER" ]]; then
  echo "✗ 커버리지 수치 파싱 실패." >&2
  exit 1
fi

echo
# 소수 비교는 awk 로 (bash 정수 비교 회피)
if awk "BEGIN { exit !($COVER >= $THRESHOLD) }"; then
  echo "✓ 게이트 통과 — 로직 코어 라인 커버리지 ${COVER}% >= ${THRESHOLD}%"
else
  echo "✗ 게이트 실패 — 로직 코어 라인 커버리지 ${COVER}% < ${THRESHOLD}%" >&2
  echo "  테스트를 보강하거나, 의도된 하락이면 THRESHOLD 를 조정하세요." >&2
  exit 1
fi

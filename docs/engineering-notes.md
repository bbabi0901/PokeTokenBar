# Engineering notes

Traps worth not stepping on twice. Add one paragraph at the end. Concrete defect classes and their
guards live in `docs/reference/defect-log.md`.

- **A repair to a test's instrument must not be wider than the evidence (2026-12-15, #12).** One CI
  OCR misread (`이번 주` read as `미번 주`) was answered with a general matcher: any one-glyph
  difference, greedy window assignment, a length cutoff. That helper let a week row labelled `이번 달`
  pass, and each of its branches needed its own mutation-proof test, so the next QA round blocked on
  the helper instead of the feature. When a test fails on correct pixels, encode exactly what was
  observed (here: read `미` as `이`) and keep every other comparison exact. Before accepting a
  tolerance, run the production mutation the assertion exists for (wrong label, missing row) and see
  it fail. Details: the OCR entries at the end of `docs/reference/defect-log.md`.

- **Absence checks for words in inflected languages: left word boundary only (#51).** The rarity-word
  check matched Latin-script words with `(?<!\p{L})word(?!\p{L})` to keep es "raro" out of
  "encontraron". The right boundary also threw away every inflected form (de "Legendäres", "seltene";
  fr "rares"; es "raros", "comunes"; pt "lendários"), so a removed German quip could come back and the
  scenario stayed green — the third rework round on one helper. For "this word must not appear", match
  a stem with a left boundary only, and list a second stem where the stem itself changes (es "rara",
  "comunes"; pt "comuns"). False positives then fail loudly instead of passing silently. Prove it by
  injecting one inflected form per language into the checked strings and seeing each slot fail.

- **Generating a "no other condition" table from PokéAPI: decide every key, and send a User-Agent (#59).**
  `evolution_details[]` entries carry keys that are not conditions (`version_group`, `is_default`),
  keys that restate a cosmetic form (`required_pokemon_form`, `evolved_pokemon_form`: Shellos, Deerling,
  Scatterbug, Flabebe) and one that is a personality roll the hatch plan already decides
  (`condition_expression`: Wurmple). A filter that requires every key but `trigger` and `min_level` to be
  null keeps **zero** edges (`is_default` is never null), and one that only ignores the first group
  silently drops Wurmple and Shellos. Regional-only targets (#862-867, #899-904, #980) pass the same
  filter through the form keys, so they are cut by number until regional forms exist. The default Python
  `urllib` User-Agent gets a 403 from PokéAPI; send any other. `growth-rate/1..6` lists every species,
  so the groups need 6 requests, not 1025.

- **"Evolve when the level reaches the evolution level" is not the rule that keeps migrated saves quiet (#59).**
  An individual already past its evolution level after the migration must evolve at its *next* level-up,
  not on open, and a level-up that happens while the evolution line is not loaded must still evolve once it
  loads. Both need the same memory: `PokemonProfile.evolutionCheckedLevel`, the level at which evolution was
  last evaluated. Evolve only when the level is above it (then chain while the next minimum is also met). The
  migration and an easier difficulty move `level` without it. A rule based on `level >= minLevel` alone
  evolves every migrated mon at launch; one based on "level before this call" loses the offline level-up.

OCR tests: capture at an explicit 2x (`NSBitmapImageRep` with `pixelsWide = width * 2`, `size = bounds.size`), not
`bitmapImageRepForCachingDisplay`. CI's 1x backing scale makes Vision misjudge text orientation and read whole
screens upside down; mirroring or rotating the image afterwards does not recover it. Details in
`docs/reference/defect-log.md` ("Low-density OCR reads upright text upside down").

One decision, one site: when two branches return the same expression (e.g. "new segment: count if eligible, else keep the
old key" once for "no stored key" and once for "stored key, far enough apart"), scenarios usually reach only one of them and
a mutant in the other survives. qa's mutation scripts replace the FIRST occurrence, so the survivor is the copy the scenarios
never reach, not the one the report names. Fold the guard into the condition (`parseKeyStart(last).map { … } ?? true`) so the
existing scenarios pin the single site (#70, `SpecialEvolutionStore.advance`).

A guard added in a rework has no scenario: the scenarios were written before it existed (#96, three blocking rounds; each fix
brought new checks on peer input and qa's mutation pass found one of them unmeasured every time, last the hello's
`nonce <= 64`). When a fix adds or touches a bound on untrusted input, add its scenario in the same round, one named table case
per bound: one byte over is refused, exactly at the bound is accepted, and the "over" value is multi-byte so it is over in
bytes but under in characters (pins `utf8.count` against `count`). Then sweep the siblings instead of fixing the one the report
names: list every peer field that reaches the save and check each is bounded. `TradeSession` bounded the hello's device id and
nonce but not the offered slot's id, which goes into the same trade id (kept 64 times over in `appliedTradeIDs`), and the
"not empty" halves of the device id and slot id guards were unmeasured as well.

A failure message that prints another process's state prints its secrets (#133). The third block came from the fix for the
second. To show that a real child runs with
`childEnvironment`, a test read `ps eww` and asserted with `"got: \(output)"`, the habit of the neighbouring OCR tests. That
output holds every variable of the child, inherited tokens included, so a failing run would have written them to the test log.
Nobody saw it because the test passed, and the message is only built on failure. When a test reads an environment, a process
listing or a credential file, keep the raw text inside the helper and return only the expected entries that were found
(`environmentEntries(_:of:)` in `TestOCRScenarioTests`). Check it by making the assertion fail with a canary variable set and
counting the canary in the log, not by reading the log.

A chance written as `draw % n == 0` is not measured by one hit and its neighbour (#159). The Three-Segment Dudunsparce tests
used 700 and 701, so `% 2` and `% 10` passed as well and the 1 % of AC8 was never pinned. Pick the draws from the divisors:
misses that are multiples of every proper divisor of `n` (for 100: 750 covers 2, 5, 10, 25, 50 and 720 covers 4, 20, one value
cannot do both), and a hit equal to `n` itself next to another multiple, so only divisors of `n` accept the hits. Then mutate
the divisor (smaller, larger, unrelated) and see each run fail, for every path that draws (`EvolvedLookScenarioTests`).

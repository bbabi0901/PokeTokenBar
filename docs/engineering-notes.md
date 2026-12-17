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

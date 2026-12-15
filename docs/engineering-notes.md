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

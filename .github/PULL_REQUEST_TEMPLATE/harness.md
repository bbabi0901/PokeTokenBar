<!-- PR report for fork/v2 work driven by /feature. The author reads this before merging. Write "none" where a section does not apply. Title: English Conventional Commits. -->

Closes #

## 1. Acceptance criteria and evidence

| AC  | Scenario test           | Result |
| --- | ----------------------- | ------ |
|     | `Given … When … Then …` | ✅     |

## 2. Changes

-

## 3. Impact

- Affected features / screens:
- Deliberately left untouched:
- Changes to permissions or external calls:

## UI changes

<!-- Required for any visible UI change: embedded images (before/after for an existing screen; for a new screen, say no previous screen exists and include its image). Label sample-data renders and illustrations. Remove this section only if nothing visible changed. -->

| Before | After |
| ------ | ----- |
|        |       |

## 4. Risk and rollback

- Risk: low | medium | high. Why: (paths, data, permissions, external calls touched)
- Human-only change (`humanOnlyPaths`, `package.json` scripts): none | yes (the AI cannot merge; a human runs `pr:merge`)
- Rollback: is `git revert <merge commit>` enough? If not, the order (save migration, flags, caches)

## 5. Verification and review verdicts

- verify: `<command run>` → exit 0. Last lines of output:

```
<last 5–10 lines of verify output, verbatim>
```

- Rework rounds:

The two blocks below are for human readers. The merge gate reads the records written by the reviewer/qa stop hook, not these blocks.

```
verdict: pass
blocking: 0
reviewed: <sha>
minor: 0
```

```
qa-verdict: pass
blocking: 0
reviewed: <sha>
unverified: 0
```

## 6. Concerns

-

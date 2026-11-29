## Intent check (A19)

- `run.ps1`, on PASS: when the approved plan comes from a live session, it emits `intent` with state `waiting`, the revision and the proof. It no longer emits the owner waiting event, and `end` carries `intent:"waiting"`.
- `loop.ps1` adds the phase `intent` (approved, then intent, then review, finished or planning).
- `-Action Intent -Revision n -Verdict met|not-met [-Text gap]` is allowed for the orchestrator or the owner, only in phase `intent` and only for the waiting revision.
  - `met` emits `intent` met, then owner `waiting` (with the proof) or `finished`, following the plan's ownerReview.
  - `not-met` needs one line of safe gap text. It emits `intent` not-met and `gap` (caughtBy `orchestrator`, passed: checks, reviewer, codex-review), and goes back to planning.
  - The next Propose binds an `INTENTFIX:` plan line `{gap}`. The runner checks that line against the event and gives the gap to the builder and tester.
  - Intent fixes per session are capped at maxRounds.

## Obstacle reports

- `Answer()` collects `^OBSTACLE: (.+)$` lines for the working roles and removes them from the answer before parsing.
- At the end of the run each line is screened with LessonText and deduplicated. `notes.cjs classify` decides global or project, and the line is filed as a proposed global note or a proposed project lesson with source `agent`.
- At most 3 per run, and they are listed in the report.
- Lines from the reviewer and the reviews are ignored. Any `PROPOSAL:` or `LESSON:` line from a working agent is ignored.

## Measurements

- `WriteMeasurement($outcome)` runs at the end of every run (PASS and STOP) and appends one JSON line to `.vibe-loop/measurements.jsonl`. When the file reaches 200 lines it is rotated to `measurements-1.jsonl`.
- `loop.ps1 SendBack` appends `{kind:"sent-back"}` for its session and revision.
- `loop.ps1 -Action Measurements [-Size s] [-Graph g]` prints at most 10 recent matching runs, one line each.
- The planner role and the skill read that output when choosing the size. The skill text is opus2's.

## Follow-ups from the live run

- L: AppendLesson returns the existing row when the same text is already there, in any state.
- M: a claims-only final review is logged as done.
- N: `package.json` of up to 16 KB is added to the scoped inputs.

Events are additive and requested from opus2 for EVENT-CONTRACT (A19 to A21). The viewer mark on the orchestrator node is opus4's.

# Intent check, obstacle reports and run measurements

Three additions to the plan, build, test and review loop, and one decision about what working agents may not do.

1. **Intent check.** A run whose checks, reviewer and final Codex review pass is not done yet. The orchestrator (the chat that wrote the plan) compares the result with the owner's original request and the plan's numbered criteria, using the proof bundle. It answers one question: is this what was asked? It does not review the code again; the reviewer stays the independent code review. The orchestrator records the verdict with `loop.ps1 -Action Intent`, bound to the session and revision.
   - **Met:** the run goes on to owner review, or finishes when owner review is off.
   - **Not met:** the orchestrator names the specific gap. The gap is recorded as a review gap caught by the orchestrator, and the next revision is a fix for that gap, like a send-back. In autonomous mode the orchestrator proposes and approves the fix itself, without asking the owner. Intent fixes per session are capped.

2. **Obstacle reports.** Builder, tester, investigator, specialist and scouts may end their output with `OBSTACLE: <fact>` lines. A line states a tool or environment problem the agent actually hit, such as a command that is not available or a file type it could not read. It says nothing about how code should be written. The runner sanitises each line and classifies it as project or global with the existing notes rule. It files the line as a proposed note that the owner sees at the end, never adopted automatically. There are at most three per run, and a repeat of an existing note is not filed again.

3. **Run measurements.** At the end of every run the runner appends one record to `.vibe-loop/measurements.jsonl`. The record holds:
   - the team size chosen and why;
   - helpers approved, asked for and run, per lead;
   - fix rounds used per lead;
   - which gate caught each problem;
   - rounds, calls, prompt characters and tokens when known;
   - the outcome.

   A send-back adds a record of its own. The file is capped and rotated. `loop.ps1 -Action Measurements` prints a short summary of recent runs of the same size and graph. The planner reads it when choosing the team size and says so in `teamReason`. Measurements are data, not lessons: they need no approval and only steer sizing within the existing caps.

**Decided non-goal.** Working agents do not write lessons or rules about code. A builder line such as `PROPOSAL:` or `LESSON:` is not filed. Learning still comes only from independent catches (reviews, checks, the owner, the orchestrator's intent check) and from proven checks.

Also in this feature, from the live Claude-engine smoke test:
- The same lesson text is never filed twice in one project.
- A final Codex review that raised only claims is logged as done, not failed.
- Workers get `package.json` when the project has a small one.

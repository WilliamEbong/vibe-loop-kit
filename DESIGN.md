# Vibe loop kit: build contract (v1)

One standard way to run plan, build, test, review and learn in every project, on both Claude Code and Codex.

## Principles

- Smallest thing that works. Plain files, PowerShell and the two CLIs. No new dependencies.
- One source for anything both tools use: role texts, checks, lessons, stop rules.
- Limits are enforced by a script counter, never by asking a model to count.
- The kit never commits, pushes, opens a PR, sends a message or edits rule files (CLAUDE.md, AGENTS.md outside its own marked block, agents, skills, hooks, settings).

## Layout and ownership

```text
vibe-loop-kit/
  DESIGN.md                      this contract
  README.md                      plain-English guide for a non-technical owner   [Codex]
  bootstrap.ps1                  installer                                        [Codex]
  roles/{planner,builder,tester,reviewer,investigator,specialist}.md   host-neutral role text, no frontmatter [Codex]
  templates/{lessons.md,checks.json,instruction-block.md}                          [Codex]
  codex/run.ps1                  Codex runner (the graph, for Codex)              [Codex]
  tests/bootstrap.tests.ps1      plain PowerShell self-checks                     [Codex]
  claude/headers/{planner,builder,tester,reviewer,investigator,specialist}.yml   agent frontmatter only, with the --- fences [Opus]
  claude/workflows/vibe-loop.js  the graph, for Claude Code                       [Opus]
  claude/USAGE.md                how to run it in Claude Code                     [Opus]
```

Each builder writes only the files tagged with its name.

## What a project gets

```text
<project>/
  .vibe-loop/lessons.md     project memory
  .vibe-loop/checks.json    the owner-confirmed finish line
  CLAUDE.md, AGENTS.md      one identical marked block each: <!-- vibe-loop:start v1 --> ... <!-- vibe-loop:end -->
  .claude/agents/vibe-{planner,builder,tester,reviewer,investigator,specialist}.md   when -AgentsScope project
  .claude/workflows/vibe-loop.js                               when -AgentsScope project
```

`bootstrap.ps1 -Project <path> [-AgentsScope project|user|none]` (default `project`; `user` targets `~/.claude/agents` and `~/.claude/workflows`).

- A Claude agent file is `claude/headers/<role>.yml` followed by `roles/<role>.md`. Each installed role uses the `vibe-` prefix.
- Idempotent: a second identical run changes zero bytes.
- Never overwrites: existing lessons, checks, or any file whose content differs and does not carry a recognised kit marker produce a conflict report and no write.
- Preserves all existing text, encoding and line endings in CLAUDE.md and AGENTS.md; creates them if missing.
- Refuses a drive root, the user's home folder, and paths that are reparse points. Handles paths with spaces.
- Proposes checks from what the project already has (package.json scripts, pyproject, and so on) under `proposedChecks`; only the owner moves them into `checks`.

## checks.json

```json
{"version":1,"sourcePaths":[],"testPaths":[],"checks":[],"proposedChecks":[],"maxRounds":3,"minutesPerCall":15,"minutesTotal":90}
```

A check is `{"id":"suite","exe":"npm","args":["test"],"expect":"exit 0"}`. Checks are run by the runner or the check step with an argument array, never by the builder, and never through shell evaluation. An agent cannot add or change a check. With no confirmed check, a run ends with SETUP NEEDED and a plain-language suggestion.

## The graph

```text
PLAN -> (BUILD || TEST) -> CHECK -> REVIEW -> PASS -> LESSON -> report
                             |         |
                             +--fail---+--> REVISE (builder only) -> CHECK ...
```

- PLAN runs once, reads `.vibe-loop/lessons.md` first and cites the lesson ids it used. In a Spec Kit project it consumes the existing spec, plan and tasks instead of re-planning.
- On the standard graph BUILD and TEST run in parallel from the same plan. TEST writes only under `testPaths`; BUILD never writes there.
- CHECK runs every confirmed check and records exit codes and output.
- REVIEW starts with fresh context and read-only access, sees the diff and check results, lists findings as file:line with proof and ends with `VERDICT: PASS` or `VERDICT: FAIL`. A PASS without command evidence is treated as FAIL.

## Stop contract

- PASS: every check passes, test files written by TEST are unchanged since (compare file hashes), review verdict is PASS.
- REVISE: a concrete failure remains and rounds remain. `maxRounds` counts the first attempt.
- STOP and ask the owner: rounds used up; the same failure two rounds running; a revision changed nothing; a test file was changed, deleted or skipped after TEST wrote it; a check is missing or cannot run; time limit reached; anything irreversible or outside the project is needed. The stop report says what failed, where the evidence is, and one decision the owner can make.
- No automatic restart, resume timer or scheduled retry.

## Lessons

`.vibe-loop/lessons.md` is a Markdown table: `ID | State | Applies when | Observation and next check | Evidence | Revisit when`.

- At most one new row per run, state `observed`, appended only after a PASS in which a real failure was found and then fixed. Evidence names the check id and what failed.
- Never append secrets, file contents or anything unrelated to the project.
- Only the owner changes a row to `approved`, edits or retires it.
- At 20 rows or 8 KB, stop appending and list rows proposed for retirement in the report.
- Wider rule ideas go in the final report as proposals. Rule files are never edited.

## v1.1 changes (from the first real trials; these override the sections above)

Why: in real runs a reviewer correctly found weak tests and the loop could only stop, and lesson rows built from fixed words taught the next planner nothing.

1. Revise routes by file. Findings in files under `testPaths` go to the tester, who revises tests only. All other findings and all check failures go to the builder, who still never writes under `testPaths`. Both may run in the same round when findings cover both. After a tester revision the test-file baseline is taken again. A revise round of either kind counts toward `maxRounds`. The builder editing tests remains a STOP.
2. Lesson rows carry meaning. A row's "Observation and next check" may include one short sentence from the reviewer or from the failing check describing what went wrong, passed through a sanitiser in the script: at most 200 characters, one line, no pipes or backticks, and rejected (fall back to the fixed wording) if it contains anything that looks like a secret (key or token patterns, long base64 or hex runs, `password`, `secret`, `token`, `api_key`, connection strings, email addresses, absolute paths outside the project).
3. A lesson is also written when a review FAIL was fixed in a later round, not only for check failures.
4. Rule proposals are kept. The reviewer may return up to two rule proposals per run. The script appends each as a row with state `proposed` (same sanitiser). The planner reads only `observed` and `approved` rows and must ignore `proposed` ones. The final report lists new proposals and tells the owner how to approve one ("approve L-007"), which the owner does by asking either assistant to change that row's state; only an owner request may do that. Caps: 20 `observed` plus `approved` rows, and 10 `proposed` rows; beyond a cap nothing is appended and the report says so.
5. Results start with a one-line plain-English summary, and say that reviewer notes do not block a PASS.
6. After a kit update the owner starts a new Claude Code session, because a saved workflow is loaded when the session starts.

## Adaptive routing

The planner records its graph, rationale and briefs for builder, tester and reviewer. Standard keeps the original parallel worker graph. Investigate-first adds one read-only evidence-gathering role before the workers. Its finding may open one specialist question. The tester can start while the specialist answers, and the builder consumes the finding. Both branches join before checks and fresh review. Only the script can schedule these handoffs.

Each run permits zero or one specialist consultation as configured by `maxSpecialistCalls` (default 1). Supported expertise is persistence, concurrency, compatibility and accessibility. A zero budget forwards the unresolved question to the builder. The roles and paths allowed to write remain those defined above.

The reviewer receives the actual route and evidence and can propose a conditional routing lesson within the existing proposal cap. Project lessons use the same owner approval flow across both hosts. Keep proposals advisory until approved. Report a skipped or useful handoff based on evidence; a successful run by itself cannot establish cost savings.

## Viewer (2026-11-27)

The local viewer (`viewer/`) shows one run on a black page. Every mark is a record from `events.jsonl` (`docs/EVENT-CONTRACT.md`); nothing is drawn for decoration.

- At rest: the task, the revision and its state (waiting for approval, running, passed, stopped), plan origin (default as drafted, adapted default with its changes, or scratch), changes since the previous revision, duties inside existing roles (not separate agents), the latest handoff, and the outcome with its evidence text.
- Graph: one node per role, columns follow the route, parallel work side by side in one column. The board is drawn like a night map. Each role is a small point of light: its type sets the hue (blue planner, cyan consultants, green workers, slate checks, teal judges), the outline shape and the size, and its state sits inside the outline (dashed while planned, a dot while waiting, a filled core when finished, a white core with a turning ring and a soft halo while working, a white square or X when stopped or failed, dots when it never ran). Light follows state: the working role glows and breathes, a finished role keeps a faint glow, a waiting role a steady one, and nothing else glows; planned outlines are dim. Checks is a narrow bar with a faint fill of its own colour. Lines are white hairlines added like light: faint while planned, a fine taper once something has moved, and a travelling light while it moves. Forward lines have no arrowheads; flow runs left to right. A handoff that skips roles on its own row arcs instead of running through them: above the row when it nests inside the returns there, otherwise under the labels; on a narrow screen both go on the left, and the one real run with two interleaved skips then has two square crossings (the only crossings the tests allow). Nothing covers anything else and no two lines cross; `window.__overlaps()` and `window.__crossings()` check it.
- Ambition (contract A10): when the proposal carries `ambition`, the approval rail adds "Ambition" (the lenses and why, or "No ambition lens" and why; what an expert would do, the starting material, the hard target and what judges it, only where present) and "Ambition ladder": rung 1 is what this revision does and what approval covers; rungs 2 and 3 read "Not approved: a possible next proposal" in muted text. Plain list items, no new marks, never graph nodes. Without `ambition` nothing is shown.
- Owner review (contract A11): after a pass the board ends in a "You" node, the one mark outside the agents' palette (a warm capsule), reached by a line from the last review. Its state is waiting for your review, accepted (a filled core) or sent back (a white cross, with your reason under it). A send-back is a return arc from You to the Planner, labelled "sent back". The Planner's label says how many lessons its plans used; its reveal and detail list them with their ids. "Learned from this run" in the rail says in plain words where each note was filed (project lessons or global notes, and from whom), asks for your OK with the exact "approve G-005" words only when a note needs it, lists proposed checks (each runs only after you confirm it) or why no check is possible, and names the gates that missed what you sent back.
- Autonomous runs (contracts A13 and A14): under the revision heading the rail says how the run goes, "Runs by itself" or "Waits for your go-ahead", and who started it: "Started by the assistant under your standing instruction" or "Approved by you"; an assistant start is never shown as your approval, and an older run that records neither says nothing. "Decisions made for you" lists the session log's decisions in order. At the end, "Needs you" collects what only you can do: a review waiting for you, lines held for you, notes that need your OK and proposed checks. A blocked run leads the rail with "Blocked": what was finished before it stopped, then what it needs. The whole session log is one folded list (time, kind in plain words, text). No session ids, contract numbers or file names on screen unless you need them to act.
- Lead agents (contracts A15 and A17): each helper the plan gives a lead, or that the lead ran, is a tiny point (4 to 5 px) on a circular orbit round the lead, in the lead's hue made lighter. Several share the orbit evenly spaced, turned to sit as far as they can from the lead's own lines. A working helper is brighter, has a faint glow and moves slowly round the orbit (one turn in 30 seconds). A finished one is a small ring of the same size, at rest in its slot. A failed one is a tiny cross. A planned one, before it runs, is a dotted ring like a planned role's outline ("Not run" in its tip if the run ended without it). So state reads from shape as well as brightness: a dotted ring, a filled glowing point, a ring, a cross. With reduced motion they all rest. The plan's `team.<lead>.scouts` sets how many sit on the orbit before the run; each `<lead>-scout-N` event takes slot N, so the count never changes when they start. A lead with no helpers has no orbit. The orbit ring is a hairline at low opacity, so the group reads at a glance. The layout keeps it clear: the lead's label sits outside it, and every other role, label and line keeps out of it, which `window.__orbits()` and the tests check every 5 degrees. Only the lead's own lines cross it, and a resting helper never sits on one. Helpers move with the lead when it is dragged. Hover or keyboard focus on a helper shows its brief and result, and click or Enter opens its detail. The review of a lead's work is a short bar across the lead's line to Checks: white while running or when it found problems, green when it passed, dotted when skipped, and in the line colour at low opacity while only planned (a lead whose team has `review` on); its fix rounds are in the line's title and the lead's detail. A planning call reads "Planning its work", a fix call "Fixing what its review found". The final Codex review is labelled "Overall review". "Learned from this run" adds tests and bans: "Now enforced by a test" with its before-and-after proof and the exact undo command, "Proposed ban" (needs your OK), "Kept as a note only" with the reason, set aside or removed; a gap says which gate caught it and which missed it. Your review leads with the proof (criteria and each check's result), the diff second. The outcome counts the model calls. With owner review off there is no You node. The plan rail's Team section says the size in plain words (for example "Medium: a few files or steps"), one line per lead (helpers, and whether it has its own review), the fix rounds, whether you review the result, and why the team differs from the size default.
- A return whose ends are on the main row and the lower row (right of the spine on a narrow screen) arcs on that side, so it never drops through the roles above it. Every other return arcs above.
- Demo replay (contract A16): when the events include a `demo` event, its text sits above the header as a plain line, full width, in the name colour over a hairline rule, for the whole replay. It adds no marks and no colour of its own and is never an activity line.
- Outputs and models: not drawn on the board. The reveal's meta line gives the model and the output count ("gpt-5-codex · 4 outputs"); the detail lists each output.
- Timeline: one row per role, starting with the role's symbol; a dotted rule until it has worked. Bars for working time in the type hue (white while open), a green dot or white X where a check run passed or failed, a hairline from a dot on the sender's row to a white dot on the recipient's for each handoff, a minute grid and a cursor at the latest event. Hovering a handoff lights its edge in the graph.
- Interaction: hover shows a role's short facts in a reveal that follows the pointer to the nearest spot clear of roles, labels and words (it may sit over a line); keyboard focus places it beside the role; it dims nothing, dimming belongs to selection; click, Enter or Space opens brief, duties, received items and history in the rail; Esc closes the detail; arrow keys move between roles; touch taps once to reveal, twice to open. Roles can be dragged anywhere on the board to get a better view and stay where they are dropped, with their lines following; neighbours are towed one hop and settle back. Double-click a role to put it back; Esc (with no detail open) or Reset layout in the header puts every role back. Reduced motion moves roles directly, without the spring.
- Lines: one smooth curve each with no corner (`window.__corners()`: bend radius at least 10 px). Text may sit over a line: labels have a black knock-out and edge words a black keyline. The line grammar below decides every shape.

### Line grammar

Shape carries meaning: a straight line is the main path, an S is a branch or a join, an arc is going back.

1. There is one direction of flow: left to right, or top to bottom on a narrow screen. Every line runs from the centre of one role to the centre of the next, under the roles; their black bodies hide the ends, so a line meets each outline on the role's centre axis. Forward lines leave and arrive along the flow.
2. Two roles on the same row are joined by a straight line.
3. A line that changes row is one S with a single turn half-way: its bends are set at half the distance between the two roles, the same for every line, so the two legs of a fork, and of a merge, mirror each other exactly. A line that skips a column follows the same rule.
4. Going back is one plain arc, never an S. It leaves and arrives at right angles to the flow and always sits on one side: above the main path, or to its left on a narrow screen. Its height is 48 px plus 16 px for each extra step, so a longer return sits outside a shorter one. Returns into the same role share its last stretch. A small open chevron at the middle of each return shows which way it goes; forward lines need none, the flow carries their direction.
5. An optional line has the shape of a forward line and differs only in its dash.
6. A skip (a forward line along its row that would pass over other roles) is one shallow bow with no inflection. It leaves and enters each end at a slant close to the flow, so it passes beside the end roles' labels, and goes just deep enough to clear every role and label it passes. It sits below the main path (right of it on a narrow screen), on the side away from the returns. A skip whose span interleaves with another line already on that side takes the other side, so no two skips cross. Where both sides are free, it takes the side where it fits more cleanly; on a narrow screen that is usually the side without labels. Bows are fitted shortest first, so a longer one goes round the shorter ones. A return between the main row and the lower row is the same kind of bow, on the lower side.
7. No line runs through a label where a clear placement exists. A label sits below its role (right of it on a narrow screen). If a line runs through it there, the label moves to the other side, which puts it above a role whose lines leave downwards. Only when lines cross both sides, as at a fork, does it stay and rely on its black knock-out. Skips and lower returns are then fitted round the labels. The page checks the real text boxes (`window.__overlaps()`) and the tests check estimated ones.
8. Apart from the skip bows, which are fitted to their labels, there is one curvature scale: no line is tuned on its own, and none uses an offset port or a straight lead-in.

Peers in one column share a position along the flow and sit at equal distances either side of the main path. Counts ("×2") sit on their own forward line at its midpoint, knocked out of it; a return's count sits just beside its chevron. Edge words are drawn above the lines with a black keyline, so a line never strikes through them; other words try the line first, then beside it. The rules come from the role positions as they are, so a role dragged somewhere else keeps them. `window.__grammar()` checks them.
- Self-improvement (contract A8, A9): the reveal shows the model its runner process used when the runner records one. A separate "Codex review" node follows Reviewer. Before it runs it reads "Independent review"; a skipped review stays dashed and reads "Skipped: <reason>"; findings show their count, and the handoff back is drawn. No subagent nodes are drawn. Notes the run filed are listed in the rail with their ID, scope (project or global notes) and state, or "Note not filed".

## Plain window (2026-11-28, opus3 spec)

The reader has never coded. `plain(M)` in `viewer/app.js` turns the model into everything a person reads at rest; `model()` is unchanged. At rest the window shows the header (the words "Vibe Loop", a short headline of the request, and one state chip), an optional demo banner and one status card: a heading, one sentence on what is happening now, the reason when there is one, any skipped review (always said, never hidden), and under "Say this in your chat" a quoted sentence with a Copy button and a muted line saying which chat. Everything else sits in closed native `<details>`: Your request, The plan, What happened, What it learned, Technical details. Raw runner text appears only in Technical details. Node labels are the agent name and one status word. Every Codex review, final or not, is called "Second review", and the Checks node is "Test run". Times are local h:mm. The connection is shown only when it is lost. The word tables (`STOPS`, `SETUPS`, `SKIPS`, `ROLE_LINE`) are exported and checked against every `throw` in `codex/run.ps1`.

## Session-mode fixes from real runs (2026-12-01)

- Next restarts a stopped viewer on its saved address, as Status does. Wait's peeks never start one.
- An agent waiting on a long job of its own reports it with `-Action Working -Node <id> -Minutes <1-60> -Text <what>`. The kit does not nudge it as quiet until that time has passed (plus a minute), and nudges as usual after that. A later report moves the time again.
- When the shared Playwright browser is busy or its MCP tools fail, an agent never copies the browser profile or scripts around it. It logs a blocker, leads its report with the OBSTACLE line, asks the orchestrator and does the work that needs no browser. The orchestrator tells it to wait for the agent holding the browser, or to go on without it and name the check it could not run.
- When a fix round changes an agent's output (its files and report hash differ from its last done), every done agent whose `after` lists it is sent back in the same round with a findings file that names the change. Agents that do not follow it are left alone.
- A failed check goes to the agent that owns the file it names. The finding lists the paths in the check's output first and the check's own command last, and a bare file name or a shortened path is matched against the files each agent owns.
- Standard skills. Every session-mode plan decides on each standard skill: the kit's default list is `templates/standard-skills.json` (ponytail, Spec Kit, graphify), and an owner may keep a list of their own in `standard-skills.json` in the global notes folder (`VIBE_LOOP_HOME`), which replaces it. Each entry has a `key`, a `name` and a `find` list: skill folder names (user or project `.claude/skills` or `.agents/skills`), `plugin:<name>` (enabled in the user's Claude settings) or `command:<exe>` (on PATH). The kit finds which are installed itself (`-Action Skills` lists them). Propose needs one key per standard skill, `"use"` or `"skip: <reason>"`; it refuses "use" for a skill it did not find and "skip: not installed" for one it found. `others` may be empty and accepts plugin skill names with a colon. Every brief lists the choices, and audit R23 flags an agent whose SKILLS line names none of the skills the plan said to use.
- Criteria are read literally by the final review, so the planning step asks for exact file names and counts. Propose prints a warning (it still records the proposal) when the criteria use words such as "etc.", "as needed", "properly", "relevant", "various", "some …", "full …", "complete …" or "its id".
- Audit R9 tells sessions apart by their ids (host and Claude session id), not by their titles, so a revision on a smaller graph, whose session titles change, does not report "a different session took over".
- A reviewer may add findings after its failure was routed and the next round has started. A late `ReviewerVerdict -Verdict fail` is recorded as a `gate` event of the earlier round with `late: true`, and its findings are routed in the round under way. They are appended to a findings file the agent has not received yet, or sent as a new `-late` file. A late pass is still refused.
- Stale output. `checks.json` may declare `artifacts`: `[{"output": "<built folder or file>", "source": "<its source>"}]` (new projects get an empty list). The Checks gate fails when the output is missing or its newest file is older than the newest source file, and the finding names both files, so it goes to the agent that owns the output. Session mode only; background mode runs only the confirmed checks.
- Round limit. When the round limit stops a run and the findings belong to one or two agents of a larger graph, the kit saves a smaller graph `<graph id>-fix` with only those agents (same node ids, `after` lists cut to each other) and a findings file, and records them on the `end` event (`fixGraph`, `fixNodes`, `fixFindings`). Next then returns `propose` with that graph and file instead of `stopped`; the orchestrator proposes the fix revision on it, and the same sessions take the fix (global note G-006).
- Worktree per agent (the orchestrator's choice). A graph node may carry `worktree: true`, allowed only when the project folder is the root of a git repository. Its `open` action has `worktree: true` and the orchestrator opens that session with `use_worktree: true`; the agent registers from its worktree (the kit records the folder and branch) and commits its own paths on its branch, the one commit an agent makes. At the node's Review and NodeDone, so before any agent that follows it gets its go and again in every fix round, the kit merges the branch's new commits into the project folder: for each file changed on the branch since the last merge it takes the branch's copy when the project's copy has not changed since then, and writes working files only (`git restore --worktree`), with no commit or index change in the project. A file changed on both sides is a conflict: nothing is written, a `merge` event records it, and the node gets a finding; the node settles the file on its branch and the kit then takes its copy. Uncommitted work in the worktree is refused. The default stays the shared project folder.
- Reviews converge. A node review's FINDING must name the numbered acceptance criterion it breaks ("criterion <n>"); one that names none is recorded as a note and does not block. After the first review in a round, the next review is told to verify the earlier findings and reads only the changes since the last review (the kit keeps a copy of the files each review read); a new finding on a file unchanged since then is a note. The final review is unchanged.
- Lean loop (2026-12-03, `build-docs/lean/`). Defaults: no per-agent review (a project graph node may set `review: true` with `risk`), no reviewer session (a project graph may add a `reviewer` object), no intent step in session mode: after the checks, one final Codex review whose prompt holds the intent question. Its findings block only with a criterion or a quote of the task and a `path:line` or `visible:` place (`FinalFindingBlocks`); others are notes. A later final review verifies the last failed one's findings against a snapshot of the files it read (`reviewed-r<n>\final-review-r<k>-1`). At `maxRounds` (template default 2) `FinishRun` sends the run to the owner with `open-findings.md` instead of a new round. Propose no longer refuses a smaller team or missing skills; it warns when numbered criteria outnumber the owner's sentences by more than two. NodeDone no longer requires SKILLS, CHECK or helper records. Briefs use `roles/lead.md` (plus `custom.md` for custom kinds) and stay near 3,000 characters plus the task and criteria. Begin takes `-Display none|image|live`, stored in the session manifest; `image` writes `graph.svg` at Propose (`GraphSvg`), `none` starts no viewer. Each run's measurement adds `agentMinutes`, `sessions`, `reviewCalls` and `tokens` (input, cache write, cache read, output, from the transcripts, one count per message id); the audit prints RUN lines against the last comparable run. The bullets below that describe teamCut, per-agent reviews by default, R23 or the intent step are superseded.
- Right-sized teams. The orchestrator picks the smallest graph and size that cover the request. A small plan may leave out the reviewer session (`reviewer: false` in a saved graph, refused above size small): one agent, the checks and the final Codex review, which then follows the checks directly; audit R10 checks the gates the plan has. Every criterion traces to the owner's request; anything else goes in the proposal's `later` list (up to 10 lines), shown under "Later" in plan.md and never run. Within the chosen size, a cut below its defaults still needs `teamCut.ownerWords`.
- Helpers are optional. A node's helper number is how many Sonnet helpers it may use; none are required. NodeDone refuses only a helper started and not finished, or more finished helpers than the session's transcript shows. `-State none` is accepted for any node, and audit R3 is NOT MET only for records the transcript does not back.
- Where the time went. For each agent the kit adds up the minutes waiting for its go, in its Codex reviews and working (the rest up to its last done). The audit prints one TIME line per agent, the measurement record carries `minutes`, and `-Action Measurements` shows them. A proposal may set `minutesBudget` (above 0, at most 1440); once the run passes it, `Next` returns a `warning` and logs it once as held.
- Slow jobs off the critical path. An agent that others follow may publish its output early with `-Action Ready -Node <id> -Text <what is final>` (a `ready` event with its work hash); the agents that list it in `after` then get their go before its review ends. If its output changes before its NodeDone, the done or working agents that follow it are sent back, as after a fix. The planning step tells the orchestrator to give long machine jobs to an early agent that reports `Working` while they run.
- Time budget. In session mode Propose sets a budget unless the plan gives one: the budget fraction times the elapsed minutes of the last comparable run in `measurements.jsonl` (same graph id, else same size; runs now record `elapsedMinutes`). The fraction is `budgetFraction` in checks.json, else in `settings.json` in the global notes folder, else 1 (no cut); it must be above 0 and at most 1. With no comparable run there is no budget. A plan's `minutesBudget` above the computed budget needs `budgetReason`. The proposal event carries `budget` {minutes, source, fraction, lastRun, agents (each agent's share of the last run, times the fraction), reason}; plan.md and the viewer's plan section show it. Next warns once at half and once past all of it. The audit prints each agent's minutes against its share and a BUDGET line for the whole run (over or within), and Measurements prints budget and took. When the critical path of the graph, timed by the last comparable run (or the project's median per agent) plus the time that run spent after its agents finished, is longer than the budget, Propose says so and names a small plan; the orchestrator decides.

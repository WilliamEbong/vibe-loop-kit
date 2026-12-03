STATUS: FINAL

# Session-agents contract (controller, 2026-11-30)

Implements REQUIREMENTS.md D1 to D11. Everything here is additive to `docs/EVENT-CONTRACT.md` (A1 to A23 stay true);
it is recorded there as A24. Events still carry `kind`; the viewer ignores kinds and fields it does not know.
Paths below: `<kit>` is the installed kit folder, `<project>` the project, `<S>` the 32-hex graph session id,
`<live>` = `%TEMP%\vibe-graph-<S>`, `<sf>` = `<project>\.vibe-loop\sessions\<S>`.

## 0. Lean loop amendments (2026-12-03, `specs/lean-loop/spec.md`)

These override the sections below where they differ.
- Graph: node `review` defaults to false and is honoured only with `risk` (one line) in a project graph; built-in and
  catalog graphs carry no per-agent review and no reviewer. A reviewer session exists only for a project graph with a
  `reviewer` object. `reviewer: false` is no longer needed. `gates` is `checks, final-review, owner` (plus `reviewer`).
- Propose: `skills` is optional; no teamCut refusal in session mode; a warning when numbered criteria exceed the
  owner's sentences by more than two.
- NodeDone needs a non-empty report only (no SKILLS, CHECK or helper-record checks).
- Final review: prompt holds the intent question; protocol `$FinalProtocol`; findings without a criterion or quoted
  task words, or without a `path:line` / `visible:` place, become notes. Round k>1 after a failed final review diffs
  against that review's snapshot and verifies only its findings. At `maxRounds` the findings are written to
  `<sf>\r<n>\open-findings.md` and the run goes to the owner (`owner` waiting with `openFindings`, then `end` HELD).
  A pass emits `owner` waiting (or `end` PASS with ownerReview off). No `intent` event in session mode.
- Begin requires `-Display none|image|live`, stored as `display` in `<live>\session.json`; only `live` starts the viewer;
  `image` writes `<sf>\graph.svg` at Propose and prints `Graph picture: <path>`.
- Measurement record adds `agentMinutes`, `sessions`, `reviewCalls`, `tokens {input, cacheWrite, cacheRead, output}`,
  `tokenTranscripts`; Audit prints NOTE, OPEN, TIME, BUDGET and two RUN lines.

## 1. Two run modes (D1)

- **Session mode** (`"run":"session"` in the proposal). The orchestrator chat opens every agent node as a real
  Claude Code session (`start_session`, Opus, `use_worktree: false`). The kit never starts a model itself except
  Codex for reviews. This is the mode for the Claude desktop app.
- **Background mode** (no `run` key, or `"run":"background"`). The old script runner (`start.ps1` -> `codex/run.ps1`),
  for hosts that cannot open sessions. Unchanged and not extended. Status (`run` and `runNote` fields), plan.md and the window say plainly:
  "Background mode: the kit's script runs the agents as one-shot calls; they are not sessions."

## 2. Graph file (D3)

One JSON form for the two built-in shapes, catalog drafts and project-saved custom graphs.

```json
{
  "id": "site-with-visuals",
  "label": "Site with a visual design agent",
  "source": "project",
  "reason": "No default has a visual design step; the request needs generated images.",
  "defaultId": "",
  "nodes": [
    {"id": "designer", "kind": "visual-design", "label": "Visual designer",
     "job": "Make the hero image set and the colour tokens.", "paths": ["assets", "src/styles"],
     "helpers": 1, "review": true, "after": []},
    {"id": "builder", "kind": "builder", "label": "Builder",
     "job": "Build the pages using the designer's tokens.", "paths": ["src/pages"],
     "helpers": 1, "review": true, "after": ["designer"]},
    {"id": "tester", "kind": "tester", "label": "Tester",
     "job": "Write the page tests.", "paths": ["test"], "helpers": 1, "review": true, "after": []}
  ],
  "reviewer": {"job": "Judge the proof against the criteria.", "helpers": 0}
}
```

Rules (checked by `SaveGraph` and by `Propose`):
- `id`: `^[a-z0-9]+(-[a-z0-9]+)*$`, at most 40 characters. `label`: one line of safe text, at most 60.
- `source`: `built-in` | `catalog` | `project`. `reason` is required for `project` (one line, at most 300): why no
  default fitted. `defaultId` is set for `catalog` and may be set for a project graph adapted from a default.
- `nodes`: 1 to 8. Node `id` as graph `id` but at most 30, unique, and not one of the reserved gate ids
  `reviewer orchestrator owner checks final-review intent planner you codex-review constructor`. `kind` is free (`^[a-z0-9]+(-[a-z0-9]+)*$`): custom kinds
  such as `visual-design` are allowed. `label` at most 40. `job` one line of safe text (paths allowed), at most 600.
- `paths`: project-relative folders or files the node owns (forward or back slashes, no `..`, no drive, not under
  `.vibe-loop .git .claude .codex .agents .specify`). Two nodes may not own the same path or one inside another.
  An empty list means the node writes no project files (an investigator); it still writes its report (section 5).
  Built-ins and catalog drafts leave `paths` empty for builder and tester; `Propose` fills them from checks.json
  `sourcePaths` (builder kinds) and `testPaths` (tester kinds) and refuses when those are empty.
- `helpers`: 0 to 5, the Sonnet helpers the node is expected to use. `review`: the node's own Codex review.
- `after`: node ids that must be done before this node is opened. Must exist; no cycles.
- `reviewer` (optional): the whole-job reviewer gate's job and helpers. Defaults: built-in reviewer job, helpers
  from the size row.
- The fixed gates are not in the file: checks, reviewer, final Codex review, intent check, owner review. The kit
  adds them as `gates: ["checks","reviewer","final-review","intent","owner"]` on the normalised graph.

Where graphs come from:
- Built-in: `node <kit>/defaults/catalog.cjs graph standard|investigate-first`.
  `standard` = builder + tester (parallel). `investigate-first` = investigator (paths `[]`), then builder and
  tester `after` it.
- Catalog draft: `node <kit>/defaults/catalog.cjs graph <catalog-id>` prints the recipe as a graph
  (`source: "catalog"`, `defaultId`): the route gives the nodes, the work order gives `after`
  (build-first: tester after builder; test-first: builder after tester), the recipe's briefs give `job`,
  its team gives `helpers` and `review`.
- Project: `loop.ps1 -Action SaveGraph -Project P -GraphFile <file>` validates and writes
  `<project>\.vibe-loop\graphs\<id>.json` (`source` forced to `project`). Saved graphs are reused by id on later runs.

Proposal key `graph` in session mode: `standard`, `investigate-first`, `catalog:<catalog-id>` or a saved project
graph id. The normalised graph (paths and helpers filled, `gates` added) is written into `plan-<n>.txt` as a
`GRAPH:` line beside `RUN: session`, so `planHash` binds it. Approve also refuses when a project graph file changed
after Propose ("Graph changed. Propose again.").

## 3. Team size and reductions (D10, I5)

Helpers per node default from the size row (A17): builder-kind and any custom kind use the builder column,
tester kinds the tester column, investigator the builder column, the reviewer gate the reviewer column. Every
node's `review` defaults to on. A proposal or graph that sets any node below its size default, or turns a review
off, is refused unless the proposal carries `"teamCut": {"ownerWords": "<William's own words asking for it>"}`
(one line, at most 300). The words are logged as a decision and shown on the proposal event. `teamReason` alone no
longer permits a cut, in either mode. Raising helpers needs no words.

## 4. loop.ps1 actions

All take `-Project P -Session S` (S is the graph session id). Output is plain text unless stated; failures throw
with one plain sentence. "Agent" actions are run by the agent session itself from its Bash or PowerShell tool;
the brief gives the exact lines.

| Action | Who | Arguments | Effect and output |
|---|---|---|---|
| `Begin`, `Propose`, `Approve` | orchestrator | as today; Propose reads `run`, `graph`, `teamCut` | Session-mode Propose needs `task`, `criteria`, `reason`, `graph`; `builder`/`tester`/`reviewer`/`workOrder`/`allowSpecialist` are not used. Session-mode Approve starts nothing: it snapshots the baseline, writes every brief file, emits a `node` event (`waiting`) per node, and prints the `Next` JSON. |
| `SaveGraph` | orchestrator | `-GraphFile F` (no session needed) | Validates, saves `.vibe-loop\graphs\<id>.json`, prints its path. |
| `Next` | orchestrator | | JSON `{session, revision, round, state, actions:[...]}` (below). Emits `stalled` when a node has gone quiet. |
| `Wait` | orchestrator | `-Seconds N` | Session mode: returns when `Next` has an action other than `wait`, or after N s; prints the `Next` JSON. |
| `Register` | agent | `-Node N -Name "<session name>"` | Records the session for the node: name, `CLAUDE_CODE_SESSION_ID`, `CLAUDE_CODE_HOST_SESSION_ID`, transcript path (found by id under `~\.claude\projects`). Refused when the node already has a different session, unless that node is `stalled`: fix rounds go to the same session. |
| `Helper` | agent | `-Node N -Helper <id> -State started\|finished -Text "<job>"`, or `-State none -Text "<reason>"` | Records a helper start, finish, or the reason for using none. |
| `Review` | agent | `-Node N` | The kit runs Codex on the node's changes (section 6), records it, and prints the verdict, each finding, and what to do next ("Fix these, then run Review again" / "Run NodeDone"). |
| `NodeDone` | agent | `-Node N [-Text "<one-line summary>"] [-Test <test file>]` | Refused unless: the node's report file exists; a review record for the current fix round says pass, held or unavailable (or review is off); helpers finished >= expected, or a `none` reason exists; no helper is still started. `-Test` names a test the agent added for a finding: the kit proves it (section 7). |
| `ReviewerVerdict` | reviewer agent | `-Verdict pass\|fail -TextFile F` | Only after a passing `Checks` in this round. `fail` needs findings as `FINDING: path:line - problem` lines. Same helper rules as NodeDone. |
| `Checks` | orchestrator | | The kit runs every confirmed check and every active ban, records output files, prints pass or the failures. |
| `FinalReview` | orchestrator | | Only after reviewer pass. The kit runs the final Codex review of the whole change. Pass emits `end` PASS and `intent` waiting (A21 continues as today). |
| `Intent`, `Accept`, `SendBack`, `Status`, `Log`, `Handoff`, `Undo`, `Measurements` | as today | | Status gains `run` and `nodes`. Log accepts paths (D11, section 9). |
| `Audit` | anyone | | Prints each required behaviour met or not met from the records (section 8). Exit 0 when all met, 1 otherwise. |

### Next actions

Each action: `{"do":..., "node":..., "label":..., "say": "<one plain sentence>", ...}`. Values of `do`:
- `open`: open a session. Fields `name` (session name to use, `VL <graph label>: <node label>`, shortened),
  `brief` (absolute path), `model: "opus"`, `prompt` (the exact first message: "Read <brief> and do what it says.").
- `send`: message the node's existing session. Fields `session` (its name), `hostId` (its `local_...` id when
  registered), `file` (findings file), `prompt` (exact text to send).
- `wait`: nothing to do for this node now. Field `checkAfterSeconds`.
- `nudge`: the node has been quiet for `stallMinutes`; send `prompt` to its session (attempt 1).
- `report-stall`: still quiet after a nudge (attempt 2); tell the owner. The kit has already logged a blocker and
  raised the notification.
- `checks`, `final-review`: run the kit command in `command`.
- `intent`: do the intent check, then `-Action Intent`. `wait-owner`: nothing until the owner answers.
- `propose`: planning. `approve`: a proposal waits. `finished`, `stopped`: report to the owner.
Every action that runs a kit command carries `command`: the exact PowerShell line.

Order the kit decides (changed after FINAL, orchestrator's decision: the desktop app may refuse `start_session` on a
turn started by a timer or another session, so every session is opened on the owner's own turn):
- The first `Next` (printed by Approve) returns `open` for EVERY agent node and the reviewer, in one batch. Each
  action carries `go`: `true` for a node with nothing to wait for, `false` for a node with `after` and for the
  reviewer. A `go: false` node's brief says to register and then do nothing until the kit's go message. In a later
  revision a node that already has a session gets `send` with its new brief instead of `open`.
- Later steps are only `send`: the go message (`go: true`) when a node's `after` are all done, or for the reviewer
  when every node is done and the checks passed in that round; findings in fix rounds; nudges. No later step opens
  a session. If an `open` was refused, the node never registers and Next keeps nudging with "open it again with the
  same brief".
- Kit actions run for a node only after its go (Helper, Review, NodeDone, ReviewerVerdict refuse before it).
- When every node is done: `checks`; then the reviewer's go; then `final-review`; then `intent`; then `wait-owner`.
A failed gate (checks, reviewer, final review) starts the next whole-job round: each finding goes to the node that
owns the path it names (no path named, or an unowned path: the first node in graph order), as a `send` to that
node's existing session with a findings file; those nodes return to `fixing` and must pass Review and NodeDone again.
At `maxRounds` whole-job rounds the run ends `STOP`.

## 5. Agent brief file (D4)

Written by the kit at Approve to `<sf>\briefs\<node>.md` (the reviewer's is `reviewer.md`). Rewritten for each
revision. Sections, in order:
1. `# <label>`: one line saying it is an Opus lead in a Vibe Loop run, node id, session name to register with.
2. `## Your job`: the node's `job`; the task; the acceptance criteria.
2b. `## How you work`: the text of `<kit>\roles\lead.md`, then `<kit>\roles\<kind>.md` for builder, tester,
   investigator, specialist or reviewer, else `<kit>\roles\custom.md` (added after FINAL, at the
   instructions agent's request).
3. `## Your paths`: the paths it owns; the report file it must write: `<sf>\reports\<node>.md` (what was done, what
   was checked, what is left). Upstream reports to read first (from `after`).
4. `## Do not cover`: every other node's paths and job, one line each; "do not edit files you do not own".
5. `## Helpers`: "Use at least N Sonnet helpers (Agent tool, model sonnet) for wide reading, each with an objective,
   an output format, its tools and a do-not-cover line." Exact Helper start/finish lines, and the `-State none` line.
6. `## Review and done`: exact `Review` and `NodeDone` lines; "fix every finding you confirm and run Review again".
7. `## Fix rounds`: "Findings may arrive later as a message naming a findings file. Fix them in this same session,
   then Review and NodeDone again."
8. `## Rules`: no commits, no pushes, no messages to people; purchases, posts and sends only drafted (R22);
   `-Action Log -Kind tried|blocker` for obstacles.
Every command line is complete: kit path, project, session id and node id filled in, ready to paste.

## 6. Kit-run Codex reviews (D2, D6)

- Command: `codex exec --ephemeral --disable shell_tool --disable unified_exec --ignore-user-config
  --skip-git-repo-check -s read-only -C <project> -o <out> -`, prompt on stdin (same as run.ps1). `codex.exe`, else the
  npm shim's `codex.js` through node. `VIBE_LOOP_CODEX_REVIEW=off`, no CLI, a non-zero exit, a timeout
  (`minutesPerCall`) or no single last `VERDICT:` line give state `unavailable` with the reason.
- Diff: the node's paths (final review: all node paths) against the baseline snapshot taken at Approve
  (`<live>\baseline\`), with `git diff --no-index` when git exists, else the whole new text of each changed file.
- Prompt protocol as A9: `FINDING: <path>:<line> - <problem>`, `BAN: <regex> :: <message>`, last line
  `VERDICT: PASS|REVISE`. Recent review gaps (GapNote) are appended.
- Record: `<sf>\reviews\<node>-r<round>-<n>.json`:
  `{node, round, n, state, findings[], bans[], process:{exe, args, pid, startUtc, endUtc, exit, outFile, outSha256}}`
  plus the answer text beside it (`.md`). `final-review` uses node id `final-review`.
- Per-node rounds: within one whole-job round a node gets `fixRounds + 1` reviews; a REVISE on the last one is
  `held` (findings kept for the owner, shown in the window and the audit).

## 7. Learning from the new steps (D8)

Same files and formats as the runner:
- Every non-pass node review, failed check, ban hit, reviewer fail and final-review finding adds a gap row to
  `.vibe-loop\review-gaps.md` and a `gap` event (`caughtBy` = `<node>-review`, `checks`, `bans`, `reviewer`,
  `final-review`; `passed` = the gates that let it through).
- `BAN:` lines from any Codex review are proven: the pattern must match the reviewed text when it was found and match
  nothing in scope when the node is next done (or the final review passes). Proven: saved to `bans.json` `on`
  (`learned` event `adopted`, `B-nnn`). Unproven: `proposed`. Active bans run in every `Checks`.
- `NodeDone -Test <file>`: the kit copies the project to a temp folder, puts back the node's files as they were when
  the finding was raised (saved at that review), runs the confirmed checks there with the new test (must fail),
  then runs them in the project (must pass). Proven: `learned` test `adopted` (`T-nnn`); else `note-only`.
- Owner fixes (`ownerFix`) are filed at Approve of the fix revision as today (lesson, global note, proposed check).
- Measurements: one A23 record when the run ends; helpers are counted from helper records.

## 8. Audit (D9)

`loop.ps1 -Action Audit -Project P -Session S [-Revision R]` prints one line per behaviour,
`MET     <id> <plain sentence>: <evidence>` or `NOT MET <id> <plain sentence>: <what is missing>`:
- R2 each node has a registered session; its transcript is found and its model is Opus (from the transcript's
  `message.model`), else "model not confirmed".
- R3 each node's helpers: real Sonnet subagent calls counted in the session transcript (Agent/Task `tool_use`
  with a result whose `toolUseResult.resolvedModel` is a Sonnet model, or `input.model` sonnet). When the
  transcript cannot be found the helper records are counted and labelled "self-reported". Fewer than expected
  with no `none` reason fails.
- R4, R9 each node with review on has a kit-run review record with process evidence; R9 also needs at least one
  finding that went back and was followed by a pass in the same registered session.
- R5 no team cut, or a cut with owner words. R7 graph source (project graph file present when custom).
- R10 checks, reviewer, final review records in that order in the last round; a failed gate that looped back.
- R11 intent verdict recorded. R12 owner state (accepted, sent back, waiting, or owner review off).
- R13 learning filed (gaps, learned items) when any review found something. R15 plan.md and log.md present.
- R17 every stall was nudged and, when repeated, reported.
A behaviour skipped without a recorded reason is NOT MET.

## 9. Log and I3 (D11)

- `-Action Log` accepts file names, paths and links up to 2000 characters (longer text is cut, newlines become
  spaces). It still refuses text holding a credential or secret, and control characters are replaced.
- Background mode: the lead's planning call is logged as "<role> planned in N s" and the event says "Planned in N s";
  only the lead's work call says "finished".

## 10. New events (D12 needs every field)

All also carry `utc`. `node` and `round` are the graph node id and whole-job round (1-based).

| kind | fields |
|---|---|
| `proposal` (extra) | `run: "session"`, `graph` (id string), `graphSpec` (normalised graph: `id, label, source, defaultId, reason, nodes[], reviewer, gates[]`), `teamCut` (`{ownerWords}` or absent) |
| `approved` (extra) | `run: "session"` |
| `node` | `node`, `nodeKind`, `label`, `state` (`waiting` not opened yet, `opening` the orchestrator was told to open it or send to it, `working`, `reviewing`, `fixing`, `done`, `stalled`), `session` (session name, `""` until registered), `hostId` (`local_...` or `""`), `round`, `text` (plain sentence). Optional: `registered: true` with `claudeSessionId`, `transcript` (path or `""`) and `source` (`transcript` / `self-reported`) on the registration event; `sent` (the orchestrator has been told); `briefed: true` on the first-batch event; `go: true` on the event that started the node's work (a node that waits shows `waiting` until then); `file` and `findings` on `fixing` (the findings file sent back) |
| `helper` | `node`, `helper` (agent's own id), `state` (`started` / `finished` / `none`), `job` (one line), `model: "sonnet"`, `source` (`self-reported`; the audit may confirm it later), `text` |
| `review` | `node` (or `final-review`), `round`, `n` (review number in the round), `state` (`running` / `pass` / `revise` / `held` / `unavailable`), `findings` (at most 20 short lines), `file` (record path), `text` |
| `gate` | `gate` (`checks` / `bans` / `reviewer` / `final-review`), `state` (`running` / `pass` / `fail` / `unavailable`), `round`, `findings` (at most 20), `file`, `text` |
| `stalled` (extra) | `node`, `attempt` 1 or 2, `text` (role is also set to the node id for older viewers) |
| `end` (extra) | `run: "session"`; PASS is followed by `intent` waiting as A21 |

`gap`, `learned`, `log`, `intent`, `owner` are unchanged. The viewer draws the nodes from `graphSpec`, each node's
`session` name and latest `state`, helpers only from `helper` events, and the gates from `gate`/`review` events.

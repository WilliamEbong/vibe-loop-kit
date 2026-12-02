# Event contract

Single description of the files the controller (`loop.ps1`), the launcher (`start.ps1`) and the runner (`codex/run.ps1`) write and the viewer (`viewer/server.cjs`, `viewer/app.js`) reads. Written from the code as of 2026-11-27. Changes are additive: record them here, in the "Additions" section, before code changes. ## Session directory

`%TEMP%\vibe-graph-<session>\`, where `<session>` is 32 lowercase hex characters (`[guid]::NewGuid().ToString('N')`). Created by `loop.ps1` on the first `Begin` or `Propose` without `-Session`. Must sit in TEMP, outside the project, and must not be a reparse point (`loop.ps1`, `start.ps1`). One directory per chat; two chats never share one.

| File | Writer | Content | Readers |
|---|---|---|---|
| `session.json` | loop.ps1, once | `{"project": "<full path>", "engine": "codex"\|"claude"}` | loop.ps1 refuses a call whose project or engine differs |
| `control.lock` | loop.ps1 | empty; opened exclusively for the whole call (serialises Propose/Approve/Status of one session) | loop.ps1 |
| `events.jsonl` | loop.ps1 (append), run.ps1 (append stream, opened `Append` with share `Read`) | one compact JSON object per line, UTF-8 without BOM, `\r\n` line ends | server.cjs, run.ps1 (approval re-check) |
| `plan-<n>.txt` | loop.ps1 on Propose revision n | acceptance criteria, newline, `ROUTE: {compact JSON}` with `graph, workOrder, allowSpecialist, reason, builder, tester, reviewer` | run.ps1 via start.ps1 `-ApprovedPlan` |
| `ready` | server.cjs on listen | the viewer URL `http://127.0.0.1:<port>/<48 hex>/`; deleted by the server on exit if unchanged | start.ps1 (reuses a live server when `GET <url>events` answers within 1.5 s) |
| `viewer.json` | server.cjs on listen | `{"port":<int>,"prefix":"/<48 hex>/"}`, kept after exit (A3) | server.cjs on restart |
| `opened` | start.ps1, created (CreateNew) by the one call that opens the window for the session | empty; while it exists start.ps1 never opens another tab for this session and prints the link instead | start.ps1 |
| `visited` | server.cjs, at most every 2 s while a page polls `events` | time of the latest poll | demo.ps1 (stops about 90 s after the window closes) |
| `running` | start.ps1 before an approved run | PID of the start.ps1 process | server.cjs (liveness) |
| `done` | start.ps1 after the run (exit code) or server.cjs (`interrupted` when the `running` PID is gone) | text | server.cjs |
| `cancel` | tests / cleanup | any text | server.cjs closes within 3 s |

## Events

Common rule: `kind` is always present. The viewer ignores unknown kinds and unknown fields. Order is append order; the viewer replays the array from the start.

Written by `loop.ps1` (fields in this order):

| kind | When | Fields |
|---|---|---|
| `working` | `Begin` (new session with a task) | `role:"planner"`, `text:<task>` |
| `done` | first `Propose` after a `Begin` | `role:"planner"`, `text:"Proposal ready for review."` |
| `proposal` | every successful `Propose` | `revision` (int, previous + 1, first is 1), `task`, `text` (criteria), `checksHash` (SHA256 of `.vibe-loop/checks.json`), `planHash` (SHA256 of `plan-<revision>.txt`), `graph` (`standard`\|`investigate-first`), `workOrder` (`parallel`\|`test-first`\|`build-first`), `allowSpecialist` (bool; forced false for `standard` or `maxSpecialistCalls:0`), `reason`, `builder`, `tester`, `reviewer` |
| `approved` | `Approve` | `revision`, `text:"Approved revision <n>"` |

Written by `codex/run.ps1` `Live` (every event carries all of): `kind, role, text, from, to, graph, status, round, utc` (empty strings when unused; `round` int, `utc` ISO 8601).

| kind | Meaning | Notable fields |
|---|---|---|
| `start` | runner opened the stream | `text`=task |
| `route` | route read from the approved plan (or from the planner in legacy runs) | `role:"planner"`, `text`=reason, `graph`, plus `workOrder, allowSpecialist, builder, tester, reviewer` |
| `working` | a role or the checks step began | `role` (`investigator, specialist, builder, tester, reviewer, checks`), `text`=brief or `Running <check id>.` |
| `done` | a role call or check finished | `role` (role label), `text` |
| `handoff` | work moved between roles | `from`, `to` (`planner, investigator, specialist, builder, tester, checks, reviewer`), `text` |
| `end` | runner finished (always, from `finally`) | `status`: `PASS`\|`STOP`\|`SETUP NEEDED`, `text`=report |

Synthesised by `server.cjs` (not in the file): when `done` exists and no `end` event was written, the response ends with `{"kind":"end","status":"STOP","text":"Runner exited before recording its final status."}`.

## Revision and approval rules

- `Propose -Revision r` succeeds only when `r` equals the latest proposal revision (0 when none). The new revision is `r+1`.
- `Approve -Revision r` succeeds only when `r` equals the latest proposal revision, `r ≥ 1`, no `approved` event exists, the SHA256 of `plan-r.txt` equals its `planHash`, and `.vibe-loop/checks.json` still has `checksHash`. Otherwise it throws (`Stale graph revision. The current revision is N.`, `already approved`, `Plan or checks changed`).
- One approval per session. Another run needs a new session.
- `run.ps1 -ApprovedPlan` re-reads the events, requires the last `approved` to match the latest `proposal` revision, and reads the plan and checks only if their hashes match that proposal. Its `.vibe-loop/run.json` records `planSource:"approved"` and `roleCalls`.

## Viewer server

- Listens on `127.0.0.1`, random port. All paths sit under a random 48-hex prefix. Both are reused after a restart (A3).
- Only `GET` with `Host: 127.0.0.1:<port>` exactly. Anything else is 404.
- `<prefix>` → index.html, `<prefix>app.js`, `<prefix>style.css`, `<prefix>icon.svg`, `<prefix>icon.ico`, `<prefix>events` → JSON array of every complete, parseable line of `events.jsonl` (a partial last line is dropped; leading BOM stripped; see A4). No other file is readable. Headers: `Cache-Control: no-store`, `nosniff`, `no-referrer`, a `default-src 'self'` CSP.
- Housekeeping every 3 s: exit when the directory is gone or `cancel` exists; write `done`=`interrupted` when the `running` PID no longer exists; otherwise, unless a run is in progress, exit once no page has asked for anything for 5 minutes (see A16).

## Viewer client polling

- `app.js` fetches `./events` 800 ms after the previous request finished (one chain per tab). Each response is the full array.
- If the array shrank or the last previously seen event changed, the model is rebuilt from scratch; otherwise only new events are applied.
- `render()` runs only when new events arrived; `draw()` runs again 2.9 s later (to end handoff pulses) and on window resize.
- The connection label shows `Reconnecting` after a failed request and keeps polling.

## Additions

Status: proposed = agreed here, waiting for the writer's code; live = in the code.

**A1. Plan origin on `proposal` (live; writer loop.ps1 via `plan-origin.cjs`).** The proposal file may carry `defaultId` (catalog ID, `scratch`, or absent). `plan-origin.cjs <proposal.json>` computes the fields; loop.ps1 copies them onto the event. They are not part of `plan-<n>.txt` or `planHash`.

| Field | Type | Meaning |
|---|---|---|
| `origin` | `"default"`\|`"customised"`\|`"scratch"` | `default`: identical to `catalog.cjs draft <id> <task>`. `customised`: started from that draft and changed. `scratch`: no default. |
| `defaultId` | string | catalog ID; `""` for scratch |
| `changes` | string[] | relative to the default draft, not the previous revision. Forms: `Graph: a → b`, `Work order: a → b`, `Specialist consultation: allowed → not allowed`, `Removed duty: <duty> (<role>)`, `<Acceptance criteria\|Rationale\|Builder brief\|Tester brief\|Reviewer brief> edited` |
| `responsibilities` | `{duty, owner, text}[]` | recipe duties still in the plan, each mapped to the host role that carries it. These are assignments inside one role's call, not separate processes; the processes the host runs are only the roles in the graph |

| `proposedTools` | `{name, owner}[]` | tool or skill briefs from the default still in the plan. Proposed only: workers get scoped text and the runner executes only confirmed checks. Written once loop.ps1 copies it () |
| `followUps` | `{next, when}[]` | playbook edges from this default. Each is a possible next proposal needing its own approval; nothing is dispatched. Written once loop.ps1 copies it () |

`changes` ignores the line `draft --project` appends to the rationale for approved project lessons.

Viewer guidance (the viewer): show origin and default ID with the plan, list `changes` for a customised default, and label `responsibilities` as duties assigned to existing roles so they are not mistaken for running agents. Older proposals without these fields are scratch.

**A2. Executed revision (live; writer run.ps1).** `route` gains `revision` (int; 0 for an unapproved legacy run). `.vibe-loop/run.json` gains `approvedRevision` and `planHash` for approved runs.

**A3. Viewer address survives a server restart (live; writer server.cjs).** The server writes `viewer.json` = `{"port": <int>, "prefix": "/<48 hex>/"}` in the session directory and, when restarted for the same session, reuses that prefix and tries that port first (falls back to a random port if it is taken). An open tab reconnects without a new link.

**A4. Server read rules (live; writer server.cjs).** A line of `events.jsonl` that is not valid JSON is skipped, not fatal; the rest of the history is still served. `events.jsonl` must be an ordinary file with one link (no symbolic link or hard link); otherwise `events` answers 503. The response body is built before headers are sent, so a read error is a 503, never a 200 with an empty body.

**A5. Approval binding (live; behaviour, writer run.ps1).** `run.ps1 -ApprovedPlan` requires `-LiveEvents`; requires an `approved` event for the latest proposal; requires the approved plan's route (`graph, workOrder, allowSpecialist, reason, builder, tester, reviewer`) to equal the displayed proposal's fields; refuses when a `start` event already follows that approval (one run per approval); refuses a `-Task` that differs from the proposal's `task` when the proposal has one. A refused run writes no events. The proposal event must carry every route field and `text`, equal (trimmed, LF-normalised) to the plan's ROUTE line and criteria. It must also carry a non-empty `task`, `planHash` and `checksHash`; otherwise the run is refused with "The approved proposal lacks <field>". Route fields and criteria are compared with CRLF changed to LF on both sides.

**A6. `waiting` event (live; writer run.ps1; viewer app.js).** `kind:"waiting"`, `role`, `text` (what the role waits for), plus the common runner fields. Emitted for the builder before a test-first tester, the tester before a build-first builder, and the builder while a specialist answers. A later `working` or `done` for that role ends the wait. Viewers that ignore unknown kinds keep working. On STOP or SETUP NEEDED the runner first ends its processes, then emits `done` with `status` set to the terminal status for every role still working ("Stopped before finishing.") or waiting ("Did not start because the run stopped."), then `end`. A `done` with a non-empty `status` means stopped, not finished. A hard kill emits nothing; the server's `interrupted` marker covers it.

**R3 to R5 (live):** loop.ps1 reads `events.jsonl` with shared read and skips a partial line, so Status works during a run; Status restarts the viewer in preview mode and prints `Viewer: <url>`; the native workflow's `whenToUse` is limited to explicit requests.

## Self-improvement loop additions (2026-11-27, feature `specs/self-improvement-loop/`)

**A7. Global notes store (live; writer `notes.cjs`).** File: `%VIBE_LOOP_HOME%\notes.md`, default `~\.vibe-loop\notes.md`, created on first write. Same table as project lessons (`| ID | State | Applies when | Observation and next check | Evidence | Revisit when |`), IDs `G-001`…, states `proposed`, `approved` (owner request only, `node notes.cjs approve G-00N`). Caps: 10 proposed, 30 approved, 8 KB. Text is sanitised (no secrets, emails, URLs, drive or relative paths, control characters; 200 characters) and classified: text that names the project's folder, its path or a file present in the project is refused as global and must be filed as a project lesson. Commands: `node notes.cjs read` (approved rows only, for planners), `propose --text T --applies A --evidence E [--project P]` (prints `G-nnn` or exits 2 with `project:` and the reason, 3 when full or refused for content), `classify --text T [--project P]`, `approve G-nnn`, `path`. Project lessons (`.vibe-loop/lessons.md`) are unchanged.

**A8. `note` event (live; writer run.ps1).** Emitted when the runner files a row: `kind:"note"`, `scope:"project"|"global"`, `id` (`L-nnn`|`G-nnn`), `state` (`observed`|`proposed`), `text` (the row's observation), plus the common runner fields. A global proposal refused as project-specific is filed as a project row and reported with `scope:"project"`. A note that could not be filed (memory full, unsafe text) is reported as `state:"refused"` with the reason in `text`.

**A9. Process labels and independent review (live; writer run.ps1; viewer app.js).** Global notes are routed by the PowerShell runner only; the native Claude workflow does not file or read them. `working` and `done` gain `model` (the model the runner passed to the CLI, `""` when it used the CLI's default) and `process`: `"worker"` for a role CLI process the runner started, `"review"` for the independent reviewer. New role id `codex-review` (label "Codex review"): `working` when it starts; `done` with `status` `"pass"`, `"findings"` or `"skipped"`, and `text` giving the reason for a skip (for example "codex CLI not found"). `end` and `run.json` gain `codexReview: {status, reason}`. A skipped review never blocks PASS but the report and viewer must say it was skipped. Sonnet appears only as a `model` value on a runner process; the runner starts no subagents inside a role call, and the viewer must not draw any. (Superseded by A15: scouts are separate runner calls labelled `process:"subagent"` with a `lead`; draw only those that actually ran.)

## Ambition lenses (2026-11-27, feature `specs/ambition-lenses/`)

**A10. `ambition` on proposals (live; writer loop.ps1 and run.ps1; viewer app.js).** An absent `ambition` is omitted from the event; `plan-<n>.txt` always ends with `AMBITION: {}` or the object. run.ps1 strips that line before any role sees the plan; only the reviewer receives "Stated target: … Stated check: …" and the honesty sentence. Optional object in the proposal file, copied to the `proposal` event. Every key optional; all strings at most 300 characters after trimming; no other keys.

| Key | Meaning |
|---|---|
| `lenses` | array of 0 to 3 of `"altitude"`, `"depth"`, `"range"`, no repeats |
| `why` | one line: which lenses and why, or why none (a small fix) |
| `expert` | what the best practitioner in the field would do here (depth) |
| `source` | the rawest material that work would start from (depth) |
| `target` | the hard target the run is judged against (depth) |
| `check` | the outside check that shows the target was met: a confirmed check ID, test or measurement, never the model's own judgement |
| `ladder` | array of 1 to 3 strings (altitude). `ladder[0]` is what this revision does and the owner approves; `ladder[1]` and `ladder[2]` are possible next proposals that need their own approval and are never executed by this run |

Range is recorded in `why` and, when it changes the route, through the existing specialist allowance or a catalog default; anything the host cannot run stays proposed-not-run (`proposedTools`, `followUps`).

Binding: loop.ps1 writes the normalised object (empty object when absent) as a third line `AMBITION: {compact JSON}` in `plan-<n>.txt`, so `planHash` covers it, and copies it to the event. run.ps1 refuses an approved plan whose `AMBITION` line differs from the approved proposal event's `ambition` (absent on both is equal). A proposal without `ambition` behaves exactly as before. When `target` or `check` is present, the reviewer brief gains: "Report against the stated target and check; say plainly if the target was missed." Workers (builder, tester, investigator, specialist) receive nothing else from `ambition`.

**A11. Viewer window (live; writer start.ps1 and open-viewer.ps1).** The first start.ps1 call of a session without `-NoBrowser` runs `open-viewer.ps1`: mode from `VIBE_LOOP_VIEWER` (`app` default, `browser`, `none`). `app` launches the first existing `msedge.exe`, else `chrome.exe` (App Paths registry, then Program Files and LocalAppData) with `--app=<viewer URL>`, its own profile `--user-data-dir=%LOCALAPPDATA%\vibe-loopwindow-profile`, `--no-first-run --no-default-browser-check --window-size=1440,940`; if neither exists or the launch fails it opens the default browser; `none`, or any failure, prints the link. Only a viewer URL (`http://127.0.0.1:<port>/<48 hex>/`) is ever passed. The `opened` marker limits this to once per session. The served `index.html` has its `<title>` set to "Vibe Loop · <project folder name>" from `session.json`, HTML-escaped.

## Owner review (2026-11-27)

**A12. Owner review and visible learning (live; writers loop.ps1 and run.ps1).**
- Session phases, derived by loop.ps1 from events: `planning` (Propose, Approve) → `approved` (a run) → `review` (after an approved PASS) → `planning` again after a send-back, or `closed` after Accept. A STOP leaves `stopped` (2026-11-29): Propose of the next revision is accepted there and returns the session to `planning`, with the send-back context, session log and handoff carried over; Approve without a new proposal is refused. `loop.ps1 -Action Accept -Session S -Revision R` and `-Action SendBack -Session S -Revision R -FeedbackFile F` need phase `review` and R = the approved revision; otherwise they throw (`Stale graph revision`, or `No run is waiting for your review`). Send-backs per session are capped at the project's `maxRounds` (`Send-back limit reached`). After a send-back, Propose continues the revision numbers and requires `ownerFix`.
- Proposal file, optional: `lessonsUsed` (array of `L-nnn` and `G-nnn`; each must be an observed or approved project row or an approved global note). Required after a send-back: `ownerFix` {`lesson` (one sentence of at most 200 characters in the owner's words, sanitised like lessons; prefix `Global: ` for a host, tool or model fact), `category` (at most 60 characters, what the gates missed, e.g. "visual layout"), and either `check` {`id`, `exe`, `args`} or `noCheckReason` (at most 200 characters)}.
- `proposal` gains `lessonsUsed` [{`id`, `store`: `project`|`global`, `text`}] when given, and `ownerFix` {`feedback`, `passed`, `lesson`, `category`, `check` (or null), `noCheckReason`} after a send-back. `feedback` and `passed` are copied by the controller from the send-back. `plan-<n>.txt` carries `OWNERFIX: {compact JSON}` (absent when there is no send-back), covered by `planHash`, and run.ps1 refuses a mismatch.
- `owner` (new kind): `state` `waiting` (run.ps1, after an approved PASS, before `end`), `accepted` or `sent-back` (loop.ps1), `revision`, `text` (for `sent-back`, the owner's words with secrets, links and paths replaced by `[removed]`, at most 2000 characters), `passed` (sent-back only: the gates that passed the rejected revision, from `checks`, `reviewer`, `codex-review`).
- `end` gains `ownerReview: "waiting"` after an approved PASS. `run.json` gains `ownerReview`.
- `note` (A8) gains `source`: `reviewer`, `codex`, `check` or `owner`, and `needsOwner` (true when `state` is `proposed`). An owner lesson is filed with `state: "approved"`, `source: "owner"`.
- `proposed-check` (new kind): `id`, `text` (the command), `state` `proposed`, or `not-possible` with `text` giving the reason. A proposed check sits in `checks.json` `proposedChecks` until the owner confirms it; the runner never moves it into `checks`.
- `gap` (new kind): `category`, `passed`, `text` (the owner's words, sanitised, at most 200 characters). Stored in `.vibe-loop/review-gaps.md` (at most 20 rows); the latest five are given to the reviewer and the Codex review on later runs.

## Autonomous runs and the session log (2026-11-27)

**A13. Run mode (live; writer loop.ps1 and run.ps1; viewer app.js).** Proposal key `mode`: `"autonomous"` (default when absent) or `"review-first"`. loop.ps1 writes `MODE: <mode>` into `plan-<n>.txt` (covered by `planHash`) and copies `mode` to the `proposal` event. `Approve` keeps every existing binding (exact displayed revision, hashes, task, counts) and gains `-By owner|orchestrator`. Default: `orchestrator` when the approved proposal's mode is autonomous, `owner` when it is review-first; `-By orchestrator` on a review-first proposal is refused. The `approved` event gains `by`, and its `text` reads "Started by the orchestrator under the owner's standing instruction" or "Approved by the owner". `run.json` gains `startedBy`. A send-back fix (A12) in autonomous mode is started by the orchestrator like any revision; in review-first it waits for the owner. Owner Accept at the end (A12) is always the owner's.

**A14. Session log and handoff (live; writer loop.ps1 and run.ps1; viewer app.js).** Folder `.vibe-loop/sessions/<session>/` in the project (run.ps1 excludes `.vibe-loop/sessions` from its project-change guard).
- `log.md`: append-only, one line per entry, `- <yyyy-MM-dd HH:mm> [<kind>] <text>`. Kinds: `plan`, `decision` (what, why, how to undo), `done`, `failed`, `tried`, `blocker`, `held` (waits for the owner at the end), `resume`. Text sanitised like lessons, at most 300 characters; at 400 lines the file rotates to `log-1.md` (one old file kept). Writers: `loop.ps1 -Action Log -Session S -Kind K -Text T` (the orchestrator) and run.ps1 for its own steps (route, each role call result, check results, retries, STOP reason). Each line is also emitted as event `kind:"log"`, `entry` (the kind), `text`.
- `plan.md`: written at Approve: goal (task), acceptance criteria, mode, route and roles with their models, limits (maxRounds, minutes), and the stop conditions below. Readable copy; the bound plan stays `plan-<n>.txt`.
- `HANDOFF.md`: `loop.ps1 -Action Handoff -Session S -TextFile F` replaces it (at most 8 KB, sanitised). Written by the orchestrator when its context is nearly full, on stop, on a blocker and at the end.
- `Status` prints the three paths and the last five log lines after the JSON.
- Stop conditions recorded in `plan.md`, the only reasons an autonomous run returns early: a secret, credential, account, payment or paid service not provided; an irreversible or outward-facing action; ambiguity where a wrong guess wastes most of the work and no reversible default exists; stuck after three materially different approaches following root-cause debugging; the kit's time, attempt or budget limits.

## Agent teams, enforcement and proof (2026-11-27)

**A15. Lead agents with subagents, per-agent review, bans, learned enforcement, proof (live; writer run.ps1 and loop.ps1).**
- Proposal file, optional `team` {`builder`, `tester`, `reviewer`: {`scouts` 0-5, `review` true|false (not for reviewer: its review is the final Codex review)}, `fixRounds` 0-2 (per-agent fix attempts after a per-agent review), `maxCalls` (model calls this run may make, at least the plan's minimum)} and optional `ownerReview` true|false (default: `checks.json` `ownerReview`, else true). Both are written to `plan-<n>.txt` as `TEAM: {compact JSON}`, covered by `planHash`, copied to the `proposal` event as `team` (normalised, defaults filled), and run.ps1 refuses a mismatch. Absent `team` = no scouts, no per-agent review, no fix rounds, no call cap.
- Every runner model call is counted. `run.json` gains `calls` [{`label`, `model`, `chars`}] and `callCount`; `end` gains `calls` (count) and `promptChars`. Reaching `maxCalls` is a STOP ("Call budget reached").
- Lead agents: a role with `scouts` n > 0 first writes its plan and up to n scout briefs (`working`/`done` role `builder` with `phase:"plan"`). Each scout is one read-only call: `working`/`done` with `role` `builder-scout-1` … , `lead` `builder`, `process:"subagent"`, `model` (sonnet on the claude engine, `""` on codex), `text` the brief's objective. Its findings are saved to the run evidence folder and handed to the lead as files. The runner never starts more scouts than the approved number; extra briefs are dropped and reported.
- Per-agent review: when `review` is true, after the lead's output and before it is applied, an independent Codex call reviews it: `working`/`done` role `builder-review`, `lead` `builder`, `process:"review"`, `status` `pass`|`findings`|`skipped` (with the reason, e.g. "codex CLI not found"). Findings go back to the lead (`handoff` from `builder-review` to `builder`), up to `fixRounds`; still failing after that is a STOP. The reviewer role and the final Codex review keep their A9 events; the final one is labelled `final:true`.
- Bans: `.vibe-loop/bans.json` {`bans`: [{`id`, `pattern` (regular expression), `paths` (project-relative prefixes; default sourcePaths), `message`, `fix`, `state` `on`|`proposed`|`off`, `source` `owner`|`learned`|`builtin`, `proof`}]}, plus approved global bans in `%VIBE_LOOP_HOME%\bans.json` (state `on` only; never written by the runner). Bans with state `on` are checked by the runner at the Checks step, with no model call: `working`/`done` role `checks` text `Running bans.`; each hit is a failure `ban/<id>` cited as `path:line`, routed to the tester for test paths and to the builder otherwise. The built-in rule `no-workaround-comments` ("Don't justify the workaround. Fix the real problem instead.") is added once as `proposed` and is off until the owner sets it `on`.
- Learned enforcement (`learned` event, new kind): `id` (`T-nnn` test, `B-nnn` ban), `type` `test`|`ban`, `state` `adopted` (auto: a project test inside testPaths run by an already-confirmed check that failed before the fix and passes after, or a project ban that matched before the fix and not after), `proposed` (needs the owner: new command, global, or unproven), `note-only` (with `text` giving the reason no check is possible), `quarantined` (a learned test whose check failed and then passed on an immediate rerun with no change), or `removed` (undo). Plus `text`, `proof` {`before`, `after`}, `finding`, `caughtBy`. Recorded in `.vibe-loop/learned.json`. Caps: 3 learned items per run. Undo: `loop.ps1 -Action Undo -Session S -Item <id>` removes the item (a learned test file is deleted; a ban is set `off`) and emits `learned` with state `removed`.
- `gap` (A12) gains `caughtBy` (the gate that found it: `builder-review`, `tester-review`, `checks`, `bans`, `reviewer`, `final-review`, `owner`) and `passed` lists the earlier gates that let it through.
- Proof bundle: each run writes `proof.json` in its evidence folder: criteria, every check and ban run (command, exit, last output lines, evidence file), learned proofs, per-agent review outcomes. The reviewer and both Codex reviews are told to judge the proof against the criteria, with the diff secondary. `owner` waiting gains `proof` {`criteria`, `checks`: [{`id`, `command`, `exit`, `file`}], `file`: path of proof.json}.
- Owner review off (`ownerReview:false`): the run ends at PASS with `end.ownerReview:"off"`; `SendBack` is still accepted on that finished run and starts the same fix path.

**A16. Demo replay and viewer lifetime (live; writers demo.ps1 and server.cjs; viewer app.js).** `demo.ps1` writes `session.json` with `demo: true` and, first in every replay, `{"kind":"demo","text":"Demo: a replay of a recorded run. No AI is running and nothing is being changed."}`. The served title becomes "Vibe Loop · Demo replay, no AI running", and the viewer shows the text as a persistent header label. The demo plays once and writes `done` (`-Loop` repeats). Server lifetime: while a run is in progress the viewer stays; otherwise any viewer, however started, exits once no page has asked for anything for 5 minutes (from its start if none ever came; `VIBE_LOOP_VIEWER_IDLE_MS` in tests). Liveness probes from start.ps1 carry `X-Vibe-Loop-Probe: 1` and do not count as visits. Exits are immediate (open connections are closed). `cleanup.ps1` finds every kit viewer by its command line, keeps those with a run in progress or a page polling in the last 2 minutes, stops the rest, and removes `vibe-graph-*` folders untouched for 7 days (`-All`, `-Days`, `-Folder`, `-WhatIf`).

## Team shape as the standard (2026-11-28)

**A17. Default team (live; writer loop.ps1, viewer app.js, catalog defaults/catalog.cjs).** Every plan runs as a team unless it says otherwise: each lead that produces work (builder, tester) has its own Codex review, helpers are sized to the task, the final overall review runs, and owner review follows the project default. Proposal keys, all optional:
- `size`: `small` (one file or one mechanical change), `medium` (a few files or steps), `large` (many files or artifacts), `research` (evidence retrieval or many sources to read).
- `teamReason`: one line, at most 200 characters, why the team differs from the size's default.
- `team`: as A15. Any key left out is filled from the size table below, no longer from zeros.

| size | builder helpers | tester helpers | reviewer helpers | builder / tester review | fixRounds |
|---|---|---|---|---|---|
| small | 0 | 0 | 0 | on / on | 1 |
| medium | 1 | 1 | 0 | on / on | 1 |
| large | 2 | 2 | 1 | on / on | 2 |
| research | 2 | 1 | 2 | on / on | 2 |

Size when absent: `medium` for investigate-first, `small` for standard. Caps stay as A15 (helpers 0 to 5, fixRounds 0 to 2). The normalised team, plus `size` and `teamReason`, goes into the `TEAM:` plan line (bound by `planHash`) and onto the `proposal` event as `team` {…, `size`, `source`: `default`|`proposal`}; `source` is `default` when the proposal named no `team`. Catalog drafts write `size`, `team` and `teamReason` from the recipe, and fold any helper focus lines into the lead's brief ("Helper focus: …; do not cover …"). `plan-origin.cjs` reports team changes against the draft ("Team: builder helpers 1 → 2", "Team: tester review on → off", "Size: medium → large").

Event shape (identical to the `TEAM:` plan line, fixed key order): `{"builder":{"scouts":0,"review":true},"tester":{"scouts":0,"review":true},"reviewer":{"scouts":0},"fixRounds":1,"maxCalls":0,"ownerReview":true,"size":"small","teamReason":"","source":"default"}`. `maxCalls` 0 means no cap; `teamReason` is always present (`""` when none). A direct run with no approved plan still uses the zero team.

## Plain title (2026-11-28, opus3 request; controller opus1)

A18. The proposal may carry an optional `title`: a plain headline of the request for someone who does not code, one line of safe text, at most 60 characters, no file or function names (for example "Fix cart totals and discount codes"). The controller validates it like `teamReason` and copies it onto the `proposal` event as `title` (`""` when absent). It is display only: not bound into the plan hash and not compared by plan-origin. The viewer shows it in the header and falls back to the task's first sentence when it is empty.

## Fix rounds per round (2026-11-28, live Claude run; controller opus1)

A19. Amends A15 and A17 additively: `fixRounds` now counts per lead per round, not per lead per run. A lead that used its fix in round 1 can fix again in round 2. `maxRounds` and `maxCalls` still bound the cost. A STOP from a lead's own review names the round ("... after 1 fix round(s) in round 2"). From round 2 on, a per-agent review also receives the fix request for that round and the current contents of the lead's paths, and judges only whether the output does what the round asked without breaking the plan.

## No stall (2026-11-29, opus2 leads; runner and controller opus1, viewer opus4)

A20. Additive. Nothing above changes.
- **Heartbeat.** While a run is live, the runner writes `heartbeat.json` in the live directory, next to `events.jsonl`, every 30 s, through a temporary file and a rename: `{"utc":"<now>","pid":<runner pid>,"round":N,"agent":"<label or empty>","lastActivityUtc":"<time of the last stdout or stderr byte, or CPU-time change, in the current agent's process tree>"}`. It is removed or left stale when the run ends; the `end` event is authoritative.
- **Stall.** `stallMinutes` in checks.json (a number above 0, default 6) is the longest an agent may go without activity. When it is passed, the runner emits `{"kind":"stalled","role":"<label>","attempt":1|2,"text":"…"}`, ends that agent's process tree and retries it once within the run's call and time budgets. A Codex review call that stalls twice is skipped and labelled ("went quiet again, so it is skipped"), not a STOP. A call budget or time limit reached inside a review is a STOP. A second stall of a working agent ends the run with `STOP` and the plain reason "The <Agent> went quiet twice, so the run stopped." The Claude engine uses `--output-format stream-json --verbose`, so a working call shows output; the answer is the last `result` entry.
- **Status.** `loop.ps1 -Action Status` adds `state`, one of `planning` (no run approved yet), `running`, `intent` (the orchestrator's intent check is due, A21), `waiting` (for the owner), `finished`, `stopped`, `stalled` or `dead`, plus `lastActivitySeconds` and `next` (one plain sentence). A run with no `end` whose heartbeat is older than 120 s, or whose runner pid is gone, is `dead`. `stalled` means some role has a `stalled` event and no `done` since, while the run is still live.
- **Background start and wait.** `Approve -Detach` starts the run detached and returns at once. It starts through `<live dir>\detached.ps1`, which reads `detached.json` and writes all output to `<live dir>\detached.log`, so the caller's pipe is never inherited; it prints a quoted Wait command that includes `-Engine`. `loop.ps1 -Action Wait -Session S -Seconds N` (N at most 540) returns as soon as `state` is not `running` or `stalled`, or after N seconds, and prints the Status. Hosts without tracked background tasks loop on Wait.
- **Viewer.** `server.cjs` appends one synthetic event to what it serves, `{"kind":"heartbeat","utc":…,"agent":…,"lastActivityUtc":…,"ageSeconds":<since last activity>,"beatAgeSeconds":<since the heartbeat was written>}`, read from `heartbeat.json`, and only while no `end` event exists. It is never written to `events.jsonl`. The window shows the last-activity age (`ageSeconds`), a stalled state and a dead state. Dead is judged by `beatAgeSeconds` over 120 or the synthesised "Runner exited" end, never by `ageSeconds`, which can legitimately reach `stallMinutes`.
- **Notify.** At each terminal or attention state for the owner (`waiting`, `finished`, `stopped`, blocked, and stalled-then-stopped; never `intent`) `notify.ps1 -Title <title> -Text <one plain line>` is called exactly once per state per revision: by the runner for `finished`, `stopped` and stalled-then-stopped, and by `loop.ps1` for owner `waiting` (when Intent is met or held, A21) and for blocked (`Log -Kind blocker`, once per revision). Accept straight from `intent` is the owner's own act and raises none. `notify.ps1` shows a Windows toast, falling back to a tray balloon, and does nothing when `VIBE_LOOP_NOTIFY=off`. When `VIBE_LOOP_NOTIFY_LOG` names a file, it appends one tab-separated line `utc<TAB>title<TAB>text` instead of showing anything (tests).

## Intent check, obstacle reports, measurements (2026-11-29; runner and controller opus1, contract and skill opus2)

A21. **Intent check.** At PASS the runner emits `{"kind":"intent","state":"waiting","revision":R,"proof":{…},"ownerReview":true|false}` in place of the owner `waiting` event, and `end` gains `"intent":"waiting"`. The session phase is `intent`, and Status state is `intent`.

The orchestrator compares the result with what the owner asked for, then runs `loop.ps1 -Action Intent -Session S -Revision R -Verdict met|not-met [-Text <gap>] [-By orchestrator|owner]`:
- **met** emits `{"kind":"intent","state":"met"}`, then the owner `waiting` event, or nothing more when owner review is off (the phase becomes `finished`).
- **not-met** emits `{"kind":"intent","state":"not-met","text":<gap>,"passed":[…]}` and returns the session to `planning`. The next Propose binds an `INTENTFIX: {"gap":…,"revision":R,"passed":[…]}` plan line (event field `intentFix`), and the fix run records a review gap caught by `orchestrator`.
- **Fix limit.** After `maxRounds` not-met fixes, the controller emits `{"kind":"intent","state":"held","text":<gap>}` followed by owner `waiting`, with the gap shown.

The owner may still Accept or SendBack in the `intent` phase. Notifications are never raised for `intent`.

A22. **Obstacle reports.** A working agent may end its answer with lines `OBSTACLE: <fact>`. Up to 3 per run are filed as proposed notes, with source `agent`. `notes.cjs classify` decides whether each one is global or project, and none is adopted automatically. A line that names a path, link or secret fails the lesson-text screen and is dropped. A repeat within the run, or of an existing lesson or note, is not filed again. No other line from a working agent is ever filed.

A23. **Measurements.** `.vibe-loop/measurements.jsonl` holds one `{"kind":"run","at","session","revision","runId","graph","size","teamReason","teamSource","helpers":[{"lead","approved","asked","ran"}],"fixRounds":{lead:n},"caught":{gate:n},"rounds","calls","promptChars","tokensIn","tokensOut","codexTokens","outcome":"PASS"|"STOP"|"SETUP NEEDED"}` per run It rotates at 200 lines. Send-back records `{"session":S,"revision":R}` go to `.vibe-loop/sessions/sent-back.jsonl` instead, so a send-back never changes a file that a live run in the same project guards.

`loop.ps1 -Action Measurements [-Size s] [-Graph g]` prints at most 10 recent runs and needs no session. The direct planner receives the 5 latest runs of any kind. The skill's planner runs it before choosing a size and cites it in `teamReason` when it changes the choice.

## Session agents (2026-11-30, controller)

A24. Session mode. Additive. The full contract is `specs/session-agents/contract.md`: run modes (session and
background), the graph file (built-in, catalog and project graphs in one form, bound into `plan-<n>.txt` by `RUN:` and
`GRAPH:` lines), the new `loop.ps1` actions (`SaveGraph`, `Next`, `Register`, `Helper`, `Review`, `NodeDone`, `Checks`,
`ReviewerVerdict`, `FinalReview`, `Audit`), the agent brief file, and the new events: `node`, `helper`, `review`,
`gate`, plus `proposal.run`/`graphSpec`/`teamCut`, `approved.run`, `stalled.node` and `end.run`. Team cuts below the
size default need `teamCut.ownerWords` in both modes (A17 changes: `teamReason` alone no longer cuts). The session log
accepts paths and links (A14 changes: only credentials are refused, up to 2000 characters). In background mode a
lead's planning call is reported as "Planned in N s".

## Session-mode fixes (2026-12-01)

A25. Additive. `busy` {`node`, `minutes` (1 to 60), `text`, `utc`}: written by `-Action Working`; the node is not nudged as quiet until `utc` plus `minutes`.
`node` events with `state` `done` carry `workHash` (the hash of the node's files and report); a later done with another hash sends the nodes that follow it back (`state` `fixing`, a findings file ending `-after-<node>.md`).
`proposal.skills` holds one key per standard skill, `others`, and `names` (key to display name); a plan from before this change has only ponytail, specKit and graphify.
`merge` {`node`, `state` (`merged` or `conflict`), `branch`, `commit`, `from`, `files`, `text`}: a worktree node's branch merged into the project folder, or stopped on a conflict. A node's registration carries `worktree` and `branch` when it runs in its own worktree, and its `open` action carries `worktree`.
`ready` {`node`, `round`, `workHash`, `text`, `utc`}: written by `-Action Ready`; agents that follow the node may get their go before it is done.
`proposal.budget` {`minutes`, `source` (`computed` or `plan`), `fraction`, `lastRun` {`minutes`, `graph`, `size`, `at`}, `agents` {node: minutes}, `reason`}; measurement records carry `elapsedMinutes` and `budgetMinutes`.

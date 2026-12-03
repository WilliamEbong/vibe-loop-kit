# How Vibe Loop works

This page covers what the [README](../README.md) leaves out: who runs what, how a graph is chosen, how a run is checked, the limits, every message a run can end with, and how lessons are stored.

## Who does the work

The chat you start Vibe Loop in is the orchestrator. It plans the work, chooses or designs the graph of agents, opens the agents, makes the judgement calls and logs them, and checks the result against what you asked. While planning it can send up to five Sonnet subagents to answer bounded, read-only questions in parallel.

Vibe Loop runs in one of two modes, and the chat tells you which one in its first lines.

**Session mode** is how it runs in the Claude desktop app. The orchestrator opens every agent in the graph as its own Claude Code session running Opus, in your project folder, listed under your chat. You can open any agent's session and talk to it. Each agent:

- gets a brief file the kit wrote for it: its job, the files it owns, what it must leave to others, and the exact kit commands it needs;
- starts its own Sonnet helpers for wide reading and searching, each with an objective, an output format, its tools and a line saying what not to cover, and tells the kit when each helper starts and finishes (or why it needed none);
- asks the kit for a Codex review of its own changes, fixes what it confirms in the same session, and asks again (the whole-job reviewer is the exception: its work is covered by the final Codex review);
- writes a short report and tells the kit it is done. The kit refuses "done" until the review, the helpers and the report are all on record.

The kit decides what happens next. After each step the orchestrator asks it (`loop.ps1 -Action Next`), and it answers with the exact actions: open this agent with this brief, send these findings to that agent's existing session, run the checks, run the final review, wait for you. The kit runs your checks and every Codex review itself and keeps the evidence, so a step counts as done only when the record shows it.

**Background mode** is the fallback for hosts that cannot open sessions, such as a terminal or Codex. The kit's script (`loop.ps1`, which drives `codex\run.ps1`) runs each role as a one-shot call that gets the text of the files in its scope, has no tools and returns proposed edits; the script applies the edits, runs your checks and calls Codex. In Claude Code Opus carries the builder, tester and reviewer and Sonnet the investigator and specialist; Codex uses its CLI's default model throughout. These calls are not sessions, and the window, Status and the plan say so. Only the two built-in graphs run in background mode, and there an investigate-first run can also call one read-only specialist (`maxSpecialistCalls` in `checks.json`, 0 or 1).

## Team shape

The team is as small as the job allows: one builder, unless the work has clearly separate parts that can run at the same time. Agents that do not need each other's output start together. Criteria come only from your sentences; anything else goes on the plan's Later list.

After the agents finish, the kit runs your checks and bans, then one final Codex review of the product. That review judges the result against the criteria and your request, and a finding blocks only when it names the criterion or quotes your words it breaks and points at a file and line or a visible defect; anything else (procedure, style, who did what) is a note. After a failed final review only the agents that own the files fix them, and the next review only verifies those findings and the lines that changed. If it still fails at the round limit (3 by default, `maxRounds`), the run comes to you with the open findings listed.

Round 1 is the build. It ends only when everything the plan lays out exists, the checks pass and the final review finds no blocking defect (it starts with a `BUILT: yes` or `BUILT: no` line). If round 1 falls short, the owning agents get a repair pass, which is still round 1; after two repair passes (`repairPasses`) the run stops and tells you plainly that round 1 is not finished and what is missing, and never moves on. Each repair pass counts as a first-pass miss in the measurements (`firstPassMisses`), a number the self-improvement step can aim at.

Rounds follow gain. Rounds 2 and 3 only improve what round 1 built. The final review also rates what could still be improved as high, medium or low gain against your request, and names the parts that are already fine. Another round starts only for a blocking finding or a high-gain item; it gets only the top three areas, goes only to the agents that own them, and leaves the fine parts alone. With only medium or low items left the run ends and lists them for you. Every round ends with two lists, printed and kept in the session log: what improved this round, and what could still be improved, highest gain first. At the end of a run the performance record also names the number furthest behind earlier runs, and the one improvement the orchestrator may propose aims there, or is skipped when nothing is behind.

An agent gets its own Codex review only when the plan marks its node as risky (`review: true` with `risk: "<why>"`). A separate reviewer session runs only when you ask for one. There is no separate intent step in session mode: the final review's prompt asks whether the product meets your request.

| Setting | Range | What it does |
|---|---|---|
| `helpers` (per agent) | 0 to 5 | Sonnet helpers the agent may use; none are required |
| `review` + `risk` (per agent) | true + one line | The agent's own Codex review, for a risky node only |
| `maxRounds` (checks.json) | whole number | Final-review rounds before the run comes to you (default 3) |
| `ownerReview` | true or false | Whether a passing run waits for your review (default true) |

## Choosing a graph

A graph is the set of agents for a job, what each one does, which files each one owns, and which agent waits for which. The fixed steps after them (checks, final review, your review) are added by the kit to every graph.

The orchestrator first lists the agents the job needs, including any you named, then looks for a graph that has all of them:

- **Built-in graphs.** *Standard* runs a builder and a tester side by side. *Investigate first* sends an investigator to trace the uncertain behaviour first; the builder and tester start after it, with its report.
- **Ready-made defaults.** The kit ships 76 starting plans for common jobs in research, data, media, courses and code (see `defaults/README.md`). `node defaults/catalog.cjs graph <id>` prints one as a graph.
- **Your own graph.** When no graph has every agent the job needs, the orchestrator designs one, starting from the closest default and adding the missing agents, writes down why no default fitted, and saves it as `.vibe-loop\graphs\<id>.json` in your project (`loop.ps1 -Action SaveGraph`). Any kind of agent is allowed, such as a visual designer or a data engineer. A saved graph can be reused on later runs, and the plan you approve is bound to that exact file: if the file changes, the plan has to be proposed again.

The orchestrator never folds an agent you asked for into another one. Two agents never own the same files, and up to eight agents fit in one graph.

The plan may name which of your installed skills the agents should use.

## Aiming higher

For a non-trivial task the planner can use up to three lenses:

- **Depth** asks what the best practitioner in the field would do, starting from the rawest material, toward a hard target that an outside check (a confirmed check, a test or a measurement) will judge.
- **Altitude** names the goal beyond the goal as up to three rungs. Rung 1 is the plan that runs. Rungs 2 and 3 are only suggestions for later plans.
- **Range** borrows another field's method when it changes the plan.

A small fix often uses none. The window shows the lenses, the target, the check and the ladder. The reviewer must say whether the target was met according to that check, and a missed target sends the work back to the agent that owns it. Starting a plan never starts rungs 2 or 3.

## Limits

The defaults are three attempts (including the first) and 90 minutes in total. Each check gets up to 15 minutes, and Codex applies the same limit to each role call. You can change these numbers in `checks.json`. In background mode, an agent that shows no activity for 6 minutes (`stallMinutes`) is stopped and started once more, within the same limits. If it goes quiet a second time, the run stops; a Codex review that goes quiet twice is skipped instead and labelled as skipped. Neither host restarts a stopped run by itself.

## How a run can end

| Message | What it means and what you can do |
|---|---|
| SETUP NEEDED | There is no confirmed finish line. Confirm `sourcePaths`, `testPaths` and `checks`, and correct any invalid limits. |
| REVISE | Work continues. Each finding or failed check goes back to the agent that owns the files it names (in background mode, the tester for tests and the builder for everything else), and several agents can fix things in the same round. |
| PASS | The checks passed, the reviewer cited the check results and the final Codex review passed (in background mode the tests must also still match their recorded copies). Reviewer notes don't block a pass. The orchestrator then checks the result against your request, and with owner review on the run waits for you. |
| STOP after a repeated failure, an empty revision or the last round | Read the failing check or review. Clarify the task or decide how to fix the reported problem. |
| STOP after a test changed, disappeared or was skipped | Inspect the test and its output, and decide which test should settle the result. |
| STOP because a check could not run | Read the named command and error. Fix its setup or confirm a replacement check. |
| STOP because an agent went quiet twice (background mode) | The reason names the agent. Run it again, or narrow the task if the same agent keeps stalling. In session mode the run does not stop: the chat tells you which agent went quiet. |
| STOP at a time limit | Look at the last step. Narrow the task or raise the time limit before trying again. |
| STOP for a blocked or out-of-scope action | Read the requested decision. Do the action yourself or give the kit a smaller task. |

STOP means the kit needs a decision from you, and changes already made stay in your project. If the project's own tests require one result and another confirmed check requires a different one for the same case, the run ends in STOP: decide which is right and fix the conflicting requirement before running again.

## Your review at the end

Before a passing run reaches you, the orchestrator checks it against what you actually asked for: the task, the plan's points and any send-back words, using the proof and the changed files. If it falls short, the orchestrator writes the gap in one sentence and starts a fix as a new revision. After the project's round limit (`maxRounds`) of such fixes, the run is handed to you with the gap shown. With owner review off, a run that meets the request simply finishes. You can send it back at any time. You can accept it once the orchestrator's check is recorded. A run whose final Codex review did not run, or that still has a held finding, waits for you even with owner review off, and is reported as held, not passed.

A passing run then waits for your review. Accept it, or say what is wrong. Your words are recorded exactly, and the fix runs as a new revision through the checks and both reviews again. (In review-first mode it waits for your go-ahead on the fix first.) Each send-back leaves three things behind:

- a lesson in your own words, which counts once you approve it;
- a proposed check that would have caught the problem, which runs only after you confirm it;
- a note of which steps missed it, which later reviews in the project are told about.

## What a run learns

**Learned tests and bans.** When the tester can write a test that fails on the old code and passes on the fix, and an existing check runs it, the project adopts that test by itself. A ban (a plain text rule from `.vibe-loop\bans.json`, checked without a model call) that matched the old code and not the fix is adopted the same way. You can undo either one by its ID. A learned test that fails and then passes on a rerun is set aside as flaky and reported. The kit ships one optional ban, "Don't justify the workaround. Fix the real problem instead.", which stays off until you turn it on.

**Project lessons.** After a failed check or review is fixed and the run passes, the kit can add one observed lesson with a short sanitised description and its evidence. The reviewer can also propose up to two rules per run. Planners read observed and approved lessons and ignore proposed ones. Say `approve L-007` (with the real ID) to adopt one. Each project holds up to 20 observed and approved lessons together and 10 proposed ones. When a limit blocks an addition, the report says so. A lesson about a mistake that a test, lint rule or type could catch should name that check, so the planner proposes adding it.

**Global notes.** Facts that hold in every project, such as "this CLI cannot open X", go in `.vibe-loop\notes.md` under your user folder, with IDs such as `G-003`. A proposed note does nothing until you say `approve G-003`, and planners read approved notes only. The file holds up to 10 proposed and 30 approved notes and stops at 8 KB. Text that looks like a secret, an email address, a link or a file path is refused, and so is a note that names a project's folder or one of its top-level files.

**Lessons in briefs, trials and retirement.** The planner chooses which approved lessons and notes each kind of agent gets (`L-003:builder`), and the kit puts them in those briefs, at most 1,500 characters per agent. At the end of every run the kit, without a model call, writes `sessions/<id>/performance-r<rev>.md`: this run's numbers against earlier comparable runs and the lessons that were active. The orchestrator then proposes at most one change, tied to a recorded problem, as a lesson row ending `sign: <number>; kind: <kind>`. Once approved (`node lessons.cjs approve <project> L-nnn`) it is on trial for its next three measured runs, one trial per agent kind. If the named number did not fall on average, the kit sets the row to `off` and says so in its end output. A lesson used in four or more measured runs with no gain is named for retirement; you decide.

**Obstacle notes.** A working agent that hits a real obstacle, such as a fact about a tool or a missing input, can report it as a plain fact. Up to three per run are filed as proposed notes (global or project, decided by the kit) and are never adopted on their own. A report that names a path, a link or a secret is dropped, and a repeat of an existing lesson or note isn't filed again.

**Run measurements.** Each run adds one line to `.vibe-loop\measurements.jsonl`: its size and team, the helpers that ran, fix rounds, what each check and review caught, model calls, tokens and the outcome. The file keeps the latest 200. The planner reads recent runs before it chooses a team size and says so when they change its choice. `loop.ps1 -Action Measurements` shows up to 10.

## While it runs

In session mode, each agent's session tells the chat when it ends a turn, and the chat also checks in every 10 minutes as a backup. On every wake it asks the kit what to do next and does it. An agent that has been quiet for `stallMinutes` (6 by default) is sent a reminder; if it is still quiet, the kit logs it, Windows shows a notification and the chat tells you which agent it is. Fix rounds always go to the agent's existing session, so it remembers what it already did.

All the agents' sessions are opened at the start, in one go. An agent that has to wait for another (and the reviewer) registers and then waits until the kit sends it a go message; after that the chat only sends messages to sessions that already exist.

In background mode the orchestrator starts the script in the background and reports by itself when the run ends. Claude Code is woken when the run ends and checks in every 10 minutes as a backup; Codex waits with `loop.ps1 -Action Wait`, up to 9 minutes at a time. The script records activity every 30 seconds and restarts an agent once if it goes quiet.

The window shows "Last activity N min ago", "Gone quiet" on an agent that has gone quiet, and "Not responding" when the background script has stopped without finishing.

Windows shows a notification once when a run is waiting for your review, finishes, stops or is blocked on you. It never shows one while the orchestrator is still checking the result. Set `VIBE_LOOP_NOTIFY=off` to turn them off.

Ask the chat for "the Vibe Loop status" at any time. `loop.ps1 -Action Status` gives one plain state (planning, running, stalled, dead, intent, waiting, finished or stopped), the mode, each agent's state, how long since the last activity, and the next step.

`cleanup.ps1` stops viewer servers that no page is using and deletes session folders untouched for a week. It never stops a viewer while its run is in progress. Add `-WhatIf` to see what it would do.

## Checking a run

Say "Audit this run." and the chat runs `loop.ps1 -Action Audit`. It prints, from the records:

- whether every agent had its own session on Opus;
- whether the checks and the final Codex review passed, any open findings (OPEN lines) and the review's notes;
- your review state, and any agent that went quiet;
- where each agent's time went (TIME), the time budget (BUDGET), and this run's numbers next to the last comparable run's (RUN): elapsed minutes, agent minutes, sessions, review calls, rounds and tokens read from the Claude Code transcripts.



## The window

The window is a small local web page served by `viewer\server.cjs` and drawn by `viewer\app.js`, with no dependencies. It reads the run's event stream, described in [EVENT-CONTRACT.md](EVENT-CONTRACT.md), and draws whatever graph the run uses, with each agent's session name, its state and the helpers it reported. It opens once per session, and later revisions reuse it. It is written for someone who doesn't code: the runner's and controller's own messages are translated in the viewer into plain sentences (what happened, why, and what to say next), and the original text stays under Technical details. The window calls the checks "Project tests" and the final Codex review "Second review". If its server restarts, it keeps the same link unless another program has taken the port, so an open window reconnects by itself.

Set `VIBE_LOOP_VIEWER` to `app` (the default: an Edge or Chrome app window), `browser` (a normal tab) or `none`.

## Running it from scripts

For scripted use, the controller is `loop.ps1`. The orchestrator uses `Begin`, `Propose`, `SaveGraph`, `Approve`, `Next`, `Wait`, `Checks`, `FinalReview`, `Intent`, `Status`, `Log`, `Handoff` and `Measurements`; agents use `Register`, `Helper`, `Review`, `NodeDone` and `ReviewerVerdict`; you (through the chat) use `Accept`, `SendBack` and `Undo`; anyone can run `Audit`. The original direct runner, `codex\run.ps1` without a session, and the native Claude workflow in `claude\` are kept for existing automation. They start work immediately, end at PASS without waiting for you, and don't write the event stream, so the window can't follow them. The native workflow also skips the Codex review and doesn't read or file global notes.

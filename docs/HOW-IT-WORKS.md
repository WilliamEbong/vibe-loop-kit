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

The kit decides what happens next. After each step the orchestrator asks it (`loop.ps1 -Action Next`), and it answers with the exact actions: open this agent with this brief, send these findings to that agent's existing session, run the checks, open the reviewer, run the final review, do the intent check, wait for you. The kit runs your checks and every Codex review itself and keeps the evidence, so a step counts as done only when the record shows it.

**Background mode** is the fallback for hosts that cannot open sessions, such as a terminal or Codex. The kit's script (`loop.ps1`, which drives `codex\run.ps1`) runs each role as a one-shot call that gets the text of the files in its scope, has no tools and returns proposed edits; the script applies the edits, runs your checks and calls Codex. In Claude Code Opus carries the builder, tester and reviewer and Sonnet the investigator and specialist; Codex uses its CLI's default model throughout. These calls are not sessions, and the window, Status and the plan say so. Only the two built-in graphs run in background mode, and there an investigate-first run can also call one read-only specialist (`maxSpecialistCalls` in `checks.json`, 0 or 1).

## Team shape

Every plan runs as a full team: each agent has its own helpers and its own Codex review, followed by the checks, the reviewer, the final Codex review, the orchestrator's intent check and your review (on by default).

The plan states a size, and each agent's helpers start from that size:

| Size | When | Helpers (builder and other makers / tester / reviewer) | Fix rounds |
|---|---|---|---|
| small | one file or one mechanical change | 0 / 0 / 0 | 1 |
| medium | a few files or steps | 1 / 1 / 0 | 1 |
| large | many files or artifacts | 2 / 2 / 1 | 2 |
| research | evidence retrieval or many sources | 2 / 1 / 2 | 2 |

An agent of a kind the job added (a visual designer, say) uses the builder column, and an investigator does too. Every agent's review is on. The orchestrator may raise any number, but a plan that gives an agent fewer helpers than its size row, or turns a review off, is refused unless it carries your own words asking for that. A reason from the orchestrator is not enough.

| Setting | Range | What it does |
|---|---|---|
| `helpers` (per agent) | 0 to 5 | Sonnet helpers the agent is expected to use |
| `review` (per agent) | true or false | The agent's own Codex review (off only on your request) |
| `fixRounds` | 0 to 2 | Extra reviews an agent gets for its own fixes within one round |
| `ownerReview` | true or false | Whether a passing run waits for your review (default true) |

## Choosing a graph

A graph is the set of agents for a job, what each one does, which files each one owns, and which agent waits for which. The fixed steps after them (checks, reviewer, final review, intent check, your review) are added by the kit to every graph.

The orchestrator first lists the agents the job needs, including any you named, then looks for a graph that has all of them:

- **Built-in graphs.** *Standard* runs a builder and a tester side by side. *Investigate first* sends an investigator to trace the uncertain behaviour first; the builder and tester start after it, with its report.
- **Ready-made defaults.** The kit ships 76 starting plans for common jobs in research, data, media, courses and code (see `defaults/README.md`). `node defaults/catalog.cjs graph <id>` prints one as a graph.
- **Your own graph.** When no graph has every agent the job needs, the orchestrator designs one, starting from the closest default and adding the missing agents, writes down why no default fitted, and saves it as `.vibe-loop\graphs\<id>.json` in your project (`loop.ps1 -Action SaveGraph`). Any kind of agent is allowed, such as a visual designer or a data engineer. A saved graph can be reused on later runs, and the plan you approve is bound to that exact file: if the file changes, the plan has to be proposed again.

The orchestrator never folds an agent you asked for into another one. Two agents never own the same files, and up to eight agents fit in one graph.

The plan also says which of your installed skills the run uses, such as ponytail, Spec Kit or graphify in one owner's setup, and why any is skipped; each agent's report says which skills it used.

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

Say "Audit this run." and the chat runs `loop.ps1 -Action Audit`. It prints one line for each thing Vibe Loop promises, as MET or NOT MET, with the evidence from the records or what is missing:

- every agent had its own session, and the session ran Opus;
- every agent used its helpers (counted from the session's own record where the kit can find it, otherwise from what the agent reported, and labelled that way), or recorded why it needed none;
- every agent had a kit-run Codex review, and a finding that went back was fixed in the same session;
- the team was not made smaller, or you asked for that in your own words;
- a custom graph is saved in the project;
- the checks, the reviewer and the final review ran in that order, and a failure went back for fixing;
- the intent check and your review were recorded;
- what the run learned was filed, and the plan and the session log exist;
- every agent that went quiet was reminded and, if it stayed quiet, reported.

A step skipped without a recorded reason counts as NOT MET.

## The window

The window is a small local web page served by `viewer\server.cjs` and drawn by `viewer\app.js`, with no dependencies. It reads the run's event stream, described in [EVENT-CONTRACT.md](EVENT-CONTRACT.md), and draws whatever graph the run uses, with each agent's session name, its state and the helpers it reported. It opens once per session, and later revisions reuse it. It is written for someone who doesn't code: the runner's and controller's own messages are translated in the viewer into plain sentences (what happened, why, and what to say next), and the original text stays under Technical details. The window calls the checks "Project tests" and the final Codex review "Second review". If its server restarts, it keeps the same link unless another program has taken the port, so an open window reconnects by itself.

Set `VIBE_LOOP_VIEWER` to `app` (the default: an Edge or Chrome app window), `browser` (a normal tab) or `none`.

## Running it from scripts

For scripted use, the controller is `loop.ps1`. The orchestrator uses `Begin`, `Propose`, `SaveGraph`, `Approve`, `Next`, `Wait`, `Checks`, `FinalReview`, `Intent`, `Status`, `Log`, `Handoff` and `Measurements`; agents use `Register`, `Helper`, `Review`, `NodeDone` and `ReviewerVerdict`; you (through the chat) use `Accept`, `SendBack` and `Undo`; anyone can run `Audit`. The original direct runner, `codex\run.ps1` without a session, and the native Claude workflow in `claude\` are kept for existing automation. They start work immediately, end at PASS without waiting for you, and don't write the event stream, so the window can't follow them. The native workflow also skips the Codex review and doesn't read or file global notes.

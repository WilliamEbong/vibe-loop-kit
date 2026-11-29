# How Vibe Loop works

This page covers what the [README](../README.md) leaves out: who runs what, how a route is chosen, the limits, every message a run can end with, and how lessons are stored.

## Who does the work

The chat you plan in is the orchestrator. While planning in Claude Code it can send up to five Sonnet subagents to answer bounded, read-only questions in parallel. Each one writes its findings to a file and returns only the path. The plan itself is written in the chat, by whatever model the chat uses.

The runner (`loop.ps1`, which drives `codex\run.ps1`) starts each role as its own process:

- In a Claude Code run, Opus carries the builder, tester and reviewer, and Sonnet carries the investigator and specialist.
- A Codex run starts every role with the Codex CLI's default model. It ignores your Codex config file so a local setting can't change the run.

Workers receive the text of the files in their scope and return proposed edits. The runner applies the edits, runs your confirmed checks and saves the evidence in the project's `.vibe-loop` folder. Before a pass, a separate Codex review reads the changes and the check results and flags any claim they don't support. If Codex isn't installed or fails, the run still finishes, and the report says the Codex review was skipped and the window says the second review didn't run. The window shows which processes actually ran.

## Team shape

Every plan runs as a team. The builder and tester each lead their part, and each has its output checked by its own Codex review before it is handed on. These per-agent reviews are on by default; the planner may turn one off, but must say why. Then come the checks, the final review and your review (on by default).

The planner states a size, and the controller fills in any team setting the plan leaves out:

| Size | When | Helpers (builder / tester / reviewer) | Fix rounds |
|---|---|---|---|
| small | one file or one mechanical change | 0 / 0 / 0 | 0 |
| medium | a few files or steps | 1 / 1 / 0 | 0 |
| large | many files or artifacts | 2 / 2 / 1 | 2 |
| research | evidence retrieval or many sources | 2 / 1 / 2 | 2 |

With no size given, an investigate-first plan is medium and any other plan is small. The planner can change the team, within 0 to 5 helpers per lead and 0 to 2 fix rounds, but it must give the reason in one line (`teamReason`). The window shows the team, the reason and any change from a catalog default.

| Setting | Range | What it does |
|---|---|---|
| `builder.scouts`, `tester.scouts`, `reviewer.scouts` | 0 to 5 | Read-only helper calls that look things up for that agent |
| `fixRounds` | 0 to 2 | How many times a finding can go back to the agent that owns it |
| `maxCalls` | 0 or more | A cap on model calls for the run (0 means no extra cap) |
| `ownerReview` | true or false | Whether a passing run waits for your review (default true) |

The reviewer's own review is the final Codex review.

## Choosing a route

Give the loop the outcome you want and any reproduction, trace or failing test you already have. The planner writes a brief for each role and picks one of two starting graphs:

- **Standard** runs the builder and tester on the plan, then checks and reviews the result. A supplied reproduction can make this the right route even for a hard bug.
- **Investigate first** sends a read-only investigator to trace the uncertain behaviour. The tester owns the regression test. If the trace leaves a question that changes the implementation, the run can call one read-only specialist in persistence, concurrency, compatibility or accessibility. The builder gets the evidence and any open question. Checks and independent review still follow.

The work order is one of `parallel` (builder and tester at the same time), `test-first` or `build-first`. For example, on a duplicate-order bug the investigator might find that checkout and recovery both write an order, and a persistence specialist can trace whether both keep the checkout ID. If the bug report already names both writers and their shared key, the planner can skip both extra calls.

`maxSpecialistCalls` in `checks.json` accepts 0 or 1. Zero turns the specialist off; the investigation can still run.

## Aiming higher

For a non-trivial task the planner can use up to three lenses:

- **Depth** asks what the best practitioner in the field would do, starting from the rawest material, toward a hard target that an outside check (a confirmed check, a test or a measurement) will judge.
- **Altitude** names the goal beyond the goal as up to three rungs. Rung 1 is the plan that runs. Rungs 2 and 3 are only suggestions for later plans.
- **Range** borrows another field's method when it changes the plan.

A small fix often uses none. The window shows the lenses, the target, the check and the ladder. The reviewer must say whether the target was met according to that check, and a missed target sends the work back to the builder. Starting a plan never starts rungs 2 or 3.

## Limits

The defaults are three attempts (including the first) and 90 minutes in total. Each check gets up to 15 minutes, and Codex applies the same limit to each role call. You can change these numbers in `checks.json`. An agent that shows no activity for 6 minutes (`stallMinutes`) is stopped and started once more, within the same limits. If it goes quiet a second time, the run stops; a Codex review that goes quiet twice is skipped instead and labelled as skipped. Neither host restarts a stopped run by itself.

## How a run can end

| Message | What it means and what you can do |
|---|---|
| SETUP NEEDED | There is no confirmed finish line. Confirm `sourcePaths`, `testPaths` and `checks`, and correct any invalid limits. |
| REVISE | Work continues. The tester fixes problems the reviewer found in tests, and the builder handles other findings and failed checks. Both can fix things in the same round. |
| PASS | The checks passed, the tests still match their recorded copies, and the reviewer cited the check results. Reviewer notes don't block a pass. With owner review on, the run then waits for you. |
| STOP after a repeated failure, an empty revision or the last round | Read the failing check or review. Clarify the task or decide how to fix the reported problem. |
| STOP after a test changed, disappeared or was skipped | Inspect the test and its output, and decide which test should settle the result. |
| STOP because a check could not run | Read the named command and error. Fix its setup or confirm a replacement check. |
| STOP because an agent went quiet twice | The reason names the agent. Run it again, or narrow the task if the same agent keeps stalling. |
| STOP at a time limit | Look at the last step. Narrow the task or raise the time limit before trying again. |
| STOP for a blocked or out-of-scope action | Read the requested decision. Do the action yourself or give the kit a smaller task. |

STOP means the kit needs a decision from you, and changes already made stay in your project. If the project's own tests require one result and another confirmed check requires a different one for the same case, the run ends in STOP: decide which is right and fix the conflicting requirement before running again.

## Your review at the end

Before a passing run reaches you, the orchestrator checks it against what you actually asked for: the task, the plan's points and any send-back words, using the proof and the changed files. If it falls short, the orchestrator writes the gap in one sentence and starts a fix as a new revision. After the project's round limit (`maxRounds`) of such fixes, the run is handed to you with the gap shown. With owner review off, a run that meets the request simply finishes. You can accept or send back at any time, including during this check.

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

The orchestrator starts the run in the background and goes on to report by itself when it ends, even when the run outlasts the chat's command time limit. Claude Code is woken when the run ends and also checks in every 10 minutes as a backup. Codex waits with `loop.ps1 -Action Wait`, up to 9 minutes at a time, until the run is no longer running.

The runner records activity every 30 seconds. The window shows "Last activity N min ago", "Gone quiet" on an agent that is being retried, and "Not responding" when the runner itself has stopped without finishing.

Windows shows a notification once when a run is waiting for your review, finishes, stops (including after an agent went quiet twice) or is blocked on you. It never shows one while the orchestrator is still checking the result. Set `VIBE_LOOP_NOTIFY=off` to turn them off.

Ask the chat for "the Vibe Loop status" at any time. `loop.ps1 -Action Status` gives one plain state (planning, running, stalled, dead, intent, waiting, finished or stopped), how long since the last activity, and the next step.

`cleanup.ps1` stops viewer servers that no page is using and deletes session folders untouched for a week. It never stops a viewer while its run is in progress. Add `-WhatIf` to see what it would do.

## The window

The window is a small local web page served by `viewer\server.cjs` and drawn by `viewer\app.js`, with no dependencies. It reads the run's event stream, described in [EVENT-CONTRACT.md](EVENT-CONTRACT.md). It opens once per session, and later revisions reuse it. It is written for someone who doesn't code: the runner's and controller's own messages are translated in the viewer into plain sentences (what happened, why, and what to say next), and the original text stays under Technical details. The window calls the checks "Project tests" and the final Codex review "Second review". If its server restarts, it keeps the same link unless another program has taken the port, so an open window reconnects by itself.

Set `VIBE_LOOP_VIEWER` to `app` (the default: an Edge or Chrome app window), `browser` (a normal tab) or `none`.

## Running it from scripts

For scripted use, the controller is `loop.ps1` (actions `Begin`, `Propose`, `Approve`, `Status`, `Accept`, `SendBack`, `Log`, `Handoff`, `Undo`, `Intent`, `Wait` and `Measurements`). The original direct runner, `codex\run.ps1` without a session, and the native Claude workflow in `claude\` are kept for existing automation. They start work immediately, end at PASS without waiting for you, and don't write the event stream, so the window can't follow them. The native workflow also skips the Codex review and doesn't read or file global notes.

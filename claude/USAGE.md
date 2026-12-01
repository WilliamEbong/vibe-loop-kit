# Running the vibe loop in Claude Code

This page describes the legacy native Claude workflow, kept only for existing scripts. To run Vibe Loop, use the `vibe-loop` skill: in the Claude desktop app each agent runs as its own session (session mode); see the kit's README.

The vibe loop takes one task and works through it in fixed steps. A planner writes the plan. A builder and a tester then work at the same time, the builder on the code and the tester on the tests. After that your confirmed checks run, and a separate reviewer looks at the result. If something fails, the loop tries again, up to a set number of rounds: problems in the code go back to the builder, and problems the reviewer finds in the tests go back to the tester. The run ends with PASS, STOP or SETUP NEEDED.

The loop never commits, pushes, opens a pull request or sends a message. You do those yourself after a PASS.

## Before the first run

Run the kit installer on the project once (see the kit's README). Then open `.vibe-loop/checks.json` in the project and confirm four things:

- **checks**: under `proposedChecks` you will see the checks the installer suggested, such as `npm test`. Move the ones you trust into `checks`. Each confirmed check is part of the finish line, so a run cannot pass until every one of them succeeds. Each check needs `"expect": "exit 0"`; nothing else is supported.
- **sourcePaths**: the folders or files that hold your production code, for example `["src"]`. The loop uses them to see whether a fix changed anything.
- **testPaths**: the folders where your tests live, for example `["tests"]`. Only the tester writes there. If any other step changes a file there, the run stops.
- **Limits**: `maxRounds` (a whole number such as 3), `minutesPerCall` (the most minutes one check may take, such as 15) and `minutesTotal` (the most minutes for the whole run, such as 90). Each must be a number above 0.

If `checks`, `sourcePaths` or `testPaths` is empty, or an `expect` or a limit is wrong, the run ends at SETUP NEEDED and says what to change.

The planner chooses a standard or investigation-first route. The investigation may add one read-only specialist call for an unresolved question. Set `maxSpecialistCalls` to 0 to disable that call or 1 to allow it. Routing lessons use the same owner approval as other proposals.

## Start a run

Open Claude Code in the project folder and type `/vibe-loop` followed by the task in plain words:

```text
/vibe-loop add a dark mode switch to the settings page
```

With the kit's skill installed, this starts the `vibe-loop` skill, which runs in session mode in the Claude desktop app; the rest of this page applies only to the legacy workflow. If you reinstalled or updated the kit while Claude Code was open, start a new session first: an open session keeps the copy it loaded when it started. If the project is in another folder, say so in the same message:

```text
/vibe-loop add a dark mode switch to the settings page, project C:\path\to\my-app
```

## Watch it and stop it

The run works in the background, so you can keep using the session. To see progress, type:

```text
/workflows
```

Pick the run and press Enter. You will see each step (Setup, Plan, Build and test, Check, Review, Revise, Lesson) and how many tokens each agent has used. Press `x` to stop the whole run, or `p` to pause and resume it. Stopping keeps the work already done in your files.

## What the result means

The first line of the result, `summary`, says in one sentence how the run ended. The fields after it give the detail.

- **PASS**: every confirmed check passed, the tests were changed only by the tester, and the reviewer re-ran every check itself, got the same results, and found no problems. The reviewer's side remarks appear under `notes` and do not block a PASS. The change is in your files but not committed. Look it over and commit it yourself.
- **STOP**: the loop gave up and needs you. The result says what failed, where to find the evidence, and one decision for you to make. Common reasons: the rounds ran out, the same failure happened twice in a row, a fix changed nothing, a file under `testPaths` was changed by someone other than the tester, `checks.json` changed during the run, the reviewer's re-run disagreed with the check step, a check could not run, or the time limit was reached.
- **SETUP NEEDED**: something in `.vibe-loop/checks.json` has to be filled in or corrected first (see "Before the first run"). The result names the field and the fix.

## Lessons and rule proposals

After a PASS that first had to fix a real failure (a failed check, or a problem the reviewer found), the loop adds one row to `.vibe-loop/lessons.md` marked `observed`. The row says which round failed and, when it can, one short sentence about what went wrong. That sentence comes from the reviewer or from the failing check. The loop shortens it to one line and leaves it out if it looks like a password, key, email address or file path outside the project.

The reviewer may also suggest up to two wider rules per run. The loop saves each one as a row marked `proposed` and lists it in the result under `ruleProposals`. The planner ignores `proposed` rows. To turn one on, ask Claude or Codex in plain words, for example:

```text
approve L-007
```

That changes the row to `approved`, and from the next run the planner follows it. Only you approve, edit or remove rows; the loop never does. Limits: 20 `observed` and `approved` rows, and 10 `proposed` rows. Past a limit the loop adds nothing and says so in the result.

## What the loop cannot guarantee

A Claude Code workflow script cannot run commands or read files itself; it can only ask agents to. So the checks are run, and their results reported, by an agent. The loop narrows this gap but cannot close it:

- Every check step copies `checks.json` out word for word and hashes it, and the script stops if either differs from what setup read. The script, not an agent, builds every command.
- Each check must report its last 40 lines of output ending with the real exit code, and the script stops if the two disagree.
- The reviewer re-runs every check on its own, and the script stops if its exit codes differ from the check step's.

An agent that invented the same false result in every one of those places would still get through. For anything important, run the checks yourself before you commit.

Other limits:

- The time limit uses clock readings that agents report. It is checked only between steps (before review and before each revision), so one long step can run past it. Only the checks themselves are cut off at `minutesPerCall`, by `timeout`, which also ends any processes the check started.
- The reviewer can run commands. Nothing re-checks the files after the review, so a reviewer that wrote a file would not be caught.
- Review is weaker in a project that is not a git repo. With git, the reviewer reads the exact diff. Without it, the reviewer gets the plan and the list of files the builder and tester say they changed, and reads the current files, but it cannot see what they looked like before, so it cannot spot behaviour that was quietly removed. The PASS result also lists the changed files instead of pointing you to git. If the project matters, run `git init` and commit once before the first run.
- If a check itself writes files under `testPaths` (snapshot files, for example), the run stops as if the tests had been changed.
- An agent miscopying `checks.json` also stops the run. Starting again is safe.

## Cost warning

One run starts several agents: about seven when everything passes first time, plus two or three for each extra round. It uses many more tokens than doing the same task in a normal chat, and the tokens count toward your plan's limits. In the first real trial, a change of about ten lines that passed first time used about 400,000 tokens across 7 agents and took under two minutes. Try it on a small task first and watch the token counts in `/workflows`. To keep runs short, lower `maxRounds` in `.vibe-loop/checks.json` (the default is 3, and the first attempt counts as one).

## Turn workflows off

Any one of these turns them off:

- Type `/config` and switch Dynamic workflows off.
- Add `"disableWorkflows": true` to `%USERPROFILE%\.claude\settings.json`.

A run that is already going keeps going, so stop it in `/workflows` first if you need to.

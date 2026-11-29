# Vibe Loop

Vibe Loop is a kit for Claude Code and Codex on Windows. You describe a change once. A team of separate AI agents plans it, builds it, tests it and reviews it, and you get the change with proof that it works.

![The Vibe Loop window after a run: the planner, tester, builder, checks, reviewer and overall review have all finished, and the last step, "You", is waiting for the owner's review. The side panel lists what needs the owner.](docs/images/hero-waiting-for-review.png)

*A small bug fix: every step has passed, and the run is waiting for you to accept the change or send it back.*

## The problem it solves

If you ask one AI agent to build something, the same agent writes the code, decides what to test and then tells you it worked. That goes wrong in four familiar ways:

- It marks its own homework. The agent that wrote the code also judges it, so it tends to miss the same things twice.
- "Done" comes with no proof. You get a confident summary, and you have to check it yourself.
- The same mistakes come back. You correct it, it apologises, and next week another chat makes the same mistake.
- You end up supervising. You can't walk away, because every few minutes it needs a yes, a nudge or a rescue.

Vibe Loop splits that one agent into a team. No agent judges its own work. A change is finished when checks you trust have passed, not when an agent says so. Corrections are turned into automatic checks where possible, so the mistake can't quietly happen again. And the run keeps going on its own until the result is ready for your review or it hits something only you can decide.

## What a run looks like

You open Claude Code or Codex in your project and say one sentence:

> Run Vibe Loop on this project and fix the empty-cart total.

Here is what happens next, shown on a bug fix in a small shopping-cart project.

**1. A window opens by itself and shows the plan.** The chat you typed in becomes the *orchestrator*. It reads your project, writes a plan and opens the Vibe Loop window (a plain Edge or Chrome app window, with no tabs or address bar). The plan says what will count as done, which check proves each point, which agents will do the work, and in what order. By default the orchestrator starts the plan straight away. If you'd like to approve it first, say "show me the plan before you start".

![The plan: a row of planned steps (tester, builder, checks, reviewer, Codex review) after a finished planner. The side panel lists three acceptance criteria, each with the check that proves it, and why this route was chosen.](docs/images/1-plan.png)

**2. Agents work, hand off, review each other and fix what they find.** Each step is a separate agent with a short brief. Here the tester writes the tests first, so the builder's fix is judged by tests it didn't write. The builder's work is then reviewed, the review finds a problem, and the builder fixes it. The curved line back to the builder is that fix loop. The timeline below the graph shows who worked when.

![Mid-run: the tester has finished, and the builder is "Fixing what its review found". A dashed arc labelled "if checks fail" loops back from the checks to the builder.](docs/images/2-fix-loop.png)

**3. Bigger jobs get bigger teams.** For a larger change the builder and tester work side by side, each with its own helpers and its own review, before the shared checks and reviews.

![A run where the builder and tester worked in parallel and joined at the checks, followed by the reviewer, the overall review and "You". The side panel shows that it passed, what needs the owner, and what was learned.](docs/images/3-team-and-proof.png)

**4. You review the proof and accept or send it back.** When everything has passed, the run waits for you. The side panel shows the evidence: which checks ran and what they returned. Say "accept" to close the run, or say in plain words what is wrong. A send-back is recorded word for word, and the fix runs as a new revision, through all the checks and reviews again. The long arc labelled "sent back" in this image is one of those.

![A run that the owner sent back once. A long arc labelled "sent back" runs from "You" back to the planner, and the run is waiting for review again.](docs/images/4-sent-back.png)

**5. It keeps what it learned.** At the end the window lists what the run learned. Your complaint became a project lesson in your own words, plus a proposed check that would have caught the problem. It also records which steps missed it, so later reviews are told to look for it.

![The finished run, accepted. The side panel shows "Learned in this run": a project lesson about checking the title at phone width, a proposed check, and which steps missed the problem.](docs/images/5-learned.png)

## The ideas behind it

**An orchestrator starts separate agents.** The chat you talk to plans the work, but it doesn't write the code. A PowerShell runner starts each role (builder, tester, reviewer and, when needed, an investigator and a specialist) as its own process with its own brief. Agents don't share a conversation, so one agent's assumptions can't leak into another agent's judgement. The runner, not the agents, applies the edits and runs your checks.

**Each agent is a lead with its own helpers and its own review.** Every plan runs as a team. The builder and the tester each lead their own part, and by default each has its output checked by an independent Codex review before it is handed on. Where the work needs it, a lead also gets cheap, read-only helper agents ("scouts") that look things up for it. The planner sizes the team to the job: a small change gets no helpers, a medium one gets one each for the builder and tester, and a large or research-heavy one gets more, including helpers for the reviewer and up to two fix rounds. The planner can adjust the team, but it has to say why in one line, and the window shows the team and the reason.

**One overall review at the end.** After your checks pass, a reviewer reads the changes against the check results. Then a separate Codex review reads the whole change and flags any claim the evidence doesn't support. The reviewer has to cite check results; "looks good to me" isn't enough.

**Every correction becomes a check, not a note.** A note in a file can't stop anything. So when a run fixes a mistake, the kit tries to leave something behind that can:

- If the tester wrote a test that fails on the old code and passes on the fix, and one of your existing checks runs it, the project keeps that test automatically.
- A *ban* is a text rule the kit checks on every change, such as "no silent catch blocks in `src/`". A proposed ban that matched the old code but not the fix is adopted the same way.
- Anything that would run a new command, apply to every project, or change how runs are planned waits for your OK.
- You can undo anything the kit adopted on its own.

**Learning is kept per project and globally.** Lessons about your project's code live in that project's `.vibe-loop\lessons.md`. Facts about a tool or host that are true anywhere ("this CLI cannot open X") are kept as global notes in your user folder and read by every project. A proposed lesson does nothing until you approve it. The kit refuses a global note that names your project or contains anything that looks like a secret, an email address, a link or a file path.

**It runs on its own until it's done or genuinely blocked.** The orchestrator makes the routine decisions itself, logs each one with how to undo it, and saves everything else for one list at the end. It stops early only for:

- a password, account, payment or paid service you haven't provided;
- anything irreversible or public: pushing, deploying, publishing, sending, deleting outside the project, changing system or security settings, or spending money;
- a question where a wrong guess would waste most of the work and there's no safe default;
- being stuck after three genuinely different approaches;
- the kit's own time, attempt and budget limits.

Even then it finishes everything that doesn't depend on the blocker, writes a handoff note, and asks all its questions at once.

## Why this design

The design borrows from two teams who wrote about what worked for them. The results below are theirs, from their own systems. They are not measurements of this kit.

**From Lauren Tan's talk** about how her team builds its desktop app with agents. In one month the team shipped 11,000 pull requests to production, and the share that had to be reverted held at about half a percent. The talk describes three of the team's habits:

- *Ban what agents misuse.* Agents kept getting one subtle React hook wrong, so the team banned it in product code. She says that removed the problem completely; it never has to be caught in review.
- *Turn every correction into a check.* Instead of adding a line to a rules file, the team makes each correction a lint rule, a type or a test, because a check in code is far more reproducible than a note. Do that often enough, she says, and there is nothing left to review, so agents can merge most of their own pull requests.
- *Review the proof, not the diff.* The team's code review has shrunk to looking at evidence the agents produce (videos, screenshots, diagrams) after running the code themselves. Most of her token budget now goes on that verification.

**From Anthropic's write-up** on the research feature in Claude. A lead agent (Claude Opus 4) directing parallel subagents (Claude Sonnet 4) beat a single Opus 4 agent by 90.2% on Anthropic's internal research evaluation. Running three to five subagents at once, each using several tools at once, cut research time by up to 90% on complex queries. The write-up names the practices that made it work:

- Each subagent gets a brief with an objective, an output format, the tools and sources to use, and clear boundaries. Without one, agents duplicate work or leave gaps.
- The lead saves its plan to memory before it starts, so the plan survives when a long context is cut.
- Subagents save their work to files and pass back a short reference, which avoids a game of telephone through the lead.

It also gives the cost: in Anthropic's data, multi-agent systems use about 15 times the tokens of a chat, so they suit work valuable enough to pay for that.

Vibe Loop applies these ideas to building software: bans and checks the runner enforces on every change, a review of the evidence rather than the diff, briefs for every agent, and a lead agent that plans before its helpers run.

## How to read the window

![Annotated legend of the Vibe Loop window: a run in progress with numbered callouts for a straight handoff, an S that changes row, a dotted optional line and a return arc with a chevron, then each role's symbol and colour, and one role in each state: planned, working, finished, waiting, failed, stopped and not run.](docs/images/legend.png)

- **Each symbol is an agent.** Colour and shape show the kind of agent: the planner is a blue hexagon, the builder a green square, the tester a green circle, the investigator and specialist cyan diamonds and triangles, the reviewers teal octagons. The checks are a grey bar, a gate the work passes through. The last review is labelled "Codex review" until it runs and "Overall review" after. "You" at the end is your review.
- **Lines show handoffs, and their shape says what kind.** Work flows left to right (top to bottom on a narrow window). A straight line stays on the main path. An S-shaped line is a branch or a join, for example when the builder and tester work side by side. An arc above the main path, with a small arrowhead in the middle, goes *back*: failed checks, review findings, or your send-back. A dotted line is optional and runs only if needed.
- **States show what each agent is doing.** A faint dashed outline means planned. A bright white core with a breathing glow means working now. A filled core means finished. A small core means waiting, and the word under the name says what for. A cross means failed, a white square means stopped while it worked, and a dotted outline means the run ended before that step ran.
- **The timeline** under the graph has one row per agent, so you can see who worked when and where the handoffs went.
- **The side panel** answers the questions you'd ask: what needs you, what will count as done, why this route was chosen, what just moved, and what the run learned.

Hover over a step for its details. You can drag a step to get a better view; double-click it or press Escape to put it back.

## Quick start

### What you need

- Windows with Windows PowerShell 5.1 (built in).
- [Node.js](https://nodejs.org/) (tested with version 24).
- Microsoft Edge or Google Chrome, for the window. Without either it opens a normal browser tab.
- [Claude Code](https://docs.claude.com/en/docs/claude-code/overview), the [Codex CLI](https://github.com/openai/codex), or both, installed and signed in. The final cross-check uses Codex, so with Claude Code alone that review is reported as skipped (never as passed).

### 1. Get the kit

Clone it into your user folder. It works from any folder, but the commands on this page assume `%USERPROFILE%\vibe-loop-kit`.

```powershell
git clone https://github.com/WilliamEbong/vibe-loop-kit "$env:USERPROFILE\vibe-loop-kit"
```

### 2. Watch the demo (free, no AI)

This replays a recorded run, the one shown above, in the Vibe Loop window. It makes no model calls and changes nothing in any project. The window title says "Demo replay, no AI running".

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\vibe-loop-kit\demo.ps1"
```

Add `-Loop` to repeat it.

### 3. Install the skill

This installs the `vibe-loop` skill for both Claude Code and Codex, pointing at wherever you cloned the kit.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\vibe-loop-kit\install.ps1"
```

Add `-Shortcut` to also put a "Vibe Loop demo" shortcut on your Desktop. Start a new Claude Code or Codex session afterwards so it picks up the skill.

### 4. Set up a project

Open PowerShell in your project folder and run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\vibe-loop-kit\bootstrap.ps1" -Project .
```

This adds the role files, a `.vibe-loop` folder and a short marked section in the project's `CLAUDE.md` and `AGENTS.md`. You can run it again safely: it updates files it installed earlier, and if you edited one, it reports a conflict and changes nothing.

Then open `.vibe-loop\checks.json`. This file is your finish line:

- `sourcePaths`: the files or folders the builder may change, such as `["src"]`.
- `testPaths`: where tests live, such as `["tests"]`. The builder must leave these alone.
- `checks`: commands that prove the work, such as your test suite. Setup suggests some under `proposedChecks`; move one into `checks` only if you know what it runs.

```json
{"id":"suite","exe":"npm","args":["test"],"expect":"exit 0"}
```

A check runs with your Windows account's permissions, so choose commands that stay inside the project and need no input. If you leave `checks` empty, the orchestrator may confirm your project's own existing test command by itself. It records that as a decision and lists it for you at the end.

### 5. Say the sentence

In Claude Code or Codex, in your project:

> Run Vibe Loop on this project and fix the empty-cart total.

You can also type `/vibe-loop` in Claude Code or `$vibe-loop` in Codex. The window opens, the plan appears, and the run starts. You'll hear from it again when it's ready for your review or when it needs something only you can give.

## Everyday use

Just talk to the chat. It runs the commands for you.

| You want to | Say |
|---|---|
| See and change the plan before anything runs | "Show me the plan before you start." Then ask for changes, such as "put the tester first". Each change becomes a new numbered revision, and nothing runs until you say go. |
| Accept a finished run | "Accept." |
| Send work back | Say what's wrong in your own words, for example "the title is cut off on a phone". The fix runs as a new revision through every check and review. |
| Approve a lesson or held item | "approve L-007" for a project lesson, "approve G-003" for a global note. To turn on a proposed ban, set it to `on` in `.vibe-loop\bans.json`. To adopt a proposed check, add it to `checks` in `.vibe-loop\checks.json`. |
| Undo something the kit adopted on its own | "Undo T-001", using the ID the window showed. The chat runs `loop.ps1 -Action Undo -Item T-001`. |
| Pick up after an interrupted chat | Ask for "the Vibe Loop status". The plan, a readable session log and a handoff note are saved in the project's `.vibe-loop\sessions` folder, so a new chat continues where the old one stopped. |

**Tidying up.** Each window's server stops by itself 5 minutes after no page is showing it, unless a run is still in progress. To stop any leftover servers that no page is using and delete session folders older than a week:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\vibe-loop-kit\cleanup.ps1"
```

Add `-WhatIf` to list what it would do without doing it.

## Cost and limits

**It uses a lot of tokens, on purpose.** Separate agents, separate reviews and a fix loop cost more than a single chat, because you are paying in tokens for the supervision you would otherwise do yourself. Use it for changes you care about, and a normal chat for small tweaks.

The plan sets the size of the team, so the cost grows with the job. These are the kit's own counts for one passing round:

| Team size | Model calls | Prompt text, compared with no team | Rough tokens |
|---|---|---|---|
| No team | 4 | 1× | about 60,000 |
| Small | 6 | 1.1× | about 90,000 |
| Medium | 10 | 2.1× | about 150,000 |
| Large or research | 14 | 3.2× | about 210,000 |

The token figures allow about 15,000 tokens per call, so they are upper estimates; helper calls are smaller. Checks and bans cost no model calls. For a cheap task the planner can shrink the team, and it says why.

**Limits:**

- **Windows only.** Everything runs through Windows PowerShell 5.1.
- **Starting plans.** The kit ships a catalog of 76 ready-made starting plans in seven packs in `defaults/`. The planner can use one as it is, adapt it, or plan from scratch, and the window says which. See `defaults/README.md`.
- **Plan approval is per chat, not per person.** Starting a plan checks the session, project, host and displayed revision, but it can't tell which chat sent the request. Keep the session in the chat where you planned it.
- **The older entry points don't do all of this.** `codex\run.ps1` on its own (the direct runner) and the native Claude workflow start work immediately and don't write the event stream, so the window can't follow them. The native workflow also skips the Codex review and doesn't read or file global notes. Both are kept only for existing scripts. Use the skill.

More detail, including every message a run can end with and how routing works, is in [How it works](docs/HOW-IT-WORKS.md).

## Troubleshooting

| What you see | What to do |
|---|---|
| "running scripts is disabled on this system" | Run the kit's scripts the way this page shows, with `powershell -NoProfile -ExecutionPolicy Bypass -File ...`. That allows only that one script to run, only that once. |
| The chat doesn't know what Vibe Loop is | Run `install.ps1` (step 3), then start a **new** Claude Code or Codex session. |
| The run ends in **SETUP NEEDED** | `.vibe-loop\checks.json` has no confirmed finish line. Fill in `sourcePaths`, `testPaths` and at least one check (step 4). |
| The window didn't open | The chat prints a local link, so open that. To choose how the window opens, set `VIBE_LOOP_VIEWER` to `app` (the default), `browser` or `none`. |
| The window went blank after a while | The server stops 5 minutes after no page is showing it, unless a run is in progress. Ask the chat for "the Vibe Loop status" and it restarts it on the same link. |
| "Codex review skipped" | The Codex CLI isn't installed or failed. The run still finishes, but without that cross-check. |
| The run ends in **STOP** | It needs a decision from you. Read the reason in the window. Changes already made stay in your project. |

## Credits

Two pieces of work shaped this kit:

- Lauren Tan ([@poteto](https://github.com/poteto)), for her talk [All Code Is Slop (Except Mine)](https://www.youtube.com/watch?v=O_zcc6Xl12g): ban the things agents misuse, review the proof rather than the diff, turn every correction into a check, and grow from single agents to graphs to a loop that improves itself.
- Anthropic, for [How we built our multi-agent research system](https://www.anthropic.com/engineering/multi-agent-research-system): a lead agent with parallel subagents, the plan saved to memory, detailed briefs, findings written to files, and a final citation pass.

The kit combines these ideas and substantially reworks them.

## Licence

[MIT](LICENSE).

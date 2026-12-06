# Vibe Loop

Vibe Loop is a kit for Claude Code and Codex on Windows. You describe a change once. A team of AI agents builds it, tests it and reviews it, each agent in its own Claude Code session, and you get the change together with the evidence behind it.

![The Vibe Loop window after a run. The planner, tester, builder, project tests, reviewer and second review have all finished or passed, and the last step, "You", says "Your turn". The side panel says "Ready for you to check" and gives two sentences to say in the chat, each with a Copy button: "Show me what changed." and "Accept" if it is right.](docs/images/hero-waiting-for-review.png)

*A small bug fix: every step has passed, and the run is waiting for you to accept the change or send it back.*

## The problem it solves

If you ask one AI agent to build something, the same agent writes the code, decides what to test and then tells you it worked. That goes wrong in four familiar ways:

- It marks its own homework. The agent that wrote the code also judges it, so it tends to miss the same things twice.
- "Done" comes with no proof. You get a confident summary, and you have to check it yourself.
- The same mistakes come back. You correct it, it apologises, and next week another chat makes the same mistake.
- You end up supervising. You can't walk away, because every few minutes it needs a yes, a nudge or a rescue.

Vibe Loop splits that one agent into a team. No agent judges its own work. A change is finished when checks you trust have passed, not when an agent says so. Corrections are turned into automatic checks where possible, so the mistake can't quietly happen again. And the run keeps going on its own until the result is ready for your review or it hits something only you can decide.

## What a run looks like

You open Claude Code in the Claude desktop app, in your project, and say one sentence:

> Run Vibe Loop on this project and fix the empty-cart total.

Here is what happens next, shown on a bug fix in a small shopping-cart project. The pictures come from the kit's recorded demo, which replays an older background-mode run, so they show the steps of a run but not the session names or helpers a session-mode run adds.

**1. A window opens by itself and shows the plan.** The chat you typed in becomes the *orchestrator*. It reads your project, writes a plan, picks or designs the team of agents the job needs and opens the Vibe Loop window (a plain Edge or Chrome app window, with no tabs or address bar). The side panel says in one sentence what is happening. Open "The plan" under it to see what will count as done, which check proves each point, which agents will do the work, and in what order. By default the orchestrator starts the plan straight away. If you'd like to approve it first, say "show me the plan before you start".

![The plan: a finished planner, then a tester, builder, project tests, reviewer and second review, shown as faint outlines because nothing has started yet. The side panel says "Plan ready. The plan is ready and will start by itself." Below it are closed sections: Your request, The plan, What happened and Technical details.](docs/images/1-plan.png)

**2. Agents work, hand off, get reviewed and fix what is found.** The orchestrator opens each agent as its own Claude Code session, listed under your chat, so you can open any of them and talk to it. Each one gets a brief the kit wrote for it, uses its own helpers, and sends its work to Codex for review before handing it on. Here the tester writes the tests first, so the builder's fix is judged by tests it didn't write. The builder's work is then reviewed, the review finds a problem, and the builder fixes it (in session mode, in its same session). The curved line back to the builder is that fix loop. The timeline below the graph shows who worked when.

![Mid-run: the tester is done and the builder is "Fixing". The side panel says a separate AI checked the builder's work as it went and found problems, and the builder is fixing them. A dashed arc labelled "if tests fail" loops back from the project tests to the builder, and the timeline below shows when each one was working.](docs/images/2-fix-loop.png)

**3. Bigger jobs get bigger teams, and unusual jobs get their own graph.** For a larger change the builder and tester work side by side, each with its own helpers and its own review, before the shared checks and reviews. When a job needs an agent that none of the ready-made plans has, such as a visual designer, the orchestrator designs a new graph with that agent in it, saves it in your project and uses it.

![A run where the builder and tester worked side by side and joined at the project tests, followed by the reviewer, the second review and "You". The side panel says everything that ran passed, says that the review of the tester's work was skipped, and gives the sentences to say next.](docs/images/3-team-and-proof.png)

**4. You review the proof and accept or send it back.** Once every check and review has passed, the orchestrator compares the result with what you actually asked for, and fixes any gap in a new revision before it hands the run to you. The run then waits for you, and the side panel tells you what to say. Say "show me what changed" to see the change and its proof (which checks ran and what they returned), then say "accept" to close the run, or say in plain words what is wrong. A send-back is recorded word for word, and the fix runs as a new revision, through all the checks and reviews again. The long arc labelled "you sent it back" in this image is one of those.

![A run that the owner sent back. A long arc labelled "you sent it back" runs from "You" to the planner, and the side panel says "You sent it back. Next, the Planner plans a fix."](docs/images/4-sent-back.png)

**5. It keeps what it learned.** At the end, "What the team will remember" in the side panel lists what the run learned. Your complaint became a project lesson in your own words, plus a proposed check that would have caught the problem. It also records which steps missed it, so later reviews are told to look for it.

![The finished run, accepted after one fix. The side panel says "You accepted it after one fix", offers "Show me the result." to say in the chat, and says the run suggested a new automatic test for the project, with an optional sentence to add it. "What the team will remember (4)" holds the lesson and the rest.](docs/images/5-learned.png)

## The ideas behind it

**The chat is the orchestrator, and every agent is its own session.** The chat you talk to plans the work, opens the agents, makes the judgement calls and checks the result against what you asked. It doesn't write the code. Each agent (a builder, a tester, a reviewer, or any other kind the job needs) is a real Claude Code session running Opus, with its own tools and its own memory. Agents don't share a conversation, so one agent's assumptions can't leak into another agent's judgement. The kit writes each agent's brief, decides what happens next, runs your checks itself, and records everything, so nothing depends on an agent saying it is done.

**Each agent is a lead, and the team stays small.** One builder unless the work has separate parts that can run at once; an agent gets its own Codex review only when the plan marks its part as risky. (Lean loop, 2026-12-03: the text below describes the earlier full-team design where it differs; `docs/HOW-IT-WORKS.md` is current.) Each agent may start its own Sonnet helpers, up to the number its plan gives, when its part needs wide reading and searching; none are required. It gives each a clear brief, and tells the kit about each one so the window can draw it. When its part is done, it asks the kit for a Codex review of its own work, fixes what the review finds in the same session, and only then reports done. The orchestrator picks the smallest team and size that cover what you asked (small, medium, large or research); for a specific change to existing work that can be one agent, your checks and the final review. Anything it thinks worth doing beyond your request goes on a Later list in the plan for you, not into the run. Within the size it picked, the team is never made smaller unless you ask for it in your own words. The orchestrator can always add helpers or agents. It also decides on each of your standard skills (ponytail, Spec Kit and graphify unless you keep your own list in `standard-skills.json` in your global notes folder). The kit checks for itself which of them are installed, so the plan can't claim one it doesn't have or skip one it has as "not installed". Every agent's brief lists the choices, and the audit flags an agent whose report names none of the skills it was meant to use.

**Agents share the project folder unless the plan says otherwise.** In a project that is a git repository, the orchestrator can give an agent its own git worktree when agents would otherwise get in each other's way, for example two agents editing code that overlaps, or builds and tests that interfere when run side by side. That agent commits its work on its own branch, and the kit copies the branch's changes into the project folder before any agent that depends on it starts, and again after each fix. If the same file changed on both sides, the agent gets that back as a finding and decides what the file should say.

**One overall review at the end.** After your checks pass, one Codex review judges the product against your criteria and your request. A finding blocks only when it names the criterion or your words it breaks and points at a place; the rest are notes. Round 1 is the build: it is not done until what you described exists, the checks pass and the review finds no blocking defect, with at most two repair passes before the run stops and tells you plainly round 1 is not finished. Later rounds only improve, and at the round limit (3) the run comes to you with what is still open. Another round only happens for a blocking finding or a high-gain improvement, and each round ends with what improved and what could still be improved. You choose the display each run: none, a picture of the graph, or the live window.

**Fixes reach whoever needs them.** A problem found in the checks or by a reviewer goes to the agent that owns the file it names, even when the check's output only gives a bare file name. When a fix changes one agent's output, the agents that work from that output are sent back in the same round to check their work against it. A finding the reviewer adds after the next round has started still reaches its agent. When the round limit stops a run on findings for one or two agents, the next step is a smaller fix run with just those agents, in their same sessions. Because the final review reads the plan's criteria word for word, the plan names exact files and counts, and the kit warns when the criteria use vague words such as "etc." or "as needed".

**Every correction becomes a check, not a note.** A note in a file can't stop anything. So when a run fixes a mistake, the kit tries to leave something behind that can:

- If the tester wrote a test that fails on the old code and passes on the fix, and one of your existing checks runs it, the project keeps that test automatically.
- A *ban* is a text rule the kit checks on every change, such as "no silent catch blocks in `src/`". A proposed ban that matched the old code but not the fix is adopted the same way.
- Anything that would run a new command, apply to every project, or change how runs are planned waits for your OK.
- You can undo anything the kit adopted on its own.

**Learning is kept per project and globally.** Lessons about your project's code live in that project's `.vibe-loop\lessons.md`. Facts about a tool or host that are true anywhere ("this CLI cannot open X") are kept as global notes in your user folder and read by every project. A proposed lesson does nothing until you approve it. Approved lessons go into the briefs of the agents they fit. A change the orchestrator proposes after a run names the number it should lower; once approved it is on trial for three runs, and the kit switches it off by itself if that number did not improve. Agents can also report an obstacle they hit, such as a fact about a tool, and it is saved as a proposed note, never as a rule. The kit refuses a global note that names your project or contains anything that looks like a secret, an email address, a link or a file path.

**It runs on its own until it's done or genuinely blocked.** The orchestrator makes the routine decisions itself, logs each one with how to undo it, and saves everything else for one list at the end. It stops early only for:

- a password, account, payment or paid service you haven't provided;
- anything irreversible or public: pushing, deploying, publishing, sending, deleting outside the project, changing system or security settings, or spending money;
- a question where a wrong guess would waste most of the work and there's no safe default;
- being stuck after three genuinely different approaches;
- the kit's own time, attempt and budget limits.

Even then it finishes everything that doesn't depend on the blocker, writes a handoff note, and asks all its questions at once.

**You don't have to watch it.** Each agent's session tells the chat when it finishes a turn, and the chat checks in every 10 minutes as a backup, so it reports back by itself when the run ends or needs you. An agent that goes quiet is sent a reminder; if it stays quiet, the chat tells you which agent it is. An agent waiting on a long job of its own, such as generating speech, says when it expects to have news, and isn't reminded before then. An agent whose output the next agent needs can hand it over as soon as that part is final, so the next agent doesn't wait for its review to end. An agent that can't use the shared browser says so at the top of its report and asks the chat what to do, rather than working around it. Windows shows a notification when a run ends or needs you; set `VIBE_LOOP_NOTIFY=off` to turn notifications off. Details are in [How it works](docs/HOW-IT-WORKS.md#while-it-runs).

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

![Annotated legend of the Vibe Loop window. A run in progress with numbered callouts: a straight handoff, an S-shaped handoff that changes row, a dotted optional line, and an arc with a chevron where failed tests send the work back to the Builder. Below them, the dashed "if tests fail" arc as it looks before anything goes back. Then each role's symbol and colour: Planner, Investigator, Specialist, Builder, Tester, Project tests, Reviewer, Second review and You. Last, one role in each state: Planned (an outline with no word), then Working, Waiting, Done, Passed, Tests failed, Stopped and Didn't run, each shown by the word under its name.](docs/images/legend.png)

- **Each symbol is an agent.** The name says who (agents added for a particular job appear the same way, with their own names), and the word under it says what that agent is doing: Working, Waiting, Done, Passed, Stopped, Skipped or Didn't run (no word yet means it hasn't started), or a short reason when something went wrong, such as "Unreadable reply". Hover over an agent, or tab to it, for one line about its job; click it for what it was asked and what it did. Colour and shape show the kind of agent: the planner is a blue hexagon, the builder a green square, the tester a green circle, the investigator and specialist cyan diamonds and triangles, the reviewers teal octagons. "Project tests" is a grey bar: your project's tests, run by the kit rather than by an AI. "Second review" is a different AI reading all the work again. "You" at the end is your review.
- **Lines show handoffs, and their shape says what kind.** Work flows left to right (top to bottom on a narrow window). A straight line stays on the main path. An S-shaped line is a branch or a join, for example when the builder and tester work side by side. An arc above the main path, with a small arrowhead in the middle, goes *back*: failed checks, review findings, or your send-back. A dotted line is optional and runs only if needed.
- **States show what each agent is doing.** A faint dashed outline means planned. A bright white core with a breathing glow means working now. A filled core means finished. A small core means waiting; hover over it to see what for. A cross means failed, a white square means stopped while it worked, and a dotted outline means the run ended before that step ran.
- **The timeline**, "When each one was working", has one row per agent and a one-line key, so you can see who worked when and where the work was handed on.
- **The side panel** starts with one short card: what is happening now, whether it needs you, and the outcome once there is one. When it needs you, it gives the exact words to say, with a Copy button, because you always answer in the chat; the window only shows progress. A stopped run says what happened, why if it is known, and what you can say next. A skipped review, a step that didn't run or a failed test is always said in the card, never only in the details. While a run is going, the card shows "Last activity N min ago"; an agent that has gone quiet says "Gone quiet", and a run whose runner has stopped altogether says "Not responding".
- **Everything else is one click away.** Closed sections under the card hold your full request, the plan (what counts as done, why this plan, the team), what happened, what the team will remember, and the technical details: the runner's own report, file paths and counts.

Hover over a step for its details. You can drag a step to get a better view; double-click it or press Escape to put it back.

## Quick start

### What you need

- Windows with Windows PowerShell 5.1 (built in).
- [Node.js](https://nodejs.org/) (tested with version 24).
- Microsoft Edge or Google Chrome, for the window. Without either it opens a normal browser tab.
- The [Claude desktop app](https://claude.ai/download) with Claude Code, signed in. Agents run as sessions only there; anywhere else Vibe Loop runs in background mode (see Limits).
- The [Codex CLI](https://github.com/openai/codex), installed and signed in, for the reviews. This one is optional.

Without Codex, the kit runs each review through Claude instead: a fresh `claude -p` process gets the same prompt, can only read and search the project, and had no part in the build. The review record says which reviewer ran. With neither CLI installed, every review is recorded as unavailable and shown as such, never as passed.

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

This adds the role files, a `.vibe-loop` folder and a short marked section in the project's `CLAUDE.md` and `AGENTS.md`. That section tells the agent how to use the kit and its lessons, and ends with a one-line note that the codebase is the agent's own to build on, while what runs is still only the plan you were shown. You can run it again safely: it updates files it installed earlier, and if you edited one, it reports a conflict and changes nothing.

Then open `.vibe-loop\checks.json`. This file is your finish line:

- `sourcePaths`: the files or folders the builder may change, such as `["src"]`.
- `testPaths`: where tests live, such as `["tests"]`. The builder must leave these alone.
- `checks`: commands that prove the work, such as your test suite. Setup suggests some under `proposedChecks`; move one into `checks` only if you know what it runs.
- `artifacts` (optional): built output and the source it is built from, such as `[{"output":"dist","source":"src"}]`. The kit fails the checks when the newest file in the output is older than the newest file in its source, so a forgotten rebuild doesn't pass.

```json
{"id":"suite","exe":"npm","args":["test"],"expect":"exit 0"}
```

A check runs with your Windows account's permissions, so choose commands that stay inside the project and need no input. If you leave `checks` empty, the orchestrator may confirm your project's own existing test command by itself. It records that as a decision and lists it for you at the end.

### 5. Say the sentence

In Claude Code in the Claude desktop app, in your project (in Codex or a terminal it runs in background mode):

> Run Vibe Loop on this project and fix the empty-cart total.

You can also type `/vibe-loop` in Claude Code. The window opens, the plan appears, and the run starts. The chat says in one line whether it is running in session mode or background mode. You'll hear from it again when it's ready for your review or when it needs something only you can give.

### On a Mac

On macOS the kit runs in session mode under PowerShell 7. With [Homebrew](https://brew.sh/) installed, get PowerShell, Node.js and git:

```sh
brew install powershell node git
```

You also need Claude Code in the Claude desktop app, signed in. Codex is optional, as above. Then clone the kit, install the skill and set up a project from its folder:

```sh
git clone https://github.com/WilliamEbong/vibe-loop-kit ~/vibe-loop-kit
pwsh ~/vibe-loop-kit/install.ps1
pwsh ~/vibe-loop-kit/bootstrap.ps1 -Project .
```

After that, step 5 is the same. The installed skill runs the kit with `pwsh`.

Some parts are not available on a Mac: the live window, the graph picture, the demo and its shortcut, background mode (`start.ps1` and `codex/run.ps1`), `cleanup.ps1` and notifications. Every run uses display `none`, so the chat does not ask which display you want.

## Everyday use

Just talk to the chat. It runs the commands for you.

| You want to | Say |
|---|---|
| See and change the plan before anything runs | "Show me the plan before you start." Then ask for changes, such as "put the tester first". Each change becomes a new numbered revision, and nothing runs until you say go. |
| Accept a finished run | "Accept." |
| Send work back | Say what's wrong in your own words, for example "the title is cut off on a phone". The fix runs as a new revision through every check and review. |
| Approve a lesson or held item | "approve L-007" for a project lesson, "approve G-003" for a global note. To turn on a proposed ban, set it to `on` in `.vibe-loop\bans.json`. To adopt a proposed check, add it to `checks` in `.vibe-loop\checks.json`. |
| Undo something the kit adopted on its own | "Undo T-001", using the ID the window showed. The chat runs `loop.ps1 -Action Undo -Item T-001`. |
| Check that every agent did its part | "Audit this run." The chat lists, for each thing Vibe Loop promises (a session per agent, helpers, reviews, checks, your review, what was learned), whether the records show it happened. |
| Pick up after an interrupted chat | Ask for "the Vibe Loop status". It tells you what the run is doing now, how long since the last activity, and the next step. The plan, a readable session log and a handoff note are saved in the project's `.vibe-loop\sessions` folder, so a new chat continues where the old one stopped. |

**Tidying up.** Each window's server stops by itself 5 minutes after no page is showing it, unless a run is still in progress. To stop any leftover servers that no page is using and delete session folders older than a week:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\vibe-loop-kit\cleanup.ps1"
```

Add `-WhatIf` to list what it would do without doing it.

## Cost and limits

**It uses a lot of tokens, on purpose.** Separate agent sessions, their helpers, separate reviews and a fix loop cost far more than a single chat, because you are paying in tokens for the supervision you would otherwise do yourself. Use it for changes you care about, and a normal chat for small tweaks.

The team grows with the job, so the cost does too. In background mode, these are the kit's own counts for one passing round (a session-mode run costs more, because every agent is a full session with its own helpers):

| Team size | Model calls | Prompt text, compared with no team | Rough tokens |
|---|---|---|---|
| No team | 4 | 1× | about 60,000 |
| Small | 6 | 1.1× | about 90,000 |
| Medium | 10 | 2.1× | about 150,000 |
| Large or research | 14 | 3.2× | about 210,000 |

The token figures allow about 15,000 tokens per call, so they are upper estimates; helper calls are smaller. Checks and bans cost no model calls. The team is only made smaller when you ask for it in your own words.

Each run records how it went (team, fix rounds, what was caught, calls, tokens and minutes) in `.vibe-loop\measurements.jsonl`, and the planner sizes the next team from the recent runs. Each plan also gets a time budget: the time the last similar run took, times a fraction you choose (`budgetFraction` in `.vibe-loop\checks.json` for one project, or in `settings.json` in your global notes folder for all of them; 0.5 asks for runs twice as fast, and 1, the default, asks for no cut). The chat tells you when half of it is used and when it is passed, and the final report shows each agent's minutes against it and says plainly if the run went over.

**Limits:**

- **Windows first.** Everything runs through Windows PowerShell 5.1. On a Mac only session mode runs, under PowerShell 7 (see "On a Mac").
- **Starting plans.** The kit ships a catalog of 76 ready-made starting plans in seven packs in `defaults/`. The planner can use one as it is, adapt it, or plan from scratch, and the window says which. See `defaults/README.md`.
- **Plan approval is per chat, not per person.** Starting a plan checks the session, project, host and displayed revision, but it can't tell which chat sent the request. Keep the session in the chat where you planned it.
- **Background mode is the fallback.** In a terminal, in Codex, or anywhere the chat cannot open sessions, the kit's script runs the agents as one-shot calls with no tools of their own; they are not sessions. Only the two built-in graphs run there, so a job that needs another kind of agent has to be run from the Claude desktop app. The chat, the window and the status all say plainly which mode is running.
- **The older entry points don't do all of this.** `codex\run.ps1` on its own (the direct runner) and the native Claude workflow start work immediately and don't write the event stream, so the window can't follow them. The native workflow also skips the Codex review and doesn't read or file global notes. Both are kept only for existing scripts. Use the skill.

More detail, including every message a run can end with and how routing works, is in [How it works](docs/HOW-IT-WORKS.md).

## Troubleshooting

| What you see | What to do |
|---|---|
| "running scripts is disabled on this system" | Run the kit's scripts the way this page shows, with `powershell -NoProfile -ExecutionPolicy Bypass -File ...`. That allows only that one script to run, only that once. |
| The chat doesn't know what Vibe Loop is | Run `install.ps1` (step 3), then start a **new** Claude Code or Codex session. |
| The run ends in **SETUP NEEDED** | `.vibe-loop\checks.json` has no confirmed finish line. Fill in `sourcePaths`, `testPaths` and at least one check (step 4). |
| The window didn't open | The chat prints a local link, so open that. To choose how the window opens, set `VIBE_LOOP_VIEWER` to `app` (the default), `browser` or `none`. |
| The window went blank after a while | The server stops 5 minutes after no page is showing it, unless a run is in progress. The chat restarts it on the same link at its next step of the run, or when you ask for "the Vibe Loop status". |
| The window says "The second review didn't run" (the report says "Codex review skipped") | The Codex CLI isn't installed or failed. The run still finishes, but without that cross-check. |
| The window says "Not responding" | The runner stopped without finishing. Ask the chat "Why did it stop?"; it explains from the session log and can run it again. |
| The run ends in **STOP** | It needs a decision from you. Read the reason in the window. Changes already made stay in your project. |

## Credits

Two pieces of work shaped this kit:

- Lauren Tan ([@poteto](https://github.com/poteto)), for her talk [All Code Is Slop (Except Mine)](https://www.youtube.com/watch?v=O_zcc6Xl12g): ban the things agents misuse, review the proof rather than the diff, turn every correction into a check, and grow from single agents to graphs to a loop that improves itself.
- Anthropic, for [How we built our multi-agent research system](https://www.anthropic.com/engineering/multi-agent-research-system): a lead agent with parallel subagents, the plan saved to memory, detailed briefs, findings written to files, and a final citation pass.

The kit combines these ideas and substantially reworks them.

## Licence

[MIT](LICENSE).

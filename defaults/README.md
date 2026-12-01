# Vibe Loop workflow defaults

Ask the chat: **“Use Vibe Loop to check whether our two public health indicators are comparable. Show me the starting graph.”** The orchestrator can find a default, inspect it, tailor it to the supplied files and confirmed checks, and show it in the Vibe Loop window. Ask for a revision in the same chat. When no default has every agent the job needs, the orchestrator designs a new graph, saves it in the project and uses it.

[Browse all the defaults and conditional playbooks](CATALOG.md).

## Start with these

| Work | Try this default | Useful decision it produces |
|---|---|---|
| Comparing two public health indicators | `health-indicator-crosswalk` | Can the two series actually be compared across age ranges, denominators, definitions and dates? |
| Human expression analysis | `human-expression-design-audit` | Is the requested contrast estimable given the sample sheet and batches? Stop before fitting a confounded contrast. |
| Biomedical evidence synthesis | `study-family-linkage` | Which abstracts and follow-up papers are the same underlying study and would otherwise be counted twice? |
| Financial prediction | `forecast-baseline-challenge` | Does a frozen candidate beat a cheap baseline at the forecast horizons you actually care about? |
| Historical macro data | `macro-vintage-replay` | Does the signal survive when it sees only the information published at the decision time? |
| Interviews and social clips | `interview-paper-cut`, then `social-clip-adaptations` if needed | Can you make a shorter edit that still represents what the speaker meant? |
| Reverse engineering and compatible rebuilds | `rea-package-asset-diff` or `clean-room-interaction-parity` | Which owned assets changed, or which observable interaction must an independent implementation reproduce? |
| Qualitative coding | `codebook-drift` | Did the definition change, or did the sample change? Compare the same passages under both frozen codebooks. |
| Online courses | `course-learner-path` | Can the learner reach the required end states, including alternate and keyboard-only paths? |
| Image and asset libraries | `asset-attribution-ledger` | Which local assets have sufficient evidence for the proposed use and which need a decision? |

**Example: two public health tables.** Start with an indicator crosswalk. If a denominator is missing, keep the affected comparison on hold. If both definitions match and age structure differs, consider a separate age-standardization plan; keep rates crude where the strata or weights are unavailable. An unchanged signed-off crosswalk can be reused. This links two jobs by a finding without automatically paying for two runs.

**Example: a trading signal.** A strong backtest on revised macro data earns a vintage replay before any model tuning. If the advantage disappears with the correct release dates, record that and stop. If it persists, compare against a frozen baseline out of sample. Add transaction-friction analysis only for a question about a tradable strategy.

## Teams

Every default runs as a team. Each agent has its own Codex review and its own Sonnet helpers, for example two for evidence-heavy work such as `answer-citation-audit`, whose reviewer helpers have separate jobs (one resolves the citations, the other looks for contradicting passages). The team and the reason for it are part of the draft; `node defaults/catalog.cjs show ID` lists them and CATALOG.md shows them for every default. A team never gets smaller than the size default for its job unless the owner asks for that in their own words. The orchestrator may add helpers or agents, and the window shows the change against the default.

## Browse and make a working copy

From the kit folder:

```powershell
node defaults/catalog.cjs list
node defaults/catalog.cjs list creative
node defaults/catalog.cjs paths
node defaults/catalog.cjs path public-health-comparison
node defaults/catalog.cjs find "bioinformatics"
node defaults/catalog.cjs show macro-vintage-replay
node defaults/catalog.cjs draft macro-vintage-replay "Test whether revisions explain the apparent signal" --out "$env:TEMP\vintage-starter.json"
node defaults/catalog.cjs draft scratch "Describe the new job" --out "$env:TEMP\scratch-starter.json"
```

`node defaults/catalog.cjs graph ID` prints a default as a graph: its agents, their jobs, helpers and reviews, and which agent follows which. A graph is a starting point. Add the agents the job needs, adapt each job to the actual inputs, check IDs and scope, and save the result in the project with `loop.ps1 -Action SaveGraph`. `draft` makes a background-mode proposal; in session mode use `graph`, and the orchestrator writes the session proposal around it. Pick a new output filename for each working copy. A scratch draft leaves its briefs and acceptance criteria empty for the orchestrator to write. None of these commands start agents. The approved plan is the project-specific copy. A later catalog edit cannot silently change it.

Ten conditional playbooks connect related defaults. Their edges name the evidence that justifies starting another job. Show the proposed chain in chat, preview the current stage in the viewer, and seek approval for each new run. An open question can end a playbook.

The recipe's steps describe responsibilities. When a step needs its own agent, such as a visual designer or a data engineer, give it its own node in the graph. A default can also have a script-written check or a human adjudication requirement. A model can author a script from scoped text; actual media processing, local data queries and external retrieval require appropriate tools, inputs, and execution evidence. In background mode (hosts that cannot open sessions) the kit's script gives agents text only and no tools. Have the owner/team provide authorized aggregate or deidentified summaries suitable for the chosen model; a local viewer does not make a hosted model local. Keep direct identifiers, credentials, raw personal records and unpublished sensitive transcripts outside model-bound paths. Where the necessary evidence or capability is missing, add the agent or tool that supplies it, or report the missing dependency. Never claim an experiment, render, comparison or playback took place without evidence.

## Why these defaults

The defaults come from recurring jobs in research, data, media, course and knowledge projects, chosen from their public descriptions and methods rather than from repository names alone. Pack names organize discovery; they do not restrict how a planner can combine ideas.

Each record links to sources. Project links explain where the workflow fits; standards and methodological documentation explain checks. The proposed graphs are our design. Examples: [PRISMA-S](https://www.prisma-statement.org/prisma-search), [Statistics Canada table symbols](https://www.statcan.gc.ca/en/concepts/definitions/guide-symbol), [ALFRED vintage data](https://fred.stlouisfed.org/docs/api/fred/alfred.html), [W3C caption guidance](https://www.w3.org/WAI/media/av/captions/), [FFmpeg filters](https://ffmpeg.org/ffmpeg-filters.html), [clean-room tool project](https://github.com/storytold/craft-anything), [Anthropic's workflow patterns](https://www.anthropic.com/research/building-effective-agents).

Each default names when it does not apply. Search and draft generation are deterministic and local. The catalog itself starts no session, scheduler, subscription, external message, order, trade or publication; the orchestrator opens the sessions.


## What improves from one run to the next

For a recurring job, the tester receives a preset-specific measure. The reviewer compares a proposed workflow change with the baseline using reserved evidence and records exceptions. Only propose a reusable condition when the comparison supports it; a one-off or inconclusive run ends without an update. Once the owner approves the lesson, the next draft for that project and preset can cite it. If independent replay later reverses the benefit, recommend retirement to the owner. Changing a recipe, running an experiment, or activating a new check requires its usual approval.

Use `node defaults/catalog.cjs show caption-repair` to inspect feedback and skill/tool assignments. Use `node defaults/catalog.cjs next caption-repair` for known downstream stages (an empty list means stop). Add `--project <project-folder>` to a named draft to read approved notes tagged for the same preset. The project-local lesson row must use the review format `Preset caption-repair: <conditional rule>`. Proposed, retired and unrelated rows are excluded from the draft. Other project lessons continue through the host's existing planning path.

Role bindings provide specific work instructions such as checking ffprobe stream reports, resolving a cited passage or reviewing actual playback evidence. They do not install software or change worker permissions. The planner resolves availability for the current project. A tool-dependent deliverable remains pending until its output exists.

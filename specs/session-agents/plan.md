# Plan

`contract.md` (here) states the shapes; `docs/EVENT-CONTRACT.md` A24 points to it. Owners:
- **controller (loop.ps1, codex/run.ps1, codex/session.ps1, sanitize.ps1, defaults/catalog.cjs, tests).**
  - Graph JSON: `catalog.cjs graph <id>`, `SaveGraph`, validation, `GRAPH:`/`RUN:` plan lines bound by planHash.
  - Session-mode Propose and Approve; baseline snapshot; brief files.
  - Actions Next, Wait (session), Register, Helper, Review, NodeDone, Checks, ReviewerVerdict, FinalReview, Audit.
  - Kit-run Codex with process evidence; gaps, bans and learned tests with proof; measurements.
  - Team cuts need owner words (I5, D10); Log takes paths (I4, D11); "planned" wording (I3).
- **viewer (viewer/*, demo/*).** Draws the graph from `graphSpec`, node sessions and states, helpers from records.
- **instructions (SKILL.md, roles, templates, README, docs).** The orchestrator's session-mode steps; background mode
  labelled.

Tests (`tests/session.tests.ps1`): fake `codex.exe`, fake agent actions; one check per behaviour through loop.ps1.
Then the live proof runs in REQUIREMENTS section 4.

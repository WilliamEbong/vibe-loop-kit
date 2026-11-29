# Plan

Contract A20 (docs/EVENT-CONTRACT.md) states the shapes. Owners:
- **opus1 (codex/run.ps1, loop.ps1).**
  - Heartbeat file `heartbeat.json` in the live directory, written every 30 s through a temporary file and a rename.
  - Activity tracking: stdout or stderr bytes, or CPU time of the process tree, changed. The Claude engine moves to `--output-format stream-json --verbose`, so a call shows output while it works; JsonAnswer takes the last result.
  - `stallMinutes` in checks.json, with a `stalled` event, one retry and a STOP.
  - Status `state`, `lastActivitySeconds` and `next`.
  - `Approve -Detach`, which starts the run detached and returns at once (for hosts without background tasks).
  - `-Action Wait -Seconds N`, which returns when the state leaves running or after N seconds, whichever comes first.
  - A call to `notify.ps1` at each terminal state, once each.
- **opus2 (notify.ps1, viewer/server.cjs, skill, contract, README facts).**
  - `notify.ps1 -Title -Text` shows a Windows toast through WinRT, falling back to a tray balloon. `VIBE_LOOP_NOTIFY=off` turns it off. `VIBE_LOOP_NOTIFY_LOG=<file>` appends one line instead, for tests.
  - server.cjs appends a synthetic `{kind:"heartbeat"}` event, built from heartbeat.json, to what it serves.
  - Skill: the start-and-wake steps for Claude Code and for Codex.
- **opus4 (viewer/app.js).** Last-activity age, the stalled state and the dead state, in plain words.

Tests:
- notify, stubbed;
- server heartbeat injection;
- runner killed gives dead; a silent fixture agent gives stalled, one retry and a truthful stop;
- Detach returns at once and the end state can still be found;
- one notification per terminal state;
- viewer states from fixture events.

Then one live check on Claude Code: a run longer than the host's command limit ends with the orchestrator reporting without being asked.

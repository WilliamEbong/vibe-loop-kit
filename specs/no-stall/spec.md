# No stall

The owner should never find a run sitting idle because nobody was watching it. Inside a run, the runner sequences the agents, so they cannot deadlock on each other. The gaps are all around the edges:
- the orchestrator's chat stops watching when a run outlives the host's command time limit;
- an agent that hangs still reads as "working" until its per-call limit;
- nothing wakes the chat after a compaction;
- nothing tells the owner the run has ended.

What the owner gets:
1. **Start and wake.** The orchestrator starts the approved run as a background task that the host tracks, so the host wakes it when the run ends. On every wake it reads the plan, the session log and Status, reports the outcome, and carries on: a fix round, held items, the final report. A run never needs a foreground command that is longer than the host allows. Where the host supports it, a self-check every 10 minutes is a safety net while a run is live, and it is cancelled at the end.
2. **Heartbeat and stall detection.** Every 30 seconds the runner writes a heartbeat with the time, the current agent and when that agent last showed output or process activity. An agent with no activity for `stallMinutes` (default 6, set in checks.json) is marked stalled. The runner then ends it and retries it once within the budget, and if it stalls again the run stops with a plain reason. If the runner itself dies, the heartbeat's age shows it.
3. **Truthful Status.** `loop.ps1 -Action Status` says running, waiting for you, finished, stopped, stalled or dead, how long ago the last activity was, and the next step. It works these out from the heartbeat and the events, never from stale state.
4. **Window.** While a run is live, the window shows "Last activity N min ago" and a plain stalled state on the agent and in the panel ("The Builder has gone quiet. Trying once more." / "The Builder went quiet again, so the run stopped."). A dead run has its own state.
5. **Notify.** When a run finishes, is waiting for the owner, is blocked, or stalls and stops, the kit raises one Windows notification and the host adds its own where it has one. `VIBE_LOOP_NOTIFY=off` turns the kit's notification off.

Out of scope: retrying a stalled agent more than once, remote or phone notifications, and changes to how agents are ordered.

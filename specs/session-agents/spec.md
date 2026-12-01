# Session agents

The first real run showed that Vibe Loop's "agents" were hidden one-shot calls with every tool off, and that only two
graph shapes existed. William needs each agent to be a real session he can open: an Opus lead with its own Sonnet
helpers and its own Codex review, on whatever graph the job needs.

What the owner gets:
1. **Real sessions.** In the Claude desktop app the orchestrator chat opens every agent node as its own session,
   on Opus, in the project folder. Fix rounds go back to the same session, so it remembers what it did.
2. **Any graph.** The two built-in shapes, the 76 catalog drafts and custom graphs share one JSON form. When no
   default fits, the orchestrator saves a custom graph in the project, with the reason, and reuses it later.
3. **The kit decides and checks.** One command says what to do next. The kit writes each agent's brief, runs every
   Codex review, check and ban itself, and refuses "done" without the gate's record.
4. **Full team.** Helpers and reviews are never cut below the size default without William's own words.
5. **Proof.** An audit command prints each required behaviour as met or not met from the records, and checks the
   agents' own transcripts for their real Sonnet helper calls.
6. **The log takes paths.** Decisions that name files are no longer refused.

Out of scope: tools for background mode, cloud sessions, cost dashboards.

# Owner review
A run that passes its checks, the reviewer and the Codex review is not finished until the owner looks at it. The outcome is "Passed, waiting for your review". The owner says accept, or says what is wrong. Accept closes the run. A send-back records the owner's words, and the planner proposes a fix as a new revision. The owner approves it like any revision, and the run goes back through build, checks, reviewer and Codex review to owner review again. Send-backs per session are limited to the project's maxRounds, and every fix run keeps its own round and time budgets.

A send-back teaches three things, each visible in the viewer:
1. A lesson in the owner's words. It is filed in the project lessons, or as a global note when it starts with `Global: ` and names nothing in the project. It is filed as approved, because the owner confirmed the wording by approving the fix revision.
2. A proposed check that would have caught the miss. It goes into `proposedChecks` and waits for the owner, never into the confirmed checks. If no check is possible, the reason is recorded.
3. A review gap: which gates passed what the owner rejected, and the category they missed. Later runs in the project give the reviewer and the Codex review the latest gaps.

The viewer shows the planner's lessons used, the owner as a final node (waiting, accepted, sent back, with a return arc), and "Learned from this run". The legacy direct runner and the native Claude workflow behave as before.

Part two (A15): builder, tester and reviewer work as leads. A lead can plan, send up to five read-only scouts, and have its own output reviewed by Codex before it hands on, with a bounded fix loop. The final loop is checks, bans, the reviewer and an overall Codex review; owner review is optional per plan. Every catch goes back to the agent that owns it and leaves something enforceable where it can. A proven test or ban is adopted, with undo. Anything else waits for the owner, or is kept as a note with the reason. Sizes are plan fields bound by approval.

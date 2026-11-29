<!-- vibe-loop:start v2 -->
When the owner asks for Vibe Loop, use the vibe-loop skill. It plans in the viewer window and, unless the owner asked to see the plan first, starts the shown plan itself and works until the result is ready for the owner's review or it is genuinely blocked. What runs is always exactly the plan shown. The kit and skill source live in {{KIT}}.

Read .vibe-loop/lessons.md first. Use observed and approved rows and ignore proposals. On the owner's explicit request to approve a lesson, change that row to approved. Never change checks during a run.

Lessons about this project's code stay in .vibe-loop/lessons.md. Facts about a host, tool or model that hold in any project are global notes: read the approved ones with `node {{KIT}}/notes.cjs read`, and on the owner's request to approve one, run `node {{KIT}}/notes.cjs approve G-00N`. When a mistake could be caught by a test, lint rule or type, propose that check instead of only writing a note.

This codebase is yours. What it's for and how it's built are your call, and you are going to be the one that keeps building on it.
<!-- vibe-loop:end -->

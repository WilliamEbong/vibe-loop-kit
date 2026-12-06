# macOS support and review without Codex

## Why

Someone on a Mac with only Claude Code wants to run the loop. Today the kit assumes Windows PowerShell 5.1 and a Codex CLI for its reviews.

## What changes

1. **macOS.** Session mode (`loop.ps1`, the `/vibe-loop` skill, `bootstrap.ps1`, `install.ps1`, the `.cjs` helpers) runs on macOS under PowerShell 7 (`brew install powershell`) with the same behaviour as on Windows: plan, sessions, checks, reviews, rounds, lessons. Windows PowerShell 5.1 keeps working.
2. **Review without Codex.** On any computer where the Codex CLI is not found, the kit runs each review as a blind Claude review: a fresh `claude -p` process that gets the same prompt, reads the project read-only, has no part in the build, and answers in the same VERDICT / FINDING format. The review record says which reviewer ran. With Codex installed nothing changes.

## Out of scope

- The viewer, the graph picture and the live window on macOS. Off Windows, display is always `none` and the skill does not ask.
- Background mode (`start.ps1`, `codex/run.ps1`), the demo, the desktop shortcut, `cleanup.ps1` and Windows toast notifications on macOS.
- Renaming "Codex review" in events, gate names or messages.

## Done when

- The session-mode tests pass on `macos-latest` and `windows-latest` in GitHub Actions, and still pass locally on Windows PowerShell 5.1.
- A test covers the fallback: no Codex on PATH, a fake `claude` answers, the review passes or returns findings as Codex would.
- One real blind review through the real `claude` CLI returns a parsed verdict.
- The README says how to set up on a Mac and what happens without Codex.

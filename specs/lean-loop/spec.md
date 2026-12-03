# Lean loop (session mode)

Source: `build-docs/lean/BRIEF.md` (requirements L1-L7, decisions D1-D9). This session builds D1-D7 and D9; D8 is the
second session's.

## What changes

1. Gates (D1-D3): checks and bans, then one final Codex review of the product. Per-agent review only on a node the
   plan marks risky; reviewer session only when the owner asks; no separate intent step. Findings must cite a
   criterion or the owner's words and a place, else they are notes. Second review verifies only. Round limit 2;
   open findings go to the owner.
2. Planning (D4): smallest team; criteria only from the owner's sentences (Propose warns); independent agents start
   together. Propose and NodeDone refusals that police process are removed.
3. Size (D5): skill near 9,000 characters, briefs near 4,000 plus task and criteria; reports are three short parts.
4. Display (D6): `-Display none|image|live` at Begin.
5. Measurement (D7): elapsed and agent minutes, sessions, review calls, rounds, tokens from transcripts; the audit
   compares with the last comparable run.

6. Gain-ranked rounds (owner, 2026-12-03): the final review rates what is left high, medium or low and names what is
   fine; another round (limit 3) only for a blocking finding or a high-gain item, on the top three areas, fine areas
   frozen; every round ends with "improved this round" and "could still be improved"; the performance record names the
   number furthest behind, where the run's one proposal aims.

7. Round 1 is the build (owner, 2026-12-03): it ends only when built to plan, checks passing, no blocking defect;
   at most two repair passes (still round 1, each a first-pass miss), else the run stops saying round 1 is not
   finished. Rounds 2 and 3 only improve.

## Done when

The touched suites pass, `build-docs/lean/RESULT-lean-run.md` records sizes before and after and what only a real run
can prove.

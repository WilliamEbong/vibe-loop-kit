# Cheap self-improvement (session mode)

Source: `build-docs/lean/BRIEF.md`, decision D8. Second of two sessions; builds on the lean loop.

## What changes

1. (a) The planner's `lessonsUsed` may name a kind (`L-003:builder`); a row's own `kind:` is the default. The kit puts
   the chosen lessons and notes into those agents' briefs. Propose refuses more than 1,500 characters per kind.
2. (b) At the end of a run the measurement record lists the active lessons, and `lessons.cjs settle` writes
   `sessions/<id>/performance-r<rev>.md`: this run's numbers against the median of up to five earlier comparable runs.
   No model call. The text is printed in the run's end output.
3. (c) The skill's step 7: at most one proposed change per run, tied to a recorded problem, filed as a lessons row
   that names the number it should lower (`sign:`) and the agent kind (`kind:`); checks and scripts preferred over
   standing text.
4. (d) `lessons.cjs approve` puts a row with a sign on trial for its next three measured runs, one per kind (others
   wait). Each trial run adds its difference against earlier runs without the change; after three, a mean that is not
   lower switches the row to `off` and says so.
5. (e) An approved lesson used in four or more measured runs whose sign (else agent minutes) was no lower than in
   comparable runs without it is named for retirement; the owner decides.

One store: `lessons.md`. Trial progress lives in the row's last column.

## Done when

`tests/lessons.test.cjs`, `tests/skill-text.test.cjs`, `tests/session.tests.ps1` and `tests/owner-review.tests.ps1`
pass once; `build-docs/lean/RESULT-self-improve.md` says what only real runs can show.

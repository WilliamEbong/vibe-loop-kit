'use strict';

// One held-out evaluation per proposed change. A fresh case is needed after tuning.
const guidance = new Map();

function family(measure, change, stop, cases) {
  for (const [id, metric] of Object.entries(cases)) {
    if (guidance.has(id)) throw new Error('Duplicate feedback recipe: ' + id);
    guidance.set(id, {
      measure: measure + ' Track ' + metric + '. Use the same reserved inputs for both routes; log analyst effort or role calls.',
      change: change + ' Propose the workflow lesson for owner approval only if a fresh held-out case improves the target with no material regression. Recommend owner retirement if a later independent replay reverses the benefit.',
      stop: 'For an unchanged or one-off case, use the existing check and record no update. Use a fresh holdout after tuning. ' + stop,
    });
  }
}

family(
  "Count source-grounding errors and missed uncertainties on a second, independently annotated packet.",
  "If the same evidence error recurs, add the narrow provenance or discrepancy check that would have caught it.",
  "Keep disputed claims unresolved. Improve provenance checks only; individual findings do not become medical or investment decisions.",
  {
    "filing-change-brief": "accession, acceptance date, restatement and segment-total errors",
    "investment-thesis-falsifier": "unsupported premises or confused reporting periods in contemporaneous filings",
    "answer-citation-audit": "unresolvable citations and missed contradicting passages",
    "essay-source-counterreading": "locator, quotation and contrary-evidence errors",
    "job-evidence-match": "unsupported resume claims and falsely filled requirement gaps",
    "estimate-extraction-audit": "wrong effect scale, adjustment set or unlocatable estimates",
    "research-gap-triage": "shortlisted questions lacking a measured endpoint or comparator",
    "course-research-refresh": "stale answer keys or locked material changed without approval"
  }
);

family(
  "Freeze reference times, available-at times, affected entities and a chronological holdout. Compare checks and paired outcomes with the existing baseline.",
  "Propose a cutoff, lineage or scoring check only after a missed case reproduces on archived data. Preserve all candidates and the declared comparison.",
  "Hold the comparison if availability dates or event definitions are ambiguous. A winning backtest cannot authorize a trade or strategy change.",
  {
    "macro-vintage-replay": "future revisions or ambiguous same-day releases entering a historical replay",
    "forecast-baseline-challenge": "label overlap, horizon-specific paired error and untouched-period baseline performance",
    "probability-forecast-audit": "prematurely revealed outcomes and event-level calibration by declared horizon",
    "paper-strategy-friction": "accounting discrepancies against hand calculation and no-trade control",
    "travel-radar-dry-run": "retrospective price leakage and cross-midnight or missing-quote errors",
    "fare-anomaly-audit": "expired quotes and timezone, occupancy or trip-direction mistakes"
  }
);

family(
  "Use a versioned fixture with ordinary, missing, ambiguous and repeated records. Independently reconcile retained IDs and exceptional rows.",
  "Convert a reproducible mapping or reconciliation failure into a narrow fixture and keep its original provenance.",
  "If identities, definitions or suppression status remain ambiguous, quarantine the affected rows and retain the existing mapping.",
  {
    "feed-change-triage": "unaccounted rows, false quarantines and real zeros converted to missing",
    "portable-sheet-round-trip": "changed IDs, blank semantics, formulas and parsed cell values",
    "literature-search-replay": "export hash, retained unique IDs, duplicate occurrences and query-date coverage",
    "study-family-linkage": "false merges, missed shared cohorts and lost follow-up endpoints",
    "cohort-flow-reconciliation": "unexplained unique exits and disclosure via overlapping totals",
    "health-indicator-crosswalk": "silent denominator, geography or time-definition mismatches",
    "suppression-aware-table-refresh": "unreconciled quality symbols, converted zeros or complementary disclosure",
    "human-gene-identifier-audit": "withdrawn IDs, many-to-many aliases and duplicated downstream rows",
    "video-to-vault-intake": "duplicate notes on identical input or missing frame/speech evidence",
    "vault-orphan-reconcile": "broken stable IDs, redirects or flattened definition conflicts"
  }
);

family(
  "Pair a case that should pass with one that should be held. Inspect discrepant judgments and verify numerical controls against an independent calculation or reference.",
  "Add a conditional review step only for the evidenced ambiguity. Keep domain-specific findings scoped to the dataset and question.",
  "Hold affected comparisons when the control or denominator fails. Dataset-specific associations, prevalence and effects stay outside routing memory.",
  {
    "age-standardization-audit": "benchmark error, unrepresented weights, suppressed strata and unsafe differences",
    "human-expression-design-audit": "confounding, nonindependent replicates and nonestimable contrasts accepted",
    "human-expression-results-qc": "reversed effect directions, mislabelled missing values and overstated associations",
    "observational-brief-review": "headline numbers without verifiable denominators and unwarranted causal wording",
    "codebook-drift": "per-code changes and counterexamples on the same blinded passage IDs",
    "citation-retrieval-regression": "paired relevance and support on held-out queries with judged coverage"
  }
);

family(
  "Replay pinned input artifacts through baseline and candidate. Preserve an unchanged-input negative control and independently inspect exceptional outputs.",
  "Propose a fixture, normalization or inspection step only for a reproduced failure class, then check that it leaves the negative control intact.",
  "Keep the candidate provisional if a changed artifact cannot be reproduced or the negative control changes.",
  {
    "rea-package-asset-diff": "false semantic changes on identical releases and missed meaningful asset changes",
    "clean-room-interaction-parity": "missed empty or keyboard transitions and mismatched observed states",
    "image-export-fidelity": "alpha or colorspace differences after normalizing expected quantization",
    "asset-attribution-ledger": "unverified terms, mismatched assets and incorrect generated credits",
    "project-log-disclosure": "forbidden fields remaining after export, including nested forms",
    "knowledge-conflict-reconcile": "unsupported resolutions or shareable links exposing restricted paths",
    "lorekeeper-continuity": "unsupported conflicts, unapproved retcons and newly broken dependent records"
  }
);

family(
  "Compare two treatments on the same locked source, target and output settings. Blind or randomize review order when judging creative preference; record concrete timecodes and rubric faults.",
  "Change one edit or review rule for one demonstrated source condition. Test it on another locked clip, artifact or brief.",
  "Keep a single preference or retention lift attached to that work; hold broader changes until a comparable independent example exists.",
  {
    "interview-paper-cut": "out-of-range cuts, lost qualifiers and duration misses",
    "caption-repair": "timecode faults, proper-name errors and captions masking essential content",
    "spoken-audio-conform": "peak/loudness deviations, channel errors and audible pumping at transitions",
    "social-clip-adaptations": "context loss or essential subjects and captions outside the target crop",
    "retention-edit-hypothesis": "time-aligned observations and reproducibility across comparable follow-up cohorts",
    "visual-reference-direction": "source-use state, visible reference evidence and legibility with actual content",
    "visual-essay-shot-plan": "unsupported documentary beats, missing shot IDs and duration overruns",
    "video-note-fidelity": "numeric, attribution and modality errors traced to source timestamps"
  }
);

family(
  "Use an independently designed, reserved learner scenario or dependency path. Score verifiable actions against the declared rubric and retain unmet conditions.",
  "Revise a rubric, check or routing trigger only after an observed failure survives a fresh example; retain learner and owner approval gates.",
  "If a learner attempt, target platform, or owner judgment is missing, record assessment pending and preserve the existing progression.",
  {
    "course-objective-alignment": "objectives with no observable action, criterion or evidence-backed feedback",
    "course-learner-path": "keyboard reachability and score/completion parity in the target platform",
    "course-objective-transfer": "success on a novel scenario without wording clues or exposed solutions",
    "skill-transfer-probe": "actual unaided transfer on a withheld prompt and pending status without an attempt",
    "goal-hierarchy-audit": "cycles, orphan actions and plans exceeding declared capacity"
  }
);

function feedbackFor(id) {
  const rule = guidance.get(id);
  return rule && { ...rule };
}

module.exports = { feedbackFor };

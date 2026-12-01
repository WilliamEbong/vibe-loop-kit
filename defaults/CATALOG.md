# Vibe Loop catalog

A default is a starting graph: the orchestrator may add agents the job needs, and saves the result as a project graph. The team shown is the minimum; it is never cut without the owner's own words. Each ID opens a full recipe with `node defaults/catalog.cjs show ID`. A route describes the initial graph. The work order controls the builder and tester. Every preset runs as a team: each lead that produces work has its own Codex review, helpers are sized to the work, and the final review and project checks run afterward.

## Ten conditional playbooks

### Public health comparison for two collaborators

Start with `health-indicator-crosswalk`. Stop with a crosswalk if definitions differ. Deliver a brief only when the released inputs support its comparisons.

- `health-indicator-crosswalk` → `suppression-aware-table-refresh` when definitions align but suppression codes are present.
- `health-indicator-crosswalk` → `age-standardization-audit` when definitions and disclosure rules align; populations differ in age.
- `suppression-aware-table-refresh` → `age-standardization-audit` when remaining released strata support age adjustment.
- `age-standardization-audit` → `observational-brief-review` when benchmark agrees and disclosure checks pass.

### Human expression study readiness

Start with `human-expression-design-audit`. Stop at design review whenever the effect of interest cannot be separated from batch or another covariate, or processor permissions are unresolved.

- `human-expression-design-audit` → `human-gene-identifier-audit` when the design is estimable and released identifiers need reconciliation.
- `human-expression-design-audit` → `human-expression-results-qc` when design is estimable and authorized result summaries are already supplied.
- `human-gene-identifier-audit` → `human-expression-results-qc` when mappings are resolved and authorized result summaries exist.

### Point-in-time forecast evaluation

Start with `macro-vintage-replay`. Report the baseline when it wins. All downstream evaluation stays on paper.

- `macro-vintage-replay` → `forecast-baseline-challenge` when sufficient data were observable at each cutoff.
- `forecast-baseline-challenge` → `probability-forecast-audit` when candidate has a held-out gain and emits probabilities.
- `forecast-baseline-challenge` → `paper-strategy-friction` when candidate has a held-out gain and the question concerns a trading rule.

### Interview to social cut

Start with `interview-paper-cut`. Caption and audio checks can proceed independently when both issues exist. Stop at local deliverables; no publishing.

- `interview-paper-cut` → `social-clip-adaptations` when the selected story and source intervals have been checked.
- `social-clip-adaptations` → `caption-repair` when caption timing or overlap requires intervention.
- `social-clip-adaptations` → `spoken-audio-conform` when audio meter readings or listening evidence indicate a delivery issue.

### Evidence refresh to learner assessment

Start with `course-research-refresh`. A source revision without a substantive change ends at the evidence ledger.

- `course-research-refresh` → `course-objective-alignment` when a changed claim changes a learning objective or correct answer.
- `course-objective-alignment` → `course-objective-transfer` when a learner could pass by recalling example wording.
- `course-objective-alignment` → `course-learner-path` when revised activities change navigation or completion.

### Artifact compatibility investigation

Start with `rea-package-asset-diff`. Keep the original inputs read-only. Where the behavior spec is missing, end with the observed diff and open questions.

- `rea-package-asset-diff` → `image-export-fidelity` when a changed image asset needs an export comparison.
- `rea-package-asset-diff` → `portable-sheet-round-trip` when a changed table needs round-trip checks.
- `rea-package-asset-diff` → `clean-room-interaction-parity` when an owned interaction requires an independent behavioral implementation and a spec-only handoff exists.

### Verified study estimates to an essay or course correction

Start with `estimate-extraction-audit`. Finish with the evidence ledger when the downstream draft or course baseline is absent. A publication or course release is a separate owner decision.

- `estimate-extraction-audit` → `essay-source-counterreading` when a resolved estimate affects a specific essay claim, and the owner supplies the draft, cited edition and excerpts. Pass the evidence-matrix row with population, time point, denominator and pinpoint location, plus the discrepancy resolution. Compare its meaning with the exact essay sentence.
- `estimate-extraction-audit` → `course-research-refresh` when a resolved discrepancy changes an existing course claim, and the prior and current primary source, approved course artifact and claim map are available. Pass the corrected estimate, source location and revision explanation keyed to the affected claim-map entry. Preserve uncertainty and flag any unresolved conflict.

### Retention anomaly to a source-checked local recut

Start with `retention-edit-hypothesis`. Stop at the experiment brief if source timing cannot be matched. The local edit demonstrates the treatment; retention improvement requires subsequent comparable observations.

- `retention-edit-hypothesis` → `video-note-fidelity` when one predeclared change is testable, the exact published cut and source recording are matched, and the tested segment contains a factual quote or on-screen claim. Pass the annotated interval, observed drop, proposed change and exact-cut ID; supply the authorized source clip, aligned transcript, sampled frames and a draft note for that interval.
- `video-note-fidelity` → `social-clip-adaptations` when the timestamped note confirms the claim and surrounding qualification, and cleared footage, transcript, audience and destination dimensions are available. Pass the verified source intervals and mandatory qualifying words, plus the one-change experiment brief and unchanged comparison cut. Produce one local treatment and retain the baseline.

### Codebook disagreement to a privacy-scoped methods note

Start with `codebook-drift`. Keep irreconcilable definitions versioned. End with the local change matrix if privacy controls or permissions preclude the methods-only handoff.

- `codebook-drift` → `knowledge-conflict-reconcile` when the disagreement reflects a changed definition; a methods-only vault update is authorized and the target entry and vault policy are supplied. Pass a sanitized methods note containing code labels, version IDs, definition changes and unresolved interpretations, linked to authorized codebook versions. Keep participant passages, IDs and counts out of the vault handoff.
- `knowledge-conflict-reconcile` → `vault-orphan-reconcile` when the proposed patch introduces an alias collision across methods notes, and a permitted note export with IDs and backlinks is available. Pass the affected note IDs, semantic distinction, proposed aliases and source links with the export. Evaluate redirects without applying the upstream patch.

### Retrieval regression to citation and editorial repair

Start with `citation-retrieval-regression`. A ranking-only failure ends with the retrieval delta. A corrected local answer suffices when no downstream essay claim depends on it.

- `citation-retrieval-regression` → `answer-citation-audit` when a specific query shows a claim-support error and the answer, numbered citations and saved passages from that exact run are available. Pass the failing query ID, affected claim, document snapshot and passage IDs from the error table, alongside the original answer and retrieval text. Keep ranking and claim-support failures separate.
- `answer-citation-audit` → `essay-source-counterreading` when the audited answer was used in an essay, and the exact draft, thesis and cited edition or excerpts are supplied. Pass the corrected claim-to-passage rows, saved excerpt locations and unresolved claims mapped to the affected draft sentences.

## Biomedical, bioinformatics and public health

### Replay a biomedical literature search

`literature-search-replay` · standard · build-first

A review is being updated or a collaborator needs to reproduce its search. Dated search manifest, source-preserving deduplicated ledger and queue of new citations.

**When this default does not apply.** With unchanged export hashes and no new search date, reuse the search log.

**Acceptance.** Raw totals reconcile to unique records plus duplicate occurrences; rerunning on the same export yields the same identifiers.

**Team.** Size research. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 2 helper(s). Fix rounds: 2. Dated queries across databases; dedup counts must reconcile.

### Link publications from the same study

`study-family-linkage` · investigate-first · parallel

Several reports may describe different follow-ups or subgroups of one cohort. Publication-to-study crosswalk with evidence and unresolved overlap flags.

**When this default does not apply.** Not needed for exact duplicate identifiers; retain distinct follow-ups.

**Acceptance.** Every report is accounted for; a companion follow-up stays linked while its distinct endpoint and time point remain recoverable.

**Team.** Size research. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 2 helper(s). Fix rounds: 2. Many reports linked by registry IDs; overlap needs evidence checks.

### Audit estimates in a biomedical evidence table

`estimate-extraction-audit` · standard · parallel

A synthesis draws numerical findings from multiple observational studies. Evidence matrix with source locations and a discrepancy ledger.

**When this default does not apply.** For one clearly labelled value, use one extraction and manually inspect the source cell.

**Acceptance.** Every reported estimate has a locator; crude and adjusted estimates, odds ratios and risk ratios stay individually labelled. Record the adjustment set and appraisal status. Mark risk of bias unassessed unless separately appraised.

**Team.** Size research. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 2 helper(s). Fix rounds: 2. Estimates extracted from many papers; locators and crude vs adjusted checked.

### Reconcile a cohort flow diagram

`cohort-flow-reconciliation` · investigate-first · test-first

Draft inclusion criteria or analysis-denominator changes could affect an observational result. Flow table, denominator dictionary and questions for the project owner.

**When this default does not apply.** When exclusions and outputs are unchanged, rerun the reconciliation script only.

**Acceptance.** Initial total minus unique exits equals the final total; overlapping reasons are explicitly separated from counts of unique exits. Check complementary disclosure through totals and differences before including derived cells.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Aggregate counts and overlapping exclusions; arithmetic check, default medium.

### Check whether two public health indicators can be compared

`health-indicator-crosswalk` · investigate-first · test-first

The sibling team wants a comparison across geography, years or public data releases. Versioned comparison crosswalk with row-level comparability decisions.

**When this default does not apply.** If both extracts use the same unchanged indicator definition, reference period and geography, compare through the existing script.

**Acceptance.** A changed denominator or boundary is flagged on a fixture; incompatible observations never enter a combined trend.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Many tables, codebooks and geography vintages; row-level comparability fixtures.

### Refresh public tables without turning suppressed cells into zeros

`suppression-aware-table-refresh` · standard · build-first

A new Canadian public-statistics release feeds a chart, dashboard or briefing. Refreshed table with release notes and a machine-readable revision ledger.

**When this default does not apply.** Unchanged checksums and metadata require no new model call.

**Acceptance.** Suppressed, unreliable, unavailable and genuine zero values stay distinct through CSV export and charts; missing confidential values remain missing. Check complementary disclosure through totals and differences before including derived cells.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Two extracts and a revision ledger; default medium.

### Audit a population rate comparison

`age-standardization-audit` · standard · test-first

Different population age structures may explain a geographic or time-period comparison. Crude and standardized comparison table with weight version and excluded comparisons.

**When this default does not apply.** Use the published rates directly when both share the same definition, standard and age bands and no recalculation is needed.

**Acceptance.** All target weights are represented and sum to one within declared precision; independent calculation agrees to published rounding for an aligned benchmark. Hold the affected comparison if its required strata cannot be reconstructed from released data. Check complementary disclosure through totals and differences before including derived cells.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Counts, populations and weights; independent recompute, default medium.

### Resolve human gene symbols before joining datasets

`human-gene-identifier-audit` · standard · build-first

A human-gene results table uses legacy, mixed or ambiguous identifiers. Versioned ID crosswalk with ambiguity states and join diagnostics.

**When this default does not apply.** Stable identifiers matched uniquely against the same pinned release can use the deterministic join alone.

**Acceptance.** Each input row is accounted for; ambiguous aliases produce no silent assignment and duplicates cannot inflate downstream counts.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One gene table against a dated HGNC map; default medium.

### Check whether a human expression contrast is estimable

`human-expression-design-audit` · investigate-first · test-first

A collaborator brings human expression counts and wonders whether groups can be compared. Study-design audit, sample alignment report and go/hold decision for the proposed contrast.

**When this default does not apply.** Not needed when only a verified file-format conversion is requested.

**Acceptance.** A fixture with group perfectly confounded with batch yields hold; duplicate samples and missing design variables are explicitly reported. Verify assay input type, pairing and repeat observations locally; avoid fitting when a contrast is confounded.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Confounding and duplicate-sample fixtures; tester helpers assemble them.

### Review a human gene-expression result before interpretation

`human-expression-results-qc` · standard · test-first

An approved observational human expression analysis has produced a candidate results table. Annotated result table and a concise limitations note for collaborators.

**When this default does not apply.** For a pure table reformat, run schema, order and checksum checks only.

**Acceptance.** A direction-reversed fixture fails; missing adjusted values remain distinguishable from evidence of no effect; counts reconcile after filters.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One results table with diagnostics; default medium.

### Prepare a two-person public health research brief

`observational-brief-review` · standard · build-first

the two collaborators need an inspectable account of an aggregate observational result. Local collaboration brief, annotated evidence table and a list of decisions for the next meeting.

**When this default does not apply.** A copy-edit with unchanged numbers can use one editor and a table-to-text check.

**Acceptance.** Each headline result reproduces from its linked row; the population, period and uncertainty appear alongside its interpretation. Check complementary disclosure through totals and differences before including derived cells.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Brief, evidence table and subgroups; each headline must reproduce from a row.

### Turn a broad research idea into a feasible secondary-data question

`research-gap-triage` · investigate-first · parallel

Several biomedical or population-health questions compete for limited analysis time. Shortlist of research questions with evidence, dataset fit, unresolved gaps and first falsification checks.

**When this default does not apply.** A single prespecified question with a verified dataset and outcome can go straight to the analysis plan.

**Acceptance.** Each shortlisted question names an observable outcome and comparator; a missing endpoint forces a hold and a narrow search is never used as proof of novelty.

**Team.** Size research. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 2 helper(s). Fix rounds: 2. Many search results and dataset dictionaries; reviewer helpers verify fit and gaps.

## Investing, prediction, data products and artifact compatibility

### What changed in the filing?

`filing-change-brief` · investigate-first · parallel

A new US issuer filing appears to change a metric or the explanation for it. A dated change bridge with comparable values, source locations and open questions.

**When this default does not apply.** Use a direct table lookup for a single unchanged definition.

**Acceptance.** Reconcile comparable totals to both filings within their stated rounding precision. A missing segment breakdown remains unresolved. Match each figure to its accession and acceptance timestamp; flag later amendments and restated comparatives explicitly.

**Team.** Size research. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 2 helper(s). Fix rounds: 2. Two filings, periods and segments to align; evidence-heavy, so reviewer helpers re-check cited passages.

### Replay the information available that day

`macro-vintage-replay` · investigate-first · parallel

A macro signal seems predictive using historical data downloaded today. A point-in-time panel and a revision-impact table for research.

**When this default does not apply.** Use the existing as-of extractor directly if the same series and release schedule already have verified coverage.

**Acceptance.** Every used observation has a release at or before its cutoff. Exclude ambiguous same-day releases unless publication time is known.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Many vintages and release calendars; timing leakage is the risk, so tester helpers build cutoff fixtures.

### Can the forecast beat persistence?

`forecast-baseline-challenge` · standard · test-first

A candidate financial forecast needs an honest out-of-sample comparison. A paired loss table by origin and horizon with the untouched final-period result.

**When this default does not apply.** Use the existing report if only a new prediction date changed and data definitions are identical.

**Acceptance.** No training label became observable after its fold cutoff. Report the benchmark winner even when the candidate loses. Exclude training labels whose target windows overlap held-out outcomes. Tune only within the training window, lock an untouched final period and disclose all candidates tried. Use an appropriate naive forecast for the target and evaluate paired errors by horizon.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One method vs a benchmark on fixed folds; default medium covers it.

### Are the probabilities calibrated?

`probability-forecast-audit` · standard · test-first

A paper forecaster produces probabilities for a precisely resolvable event. A reliability diagram, score differences, sample sizes and a settlement-exceptions list.

**When this default does not apply.** Compute the score directly when only one forecast is due for settlement.

**Acceptance.** Each scored forecast predates resolution. Report event-level counts and show empty or sparse bins explicitly. Reject predictions after the outcome became knowable even if formal resolution was later. Weight repeated predictions per event under a declared horizon rule.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Single forecast set scored against resolutions; default medium.

### Would the paper result survive trading frictions?

`paper-strategy-friction` · investigate-first · test-first

A proposed backtest looks compelling before realistic trading costs or trade timing. A gross-to-net return bridge, paper drawdowns and unresolved coverage gaps.

**When this default does not apply.** Use the cost calculator alone for a one-off sensitivity at a known turnover.

**Acceptance.** Reconcile one period by hand, include a no-trade control and label any missing delisting history. The output is a paper evaluation.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Universe, corporate actions and cost assumptions across many files; hand reconciliation needs helpers.

### What would overturn this investment thesis?

`investment-thesis-falsifier` · investigate-first · parallel

A research memo rests on assumptions that can be challenged against public disclosures. A paper research memo separating reported facts, interpretation and falsification conditions.

**When this default does not apply.** For a single disclosed fact, quote its dated filing and stop.

**Acceptance.** Each material factual premise traces to the correct page, date, entity and accounting period. No invented forecasts or trades. Match each figure to its accession and acceptance timestamp; flag later amendments and restated comparatives explicitly.

**Team.** Size research. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 2 helper(s). Fix rounds: 2. Facts must trace to filing pages and periods; reviewer helpers verify each premise.

### Audit a Travel Radar deal-score change

`travel-radar-dry-run` · standard · parallel

A scoring change may reorder YYC weekend trips in the dry-run radar. A local replay report listing changed ranks, reasons and unresolved quotes.

**When this default does not apply.** Not needed when a frozen quote replay yields identical rankings and eligibility decisions.

**Acceptance.** Use only prior route history at each score date. Check a cross-midnight itinerary and a missing hotel quote. Preserve the dry-run boundary.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Replay of frozen quotes under two score rules; default medium.

### Did Answer Engine retrieval actually improve?

`citation-retrieval-regression` · standard · test-first

A retriever or ranking change might improve citations on some question types while degrading others. A per-query retrieval delta and a separate claim-support error table.

**When this default does not apply.** If only citation rendering changed, use a UI fixture with fixed evidence.

**Acceptance.** Use identical corpus IDs and query versions. Report retrieval relevance and answer support separately, with unjudged passages labeled. Report judged coverage for both systems and inspect paired per-query changes; unjudged material remains unknown.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Two retrieval configs over many queries and judged passages; separate error tables.

### Trace a broken data feed

`feed-change-triage` · investigate-first · parallel

A dashboard count changed after an upstream file format or data release changed. A schema change note, reconciled counts and a fixture for the failing case.

**When this default does not apply.** For a known header rename, update the mapping and run the existing contract fixture.

**Acceptance.** Account for every input row as accepted or quarantined. Preserve genuine zeros and distinguish them from missing values.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Two exports and a fixture; default medium.

### Will this sheet survive export and reimport?

`portable-sheet-round-trip` · standard · test-first

An ArtCraft/GridCraft or other tabular export must feed a second application. A compatibility matrix, minimal failing fixture and explicit export settings.

**When this default does not apply.** If the same format and schema already have a green fixture, rerun it without model calls.

**Acceptance.** Compare parsed cell values, identifiers and row counts. Use the agreed mapping for blanks; report unsupported formulas or formatting separately.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Format round trip of one artifact; one tester helper to assemble edge-case cells.

### Locate a changed asset in two owned releases

`rea-package-asset-diff` · investigate-first · parallel

A known theme, locale string or icon changed in two releases of an application you maintain. A versioned asset lineage note with confirmed and unresolved mappings.

**When this default does not apply.** Compare source manifests directly if the built asset provenance is already documented.

**Acceptance.** Both package hashes match the supplied originals. A same-release negative control yields no semantic asset change; timestamp-only differences are ignored.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Two packages and a mapping note; default medium.

### Behavioral parity from an isolated specification

`clean-room-interaction-parity` · investigate-first · test-first

A small interaction in your own or licensed tool needs an independently implemented counterpart. A behavior specification, isolated prototype and parity report.

**When this default does not apply.** Implement from the public specification if a representative acceptance fixture already exists.

**Acceptance.** Replay normal, empty and keyboard-only examples. Every parity claim names the input, observed transition and remaining discrepancy.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Spec, prototype and parity report; clean-room integrity needs a reviewer lookup.

### Diagnose an image export discrepancy

`image-export-fidelity` · investigate-first · parallel

A PhotoCraft or VectorCraft PNG looks different after export or in another renderer. A before/after visual diff, measured pixel deltas, metadata summary and repeatable export recipe.

**When this default does not apply.** Run a pixel checksum if identical decoded pixels are the entire requirement.

**Acceptance.** Compare equivalent color spaces and alpha handling. Preserve source bytes and report any expected quantization separately.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One image through one export; mechanical pixel and metadata comparison.

## Video, social, design, courses and knowledge work

### Interview paper cut

`interview-paper-cut` · standard · parallel

Several takes cover the same answer and the strongest concise cut needs editorial judgment. Edit decision list and review MP4.

**When this default does not apply.** The user already supplied an approved edit decision list. Render it directly.

**Acceptance.** Every range exists in the source, the output meets the agreed runtime, and the reviewer identifies the source interval for each retained statement.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Footage, transcript, EDL and MP4; range checks against the source need helpers.

### Caption repair for a finished cut

`caption-repair` · standard · build-first

A transcript exists, but retiming, speaker changes or meaningful sounds affect understanding. Corrected caption track and timestamped list of any uncertain words.

**When this default does not apply.** A verified caption file already matches this exact cut and only needs format conversion.

**Acceptance.** All cue times fit the locked cut. Verify flagged cues, proper nouns, and any captions covering essential on-screen content.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Single caption track repair against a locked cut.

### Spoken-audio delivery check

`spoken-audio-conform` · standard · build-first

A multiclip edit has uneven dialogue, music masking, or multiple delivery targets. Delivery master and before-and-after measurement sheet.

**When this default does not apply.** A clean single-source master already has a verified measurement report for the same delivery brief.

**Acceptance.** Measured output meets the supplied targets, channel layout and duration; spot-listen for distortion and pumping at the loudest transitions.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One master conformed to numeric targets; measurement is mechanical.

### Social clip adaptations

`social-clip-adaptations` · standard · build-first

One long interview or essay needs several clips with different self-contained audience promises. Draft clip pack with source timecodes, proposed captions and platform-specific previews.

**When this default does not apply.** One exact excerpt and caption have already been approved. Use the normal export path.

**Acceptance.** Each clip is intelligible alone; source quotes retain their qualifiers and important faces, labels and captions remain inside the chosen crop. Deliver drafts locally and leave posting to the owner.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Several destination clips with captions and previews; quotes must keep qualifiers.

### Retention-led edit experiment

`retention-edit-hypothesis` · investigate-first · parallel

Audience retention has unexpected dips or spikes and the next edit needs a testable change. Annotated timeline and one local experiment brief.

**When this default does not apply.** Only total views are available, or the edit decision is already specified.

**Acceptance.** Each proposed edit cites a timestamp, visible or audible event, and comparison. Label interpretations as hypotheses until comparable follow-up data exists.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One export and one experiment brief; default medium.

### Visual Atlas reference direction

`visual-reference-direction` · standard · parallel

A layout or motion treatment needs an original visual direction supported by actual reference images. Contact sheet with source IDs, observation notes and two comparable local studies.

**When this default does not apply.** The project already has an approved direction and the task is a mechanical resize or token change.

**Acceptance.** Every reference has an allowed review state for its intended use; every observation points to a visible feature; the selected study works with the actual content.

**Team.** Size medium. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Builder consults several reference collections; tester checks review states.

### Asset attribution and reuse ledger

`asset-attribution-ledger` · investigate-first · parallel

A video, course or visual essay combines images, music or footage from multiple collections. Asset ledger, draft credits and a short list of items requiring owner resolution.

**When this default does not apply.** Every asset is owner-created and that provenance is already recorded against this edit.

**Acceptance.** Each used asset maps to a source record and the ledger distinguishes verified terms from unknowns. Check generated credits against the exact item and licence.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 1. Licence terms must match source records; one reviewer helper verifies terms.

### CourseForge objective and assessment alignment

`course-objective-alignment` · standard · test-first

A draft course explains a topic but it is unclear whether its assessments test the decisions learners need to make. Objective-to-assessment map and proposed revisions for the current CourseForge stage.

**When this default does not apply.** Only a cosmetic revision is requested and objectives or assessments are untouched.

**Acceptance.** Every required objective has a scored or observable action, a success criterion and a source-backed feedback explanation. Preserve stage locks and existing approvals.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Objectives mapped to assessments across several artifacts; default medium.

### CourseForge learner-path rehearsal

`course-learner-path` · standard · test-first

Branching interactions, quiz retries or completion changes could strand a learner in a published course. Replayable path matrix, evidence and a short repair list.

**When this default does not apply.** The existing rehearsal already covers this unchanged package and delivery target.

**Acceptance.** A fresh session reaches the intended ending by keyboard. Expected score and completion agree with the test environment on each path; offline Web results alone cannot establish LMS behavior.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Replay paths in one export; default medium.

### Essay source and counterreading pass

`essay-source-counterreading` · investigate-first · parallel

A researched essay blends quotation, historical claims and interpretation that might drift apart during editing. Annotated draft with pinpoint citations and proposed edits preserving the author’s voice.

**When this default does not apply.** The requested edit concerns typography or spacing only.

**Acceptance.** Each quotation and material factual claim has a retrievable locator or an explicit unresolved flag. Metadata verifies the work’s identity; verify quoted wording from the text.

**Team.** Size research. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 2 helper(s). Fix rounds: 2. Quotes and claims need locators in source editions; reviewer helpers check citations.

### Lorekeeper continuity investigation

`lorekeeper-continuity` · investigate-first · parallel

A scene revision changes who knew what, where a character was, or the order of events. Contradiction ledger linked to scenes and a minimal proposed continuity patch.

**When this default does not apply.** Only spelling changes and the existing continuity check is green.

**Acceptance.** Each issue cites two conflicting passages or timeline records. Unapproved retcons remain proposals, and the rerun introduces no new affected-record failures.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Many scenes and timeline records; each contradiction needs two cited passages.

### Video-to-notes intake and reconciliation

`video-to-vault-intake` · standard · parallel

A batch of saved videos contains spoken and visual information to route into the knowledge system. Source-linked raw notes, duplicate manifest and proposed wiki changes.

**When this default does not apply.** A content hash and matching note already exist for every file.

**Acceptance.** Re-running unchanged input creates zero duplicate notes. Each accepted note has traceable speech or frame evidence, and only the designated maintainer writes curated pages.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Many recordings to notes with a duplicate manifest; idempotence testing needs fixtures.

### Second-brain claim reconciliation

`knowledge-conflict-reconcile` · investigate-first · parallel

A new source conflicts with an existing wiki entry or a private note overlaps a shareable topic. Proposed wiki patch with a conflict note and source links.

**When this default does not apply.** The item is an exact duplicate with no changed evidence or privacy state.

**Acceptance.** Every changed claim points to a permitted source. Check links from shareable pages against the protected paths and preserve meaningful uncertainty.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One note against related wiki entries; default medium.

### Visual essay shot plan

`visual-essay-shot-plan` · standard · build-first

An essay or lesson needs footage that illustrates its argument without turning analogy into apparent evidence. Timed animatic and a shot list with claim mappings, provenance and gaps.

**When this default does not apply.** The approved shot list already has material, rights and timing for every beat.

**Acceptance.** A documentary claim is supported by its cited evidence; illustrations are identifiable as such. Every placed shot has a source ID and every beat fits the intended duration.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Script, ledger, references and animatic; claim-to-evidence mapping across many parts.

### CourseForge source-change impact review

`course-research-refresh` · investigate-first · parallel

An authoritative source changed after a course was approved and its effect on lessons and assessments is unclear. Versioned impact ledger and proposed edits at the appropriate course stage.

**When this default does not apply.** The change is metadata-only and no course claim or assessment references that field.

**Acceptance.** Every changed passage has a disposition. Recheck any answer key or feedback tied to a superseded claim and preserve approval gates for locked content.

**Team.** Size research. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 2 helper(s). Fix rounds: 2. Prior and current primary sources vs claim map; evidence retrieval and disposition checks.

## Additional workflows

### Qualitative codebook drift audit

`codebook-drift` · investigate-first · test-first

A revised codebook or new interview batch may change how the same passage is coded. Change matrix with passage IDs, definition versions and unresolved decisions.

**When this default does not apply.** Only labels were renamed with a verified one-to-one map.

**Acceptance.** Same sampled IDs under both versions; one row per passage/code pair; report per-code counts and counterexamples. Treat agreement as agreement, not truth. Blind the second pass to first-pass decisions or describe anchoring as a limitation.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Two codebooks over sampled passages; default medium.

### Answer Engine citation audit

`answer-citation-audit` · standard · build-first

An answer combines retrieved passages and numbered citations. Claim-to-passage table and a corrected local answer draft.

**When this default does not apply.** An exact lookup already returns the original passage verbatim.

**Acceptance.** Verify every cited ID resolves and manually inspect the strongest contradictory passage; report coverage and unsupported claims separately.

**Team.** Size research. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 2 helper(s). Fix rounds: 2. Every citation and claim traced to passages; reviewer helpers check contradictory passages.

### Course transfer assessment

`course-objective-transfer` · standard · test-first

A learner can pass a lesson by memorizing the wording. Assessment, answer rationale and objective-to-item map.

**When this default does not apply.** The objective only asks for recall and the existing item already measures it.

**Acceptance.** Every distractor has an explanatory rationale; a changed scenario cannot be solved solely by matching the lesson wording.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Assessment, rationales and item map; default medium.

### Job application evidence check

`job-evidence-match` · standard · parallel

A tailored application introduces claims about experience, metrics or tools. Local application draft and claim ledger ready for owner review.

**When this default does not apply.** Simple formatting change with a verified identical claim set.

**Acceptance.** Every factual claim resolves to supplied evidence; unsupported requirements remain gaps; produce no submission.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Posting vs evidence into one draft and ledger; default medium.

### Fare radar anomaly audit

`fare-anomaly-audit` · investigate-first · test-first

An unusually cheap trip survives the deterministic schedule and fare filters. Local shortlist with evidence time, uncertainty and rejected candidates.

**When this default does not apply.** Ordinary fares or incomplete return legs can be removed by a filter.

**Acceptance.** Test timezone cutoffs at both boundaries; an expired quote, one-way price or one-person fare cannot pass as a verified two-person trip.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 2 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Timezone and fee edge cases; tester helpers build boundary fixtures.

### Private-to-shareable project log

`project-log-disclosure` · standard · test-first

A local project log needs a separate reviewable version for another audience. Local preview and field inclusion ledger.

**When this default does not apply.** The target is private and shares the source permissions.

**Acceptance.** Run forbidden-field sentinel tests on the exported artifact and inspect one nested path; preserve private original; no publication.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One export with sentinel tests; one tester helper inspects nested paths.

### Knowledge-vault orphan reconciliation

`vault-orphan-reconcile` · investigate-first · parallel

Capture imports fragment one concept into near-duplicate notes. Reversible merge map and local patch proposal.

**When this default does not apply.** Exact duplicate hashes or broken links can be handled by a script.

**Acceptance.** Every original ID resolves; conflicting definitions remain explicit; simulate redirects before writing any note.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Note export with aliases and backlinks; reversible merge map, default medium.

### Skill transfer after a portfolio milestone

`skill-transfer-probe` · standard · test-first

A learning plan advances because a polished project shipped, but independent transfer has not been tested. Unseen exercise and rubric, followed by an evidence row only after the learner attempts it.

**When this default does not apply.** Reuse a recent blind probe when it used the same objective, an unseen task and a recorded rubric.

**Acceptance.** Withhold the solution from the learner packet. If no learner attempt exists, report assessment pending and do not advance the competency.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One exercise and rubric; learner attempt may be absent.

### Goal map dependency review

`goal-hierarchy-audit` · standard · parallel

A goal board has many active subgoals but little progress on its parent outcome. Revised local goal-map proposal and a short blocked list.

**When this default does not apply.** Reordering cards or checking off known actions is enough. Run cycle and orphan checks directly first; involve a planner only for a remaining prioritization decision.

**Acceptance.** No cycles or orphan actions; respect stated capacity; leave prioritization assumptions visible for owner review.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One goal tree, cycle and orphan checks.

### Video-to-note fidelity audit

`video-note-fidelity` · standard · build-first

An existing clip note from intake has a disputed number, quotation, visual claim or timestamp that requires targeted verification. Timestamp-linked Markdown note and unresolved excerpt list.

**When this default does not apply.** A high-confidence transcript alone already answers the capture question.

**Acceptance.** Check every number, quotation and attribution against its modality and time range; preserve the source identifier for deduplication.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Clip, transcript, frames and note checked per modality; default medium.

## General work

### Bug reproduction and regression test

`bug-repro-regression` · investigate-first · test-first

Turn a bug report into a minimal reproduction, a failing test, a fix, and proof the test now passes. Use when: A bug is reported with enough detail to try reproducing it. A minimal reproduction note, a regression test, a fix, and test output before and after. The owner reviews: The failing and passing test runs and the diff.

**When this default does not apply.** Skip if the cause and fix are obvious from the report and a test already covers the area.

**Acceptance.** The new test fails on the original code and passes on the fix; the full suite passes; the diff touches only files related to the cause.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 2. Cause is unknown; helpers search history and callers while the tester pins the failure.

**Next.** `incident-review` when the bug caused user-visible harm worth a timeline and causes.

### Dependency upgrade with a safety net

`dependency-upgrade` · investigate-first · test-first

Upgrade one library or tool version, fix what breaks, and show the project still works, with a way back. Use when: A dependency is out of date, has a security fix, or blocks other work. The upgrade diff, a list of breaking changes handled, before and after test runs, and rollback steps. The owner reviews: Baseline and after test summaries and the breaking-change checklist.

**When this default does not apply.** Skip patch releases with no breaking notes when automated updates already handle them.

**Acceptance.** Test results after the upgrade match or beat the baseline; every listed breaking change that touches the code is handled; the lockfile changes only for this dependency and its required updates.

**Team.** Size medium. Builder: 2 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 2. Reading changelogs is the hidden work; a helper finds every usage of changed APIs.

**Next.** `bug-repro-regression` when a specific defect is identified that needs a failing test and a fix.

### Data migration with rollback

`data-migration-rollback` · standard · test-first

Move data to a new schema or system with a dry run, row-level checks and a tested way back. Use when: A table, file format or store must change shape and the data matters. Migration and rollback scripts, a dry-run report on a copy, verification results and a run order. The owner reviews: The dry-run report with counts, checksums and a successful rollback.

**When this default does not apply.** Skip for disposable data that can be regenerated.

**Acceptance.** On the copy: row counts match the mapping, keys stay unique, unchanged fields checksum equal, and running rollback restores a byte-equal or checksum-equal source.

**Team.** Size large. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Data loss is the risk; both leads are reviewed and helpers check edge cases in the data.

**Next.** `docs-from-code` when the new schema or behaviour needs documenting.

### Documentation from the code

`docs-from-code` · standard · build-first

Write or refresh user and developer docs from what the code actually does, with every example run. Use when: Docs are missing or stale, or before handing a project to someone new. Doc pages, a list of examples with their run results, and a list of code behaviour the docs could not explain. The owner reviews: The example run table and the walkthrough notes.

**When this default does not apply.** Skip if docs are generated and current.

**Acceptance.** Every code example runs and matches its shown output; every option or function named in the docs exists in the code.

**Team.** Size medium. Builder: 2 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Reading code is broad; helpers survey modules while the tester runs every example.

**Next.** `onboarding-checklist` when docs are ready to support a newcomer checklist.

### Meeting notes into tracked actions

`meeting-notes-to-actions` · standard · build-first

Turn meeting notes or a transcript into decisions and actions with an owner and a due date, and list what is unclear. Use when: After a meeting where decisions or tasks were agreed. A decisions list, an action table (action, owner, due, source line, status) and a draft follow-up summary marked not sent. The owner reviews: The action table with source lines and the unclear-items list.

**When this default does not apply.** Skip for meetings with no decisions or tasks.

**Acceptance.** Every action and decision cites a source line; no action has an invented owner or date; unclear items are listed separately.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One document; the main risk is invented owners, so the tester and builder review are on.

### Contract or policy clause review

`contract-clause-review` · standard · build-first

List the clauses in a contract or policy that matter for a stated concern, compare them with your checklist, and flag questions for a qualified reviewer. Use when: Before signing or renewing an agreement, or when a policy change may affect you. A clause table (checklist item, section, quoted text, plain summary), a change list against the previous version, and questions for a lawyer. The owner reviews: The clause table with exact quotes and the question list.

**When this default does not apply.** Skip if a lawyer is already reviewing the document for the same concern.

**Acceptance.** Every checklist item has a section reference or is marked not found; every quoted clause matches the document text exactly; the output states it is not legal advice.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Long documents; exact quoting matters more than speed, so both leads are reviewed.

### Budget versus actual variance review

`budget-variance` · standard · parallel

Compare actual spending and income with the budget, explain the biggest differences, and propose next-period changes. Use when: At month or quarter end, or when spending looks off track. A variance table, a reconciliation note, explanations for large variances and a proposed reforecast. The owner reviews: The reconciled variance table with explanations.

**When this default does not apply.** Skip if all lines are within the agreed tolerance.

**Acceptance.** Actual totals equal the export total; every export line maps to a budget line or is listed unmapped; every variance above tolerance has an explanation or is marked unknown.

**Team.** Size small. Builder: 1 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Tabular and well defined; one helper chases causes for the largest lines.

### Customer feedback synthesis

`customer-feedback-synthesis` · standard · build-first

Group a pile of reviews, survey answers or support tickets into themes with counts and quotes, so the owner sees what matters most. Use when: Feedback has piled up from several sources and you need to decide what to fix or build next. A theme table (theme, definition, count, share, example quotes) and a ranked summary. The owner reviews: The theme table with counts, agreement figure and quotes.

**When this default does not apply.** Skip with fewer than about 30 items; read them directly.

**Acceptance.** Every item is coded; theme counts add up to coded items; sample agreement is reported; each quote is verbatim from an item.

**Team.** Size large. Builder: 3 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Hundreds of short items; helpers split the coding and the tester re-codes a blind sample.

**Next.** `bug-repro-regression` when a specific defect is identified that needs a failing test and a fix.

### Incident review without blame

`incident-review` · investigate-first · build-first

Rebuild the timeline of something that went wrong, find the contributing causes, and propose fixes with owners. Use when: After an outage, data mistake, missed delivery or any incident worth not repeating. A timeline with sources, a contributing-causes list and proposed fixes, written without blame. The owner reviews: The sourced timeline and the fix list with checks.

**When this default does not apply.** Skip for trivial incidents with an obvious one-line fix already applied.

**Acceptance.** Every timeline entry has a source; gaps are marked; every proposed fix names a measurable check; no individual is named as a cause.

**Team.** Size medium. Builder: 2 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Evidence from many places; helpers gather logs and messages.

**Next.** `bug-repro-regression` when a specific defect is identified that needs a failing test and a fix.

### Onboarding checklist from how things really work

`onboarding-checklist` · standard · build-first

Build a first-week checklist for a new team member or contributor from the real setup steps, tools and contacts, tested on a clean setup. Use when: Someone new is joining, or the last newcomer struggled. An ordered checklist, a dry-run log and a list of steps that depend on others. The owner reviews: The checklist and the clean-setup dry-run log.

**When this default does not apply.** Skip if a current checklist was used successfully recently.

**Acceptance.** Every setup step was followed on a clean setup and passed, or its failure is logged; every step that needs access names the role that grants it.

**Team.** Size small. Builder: 1 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One checklist; the dry run is the real test, so the tester's work is reviewed.

## Operations, inventory and purchasing

### Stock count reconciliation against records

`stock-count-reconciliation` · investigate-first · build-first

Compare a physical count with system stock records, explain each difference and propose adjustments for the owner to approve. Use when: After a cycle count or full count, or when stock records are suspected to be wrong. A variance table with causes, a recount list and a proposed adjustment list with total value impact, all for owner approval. The owner reviews: The variance table, the reconciliation lines and the adjustment proposal with its value impact.

**When this default does not apply.** Skip if counts match records within the agreed tolerance.

**Acceptance.** Sum of variances equals total counted minus total recorded; every variance over the tolerance has a cause or is on the recount list; no adjustment is applied.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 2. Many rows and movement records; one helper traces receipts and transfers for large variances.

**Next.** `sku-data-cleanup` when variances trace back to duplicate or inconsistent product records. `reorder-point-proposal` when stock levels or demand assumptions need resetting.

### Reorder points and quantities from sales history

`reorder-point-proposal` · standard · parallel

Propose reorder points, safety stock and order quantities per SKU from sales history and supplier lead times. Use when: Stockouts or excess stock are recurring, or lead times or demand have changed. A per-SKU table: current and proposed reorder point, safety stock, order quantity, backtest stockouts and average stock, with flags. The owner reviews: The per-SKU proposal with the backtest columns and the flag list.

**When this default does not apply.** Skip SKUs with too little history; set them by hand.

**Acceptance.** Every proposed value is reproducible from the stated formula and inputs; the backtest reports stockouts and average stock for current and proposed settings; SKUs below the history minimum are excluded and listed.

**Team.** Size large. Builder: 2 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 2. Many SKUs and a backtest; helpers handle seasonality and lead-time data.

**Next.** `supplier-quote-comparison` when proposed orders need pricing from more than one supplier. `purchase-order-draft` when the owner has chosen the supplier and quantities.

### Supplier quote comparison

`supplier-quote-comparison` · standard · build-first

Put several supplier quotes on the same footing (unit cost, landed cost, lead time, terms) so the owner can choose. Use when: You have two or more quotes for the same items and they differ in units, terms or extras. A comparison table (supplier, unit, landed cost, lead time, terms, validity, spec gaps) and a short recommendation with reasons. The owner reviews: The normalised comparison table and the tester's recomputation.

**When this default does not apply.** Skip if one supplier is required by contract.

**Acceptance.** Every number traces to a quote line or a stated assumption; landed costs recomputed by the tester match within rounding; spec gaps are listed per supplier.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. A few documents; arithmetic is double-checked independently rather than with helpers.

**Next.** `purchase-order-draft` when the owner has chosen the supplier and quantities.

### Purchase order draft for approval

`purchase-order-draft` · standard · build-first

Prepare a complete purchase order from an approved choice of supplier and items, ready for the owner to review and send. Use when: A supplier and items have been chosen and the order needs writing up correctly. A purchase order document marked DRAFT – NOT SENT and a one-page approval summary. The owner reviews: The draft PO and the tester's check list with the budget result.

**When this default does not apply.** Skip if the supplier's portal builds the order for you.

**Acceptance.** Every line price equals the quote price; totals add up; total is at or under the budget limit or the excess is flagged; the document says draft and is not sent.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One document with exact rules; correctness beats breadth, so reviews are on and helpers are off.

**Next.** `receiving-three-way-match` when the goods and the invoice have arrived.

### Receiving check against PO and invoice

`receiving-three-way-match` · standard · parallel

Match what was ordered, what arrived and what was invoiced, line by line, and list what to dispute before paying. Use when: Goods have arrived and an invoice is in, before payment is approved. A match table (SKU, ordered, received, invoiced, PO price, invoice price, status) and a pay or hold proposal with dispute points. The owner reviews: The match table and the pay or hold proposal.

**When this default does not apply.** Skip for prepaid or very small orders under your match threshold.

**Acceptance.** Every invoice line is matched or flagged unmatched; every mismatch beyond tolerance is listed with its amount; the proposal pays nothing itself.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Line-level matching on a few documents; the tester is the main safeguard.

**Next.** `stock-count-reconciliation` when receipts or cleaned records should be checked against a physical count.

### Dead stock and overstock review

`slow-stock-review` · standard · test-first

Find stock that is not selling or is far above need, estimate the cost of holding it, and propose what to do with each item. Use when: Storage is tight, cash is tied up, or before a stocktake or season change. A classified SKU table and an action proposal with expected cash released and margin effect, for owner decision. The owner reviews: The classified table and the action proposal with its cash effect.

**When this default does not apply.** Skip if stock turns are healthy across the range.

**Acceptance.** Every SKU is classified by the stated thresholds; class values sum to total stock value; items received inside the threshold window are not marked dead.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Many SKUs; one helper looks up return terms and clearance options.

**Next.** `price-change-impact` when a clearance or price change is proposed. `reorder-point-proposal` when stock levels or demand assumptions need resetting.

### Price change impact estimate

`price-change-impact` · standard · parallel

Estimate what a proposed price change does to revenue, margin and units, with the assumptions shown, before the owner decides. Use when: A supplier cost changes, a competitor moves, or you plan a price change on a group of products. A scenario table per product and in total, the break-even demand change, and a decision note. The owner reviews: The scenario table and the break-even figures.

**When this default does not apply.** Skip for one item with negligible sales.

**Acceptance.** The no-change scenario equals current revenue and margin; every scenario shows its demand assumption; break-even is computed per product.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 1. A spreadsheet-sized model; the risk is a hidden assumption, so the reviewer has a helper to test it.

### Product and SKU data cleanup

`sku-data-cleanup` · standard · parallel

Find and propose fixes for duplicate, inconsistent or incomplete product records (names, units, barcodes, categories). Use when: Reports disagree, duplicates appear, or before importing products into a new system. An issue list and a proposed change file (old value, new value, reason) with a rollback copy of the original rows. The owner reviews: The change file grouped by risk and the validation results.

**When this default does not apply.** Skip if the product list is small and already clean.

**Acceptance.** Every proposed change has a reason; every barcode in the result passes its check digit; no barcode is shared by two SKUs; the original rows are saved unchanged.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 2. Large flat files; one helper chases near-duplicate names while the builder handles rule checks.

**Next.** `stock-count-reconciliation` when receipts or cleaned records should be checked against a physical count.

## Social media and audiences

### Content calendar from source material

`content-calendar-from-source` · standard · parallel

Turn a set of approved source material into a dated posting calendar with one clear idea per slot. Use when: You have a backlog of articles, notes, talks or product updates and need a few weeks of planned posts across channels. A calendar table (CSV or Markdown) with date, channel, idea, source link, format and status=draft for every slot. The owner reviews: The calendar table and the tester's rule report showing zero failing rows.

**When this default does not apply.** Skip if you post fewer than once a week or already have a calendar; just draft the next post.

**Acceptance.** Every row cites a supplied source; no row falls on a blackout date; each channel matches its stated cadence; no idea repeats within the repeat window.

**Team.** Size small. Builder: 1 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. One table from known sources; the checks are counting rules, so little lookup is needed.

**Next.** `long-piece-to-platform-posts` when a calendar slot needs a long piece turned into platform posts. `brand-voice-claims-check` when drafts contain claims, numbers, comparisons or paid content.

### One long piece into platform-specific posts

`long-piece-to-platform-posts` · standard · build-first

Rewrite one approved long piece (article, talk, report) into posts that fit each platform's length and format. Use when: A long piece is approved and you want native versions for several platforms rather than one pasted link. A set of draft posts, one file or section per platform, each with character count and the source passage it relies on. The owner reviews: The drafts side by side with their source passages and the limit table.

**When this default does not apply.** Skip for a single platform or a short piece; edit one post by hand.

**Acceptance.** Each draft is within its platform limit; every factual claim maps to a passage in the long piece; no caveat present in the source is dropped from a claim that depends on it.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 2. One source, a handful of outputs; the risk is meaning drift, so the reviewer carries the weight.

**Next.** `hook-caption-variants` when one post matters enough to test its opening and caption. `post-accessibility-check` when drafts include images, graphics or video.

### Hook and caption variants scored against a rubric

`hook-caption-variants` · standard · build-first

Produce several opening hooks and captions for one post and score them against an agreed rubric so the owner picks with reasons. Use when: A post matters enough to test wording, and you can name what a good hook must do. A table of variants with rubric scores, flags and a ranked shortlist of three with reasons. The owner reviews: The locked rubric, the blind score table and the three-variant shortlist.

**When this default does not apply.** Skip for routine posts; one good draft is enough.

**Acceptance.** The rubric is recorded before variants; at least five variants differ in approach; every score cites a rubric line; no shortlisted variant contains a banned phrase or an unsupported claim.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Short texts, but scoring must be independent of writing, so the tester works blind.

**Next.** `post-performance-review` when the chosen variant has been posted and a cycle of results exists.

### Comment and message triage into reply drafts

`comment-dm-triage` · standard · build-first

Sort a batch of public comments and direct messages by what they need and draft replies for the owner to approve. Use when: A batch of comments or messages has built up and you need to answer the ones that matter first. A triage table (item id, label, priority, action) and a reply draft file keyed by item id, all marked draft. The owner reviews: The triage table, the escalation list and the reply drafts with the tester's zero-violation report.

**When this default does not apply.** Skip for a handful of messages; reply directly.

**Acceptance.** Every item has one label and an action; every safety or legal item is marked escalate with no draft; no draft contains a commitment outside the guidelines or repeats personal data.

**Team.** Size medium. Builder: 2 helper(s), review on. Tester: 0 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 2. Many short items with mixed risk; the builder needs help classifying and the tester guards escalations.

**Next.** `customer-feedback-synthesis` when the same complaint or question keeps appearing in the batch.

### Past post performance into next-cycle hypotheses

`post-performance-review` · investigate-first · test-first

Read exported post metrics, separate signal from noise, and propose a few testable changes for the next cycle. Use when: You have at least a month of exported post data and want to decide what to change next. A short report: group table with counts and rates, flagged small groups, and up to three hypotheses with a test for each. The owner reviews: The reconciled group table and the three hypotheses with their tests.

**When this default does not apply.** Skip with fewer than about 20 posts or when nothing will change next cycle.

**Acceptance.** Group totals equal export totals; every rate shows its count; groups under the stated minimum are flagged, not ranked; each hypothesis names a measurable outcome for next cycle.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 1. Messy exports and small groups; denominators must be checked before conclusions.

**Next.** `content-calendar-from-source` when hypotheses or trends should shape the next calendar. `hook-caption-variants` when one post matters enough to test its opening and caption.

### Trend and competitor scan with sources

`trend-competitor-scan` · investigate-first · build-first

Collect what peers and the wider field posted recently, with links and dates, and say what is worth responding to. Use when: Before planning a new cycle or when a topic is moving fast in your field. A sourced table of items and a short list of trends, each with supporting links and a respond or ignore recommendation. The owner reviews: The sourced item table and the respond or ignore list.

**When this default does not apply.** Skip if you will not change plans based on the result.

**Acceptance.** Every item has a link and a date inside the window; every listed trend cites at least the stated number of independent sources.

**Team.** Size research. Builder: 4 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 1 helper(s). Fix rounds: 1. Wide reading across many accounts; helpers split the sources and the reviewer checks fit.

**Next.** `content-calendar-from-source` when hypotheses or trends should shape the next calendar.

### Brand voice and claims check before posting

`brand-voice-claims-check` · standard · build-first

Check a set of draft posts against the brand guide and for claims that need evidence or a disclosure before the owner posts them. Use when: Drafts are ready and include product claims, numbers, comparisons, testimonials or paid partnerships. Per draft: claims table (claim, evidence or unsupported, disclosure needed), voice notes and suggested edits. The owner reviews: The claims table per draft with evidence links and disclosure flags.

**When this default does not apply.** Skip for purely personal or factual announcements with no claims.

**Acceptance.** Every claim in every draft appears in the table; no claim is marked supported without an evidence entry; every paid or affiliate draft has a disclosure flag.

**Team.** Size medium. Builder: 1 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 2. Claims are easy to miss and costly when wrong; two reviews and a careful tester.

**Next.** `post-accessibility-check` when drafts include images, graphics or video.

### Post image, video and caption accessibility check

`post-accessibility-check` · standard · parallel

Check post images, graphics and captions for alt text, readable contrast, legible text size and accessible hashtags before posting. Use when: Posts include images, text-on-image graphics, video or many hashtags. Per post: alt text, fixed hashtags, contrast and size measurements, and a list of images to redesign. The owner reviews: The per-image table of alt text, contrast ratio and text size.

**When this default does not apply.** Skip for text-only posts.

**Acceptance.** Every image has alt text within limits; every text-on-image area has a measured contrast ratio with failures under 4.5:1 listed; every multi-word hashtag is camel-case.

**Team.** Size small. Builder: 0 helper(s), review on. Tester: 1 helper(s), review on. Reviewer: 0 helper(s). Fix rounds: 1. Few files; measurement is mechanical, so the tester has a helper for contrast and the builder works alone.

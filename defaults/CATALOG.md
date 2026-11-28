# Vibe Loop portfolio catalog

Start by checking the skip condition. Each ID opens a full recipe with `node defaults/catalog.cjs show ID`. A route describes the initial graph. The work order controls the builder and tester. Project checks and the fresh reviewer run afterward.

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

**Skip or simplify.** With unchanged export hashes and no new search date, reuse the search log.

**Acceptance.** Raw totals reconcile to unique records plus duplicate occurrences; rerunning on the same export yields the same identifiers.

### Link publications from the same study

`study-family-linkage` · investigate-first · parallel

Several reports may describe different follow-ups or subgroups of one cohort. Publication-to-study crosswalk with evidence and unresolved overlap flags.

**Skip or simplify.** Skip extra review for exact duplicate identifiers; retain distinct follow-ups.

**Acceptance.** Every report is accounted for; a companion follow-up stays linked while its distinct endpoint and time point remain recoverable.

### Audit estimates in a biomedical evidence table

`estimate-extraction-audit` · standard · parallel

A synthesis draws numerical findings from multiple observational studies. Evidence matrix with source locations and a discrepancy ledger.

**Skip or simplify.** For one clearly labelled value, use one extraction and manually inspect the source cell.

**Acceptance.** Every reported estimate has a locator; crude and adjusted estimates, odds ratios and risk ratios stay individually labelled. Record the adjustment set and appraisal status. Mark risk of bias unassessed unless separately appraised.

### Reconcile a cohort flow diagram

`cohort-flow-reconciliation` · investigate-first · test-first

Draft inclusion criteria or analysis-denominator changes could affect an observational result. Flow table, denominator dictionary and questions for the project owner.

**Skip or simplify.** When exclusions and outputs are unchanged, rerun the reconciliation script only.

**Acceptance.** Initial total minus unique exits equals the final total; overlapping reasons are explicitly separated from counts of unique exits. Check complementary disclosure through totals and differences before including derived cells.

### Check whether two public health indicators can be compared

`health-indicator-crosswalk` · investigate-first · test-first

The sibling team wants a comparison across geography, years or public data releases. Versioned comparison crosswalk with row-level comparability decisions.

**Skip or simplify.** If both extracts use the same unchanged indicator definition, reference period and geography, compare through the existing script.

**Acceptance.** A changed denominator or boundary is flagged on a fixture; incompatible observations never enter a combined trend.

### Refresh public tables without turning suppressed cells into zeros

`suppression-aware-table-refresh` · standard · build-first

A new Canadian public-statistics release feeds a chart, dashboard or briefing. Refreshed table with release notes and a machine-readable revision ledger.

**Skip or simplify.** Unchanged checksums and metadata require no new model call.

**Acceptance.** Suppressed, unreliable, unavailable and genuine zero values stay distinct through CSV export and charts; missing confidential values remain missing. Check complementary disclosure through totals and differences before including derived cells.

### Audit a population rate comparison

`age-standardization-audit` · standard · test-first

Different population age structures may explain a geographic or time-period comparison. Crude and standardized comparison table with weight version and excluded comparisons.

**Skip or simplify.** Use the published rates directly when both share the same definition, standard and age bands and no recalculation is needed.

**Acceptance.** All target weights are represented and sum to one within declared precision; independent calculation agrees to published rounding for an aligned benchmark. Hold the affected comparison if its required strata cannot be reconstructed from released data. Check complementary disclosure through totals and differences before including derived cells.

### Resolve human gene symbols before joining datasets

`human-gene-identifier-audit` · standard · build-first

A human-gene results table uses legacy, mixed or ambiguous identifiers. Versioned ID crosswalk with ambiguity states and join diagnostics.

**Skip or simplify.** Stable identifiers matched uniquely against the same pinned release can use the deterministic join alone.

**Acceptance.** Each input row is accounted for; ambiguous aliases produce no silent assignment and duplicates cannot inflate downstream counts.

### Check whether a human expression contrast is estimable

`human-expression-design-audit` · investigate-first · test-first

A collaborator brings human expression counts and wonders whether groups can be compared. Study-design audit, sample alignment report and go/hold decision for the proposed contrast.

**Skip or simplify.** Skip model review when only a verified file-format conversion is requested.

**Acceptance.** A fixture with group perfectly confounded with batch yields hold; duplicate samples and missing design variables are explicitly reported. Verify assay input type, pairing and repeat observations locally; avoid fitting when a contrast is confounded.

### Review a human gene-expression result before interpretation

`human-expression-results-qc` · standard · test-first

An approved observational human expression analysis has produced a candidate results table. Annotated result table and a concise limitations note for collaborators.

**Skip or simplify.** For a pure table reformat, run schema, order and checksum checks only.

**Acceptance.** A direction-reversed fixture fails; missing adjusted values remain distinguishable from evidence of no effect; counts reconcile after filters.

### Prepare a two-person public health research brief

`observational-brief-review` · standard · build-first

the two collaborators need an inspectable account of an aggregate observational result. Local collaboration brief, annotated evidence table and a list of decisions for the next meeting.

**Skip or simplify.** A copy-edit with unchanged numbers can use one editor and a table-to-text check.

**Acceptance.** Each headline result reproduces from its linked row; the population, period and uncertainty appear alongside its interpretation. Check complementary disclosure through totals and differences before including derived cells.

### Turn a broad research idea into a feasible secondary-data question

`research-gap-triage` · investigate-first · parallel

Several biomedical or population-health questions compete for limited analysis time. Shortlist of research questions with evidence, dataset fit, unresolved gaps and first falsification checks.

**Skip or simplify.** A single prespecified question with a verified dataset and outcome can go straight to the analysis plan.

**Acceptance.** Each shortlisted question names an observable outcome and comparator; a missing endpoint forces a hold and a narrow search is never used as proof of novelty.

## Investing, prediction, data products and artifact compatibility

### What changed in the filing?

`filing-change-brief` · investigate-first · parallel

A new US issuer filing appears to change a metric or the explanation for it. A dated change bridge with comparable values, source locations and open questions.

**Skip or simplify.** Use a direct table lookup for a single unchanged definition.

**Acceptance.** Reconcile comparable totals to both filings within their stated rounding precision. A missing segment breakdown remains unresolved. Match each figure to its accession and acceptance timestamp; flag later amendments and restated comparatives explicitly.

### Replay the information available that day

`macro-vintage-replay` · investigate-first · parallel

A macro signal seems predictive using historical data downloaded today. A point-in-time panel and a revision-impact table for research.

**Skip or simplify.** Use the existing as-of extractor directly if the same series and release schedule already have verified coverage.

**Acceptance.** Every used observation has a release at or before its cutoff. Exclude ambiguous same-day releases unless publication time is known.

### Can the forecast beat persistence?

`forecast-baseline-challenge` · standard · test-first

A candidate financial forecast needs an honest out-of-sample comparison. A paired loss table by origin and horizon with the untouched final-period result.

**Skip or simplify.** Use the existing report if only a new prediction date changed and data definitions are identical.

**Acceptance.** No training label became observable after its fold cutoff. Report the benchmark winner even when the candidate loses. Exclude training labels whose target windows overlap held-out outcomes. Tune only within the training window, lock an untouched final period and disclose all candidates tried. Use an appropriate naive forecast for the target and evaluate paired errors by horizon.

### Are the probabilities calibrated?

`probability-forecast-audit` · standard · test-first

A paper forecaster produces probabilities for a precisely resolvable event. A reliability diagram, score differences, sample sizes and a settlement-exceptions list.

**Skip or simplify.** Compute the score directly when only one forecast is due for settlement.

**Acceptance.** Each scored forecast predates resolution. Report event-level counts and show empty or sparse bins explicitly. Reject predictions after the outcome became knowable even if formal resolution was later. Weight repeated predictions per event under a declared horizon rule.

### Would the paper result survive trading frictions?

`paper-strategy-friction` · investigate-first · test-first

A proposed backtest looks compelling before realistic trading costs or trade timing. A gross-to-net return bridge, paper drawdowns and unresolved coverage gaps.

**Skip or simplify.** Use the cost calculator alone for a one-off sensitivity at a known turnover.

**Acceptance.** Reconcile one period by hand, include a no-trade control and label any missing delisting history. The output is a paper evaluation.

### What would overturn this investment thesis?

`investment-thesis-falsifier` · investigate-first · parallel

A research memo rests on assumptions that can be challenged against public disclosures. A paper research memo separating reported facts, interpretation and falsification conditions.

**Skip or simplify.** For a single disclosed fact, quote its dated filing and stop.

**Acceptance.** Each material factual premise traces to the correct page, date, entity and accounting period. No invented forecasts or trades. Match each figure to its accession and acceptance timestamp; flag later amendments and restated comparatives explicitly.

### Audit a Travel Radar deal-score change

`travel-radar-dry-run` · standard · parallel

A scoring change may reorder YYC weekend trips in the dry-run radar. A local replay report listing changed ranks, reasons and unresolved quotes.

**Skip or simplify.** Skip the review if a frozen quote replay yields identical rankings and eligibility decisions.

**Acceptance.** Use only prior route history at each score date. Check a cross-midnight itinerary and a missing hotel quote. Preserve the dry-run boundary.

### Did Answer Engine retrieval actually improve?

`citation-retrieval-regression` · standard · test-first

A retriever or ranking change might improve citations on some question types while degrading others. A per-query retrieval delta and a separate claim-support error table.

**Skip or simplify.** If only citation rendering changed, use a UI fixture with fixed evidence.

**Acceptance.** Use identical corpus IDs and query versions. Report retrieval relevance and answer support separately, with unjudged passages labeled. Report judged coverage for both systems and inspect paired per-query changes; unjudged material remains unknown.

### Trace a broken data feed

`feed-change-triage` · investigate-first · parallel

A dashboard count changed after an upstream file format or data release changed. A schema change note, reconciled counts and a fixture for the failing case.

**Skip or simplify.** For a known header rename, update the mapping and run the existing contract fixture.

**Acceptance.** Account for every input row as accepted or quarantined. Preserve genuine zeros and distinguish them from missing values.

### Will this sheet survive export and reimport?

`portable-sheet-round-trip` · standard · test-first

An ArtCraft/GridCraft or other tabular export must feed a second application. A compatibility matrix, minimal failing fixture and explicit export settings.

**Skip or simplify.** If the same format and schema already have a green fixture, rerun it without model calls.

**Acceptance.** Compare parsed cell values, identifiers and row counts. Use the agreed mapping for blanks; report unsupported formulas or formatting separately.

### Locate a changed asset in two owned releases

`rea-package-asset-diff` · investigate-first · parallel

A known theme, locale string or icon changed in two releases of an application you maintain. A versioned asset lineage note with confirmed and unresolved mappings.

**Skip or simplify.** Compare source manifests directly if the built asset provenance is already documented.

**Acceptance.** Both package hashes match the supplied originals. A same-release negative control yields no semantic asset change; timestamp-only differences are ignored.

### Behavioral parity from an isolated specification

`clean-room-interaction-parity` · investigate-first · test-first

A small interaction in your own or licensed tool needs an independently implemented counterpart. A behavior specification, isolated prototype and parity report.

**Skip or simplify.** Implement from the public specification if a representative acceptance fixture already exists.

**Acceptance.** Replay normal, empty and keyboard-only examples. Every parity claim names the input, observed transition and remaining discrepancy.

### Diagnose an image export discrepancy

`image-export-fidelity` · investigate-first · parallel

A PhotoCraft or VectorCraft PNG looks different after export or in another renderer. A before/after visual diff, measured pixel deltas, metadata summary and repeatable export recipe.

**Skip or simplify.** Run a pixel checksum if identical decoded pixels are the entire requirement.

**Acceptance.** Compare equivalent color spaces and alpha handling. Preserve source bytes and report any expected quantization separately.

## Video, social, design, courses and knowledge work

### Interview paper cut

`interview-paper-cut` · standard · parallel

Several takes cover the same answer and the strongest concise cut needs editorial judgment. Edit decision list and review MP4.

**Skip or simplify.** The user already supplied an approved edit decision list. Render it directly.

**Acceptance.** Every range exists in the source, the output meets the agreed runtime, and the reviewer identifies the source interval for each retained statement.

### Caption repair for a finished cut

`caption-repair` · standard · build-first

A transcript exists, but retiming, speaker changes or meaningful sounds affect understanding. Corrected caption track and timestamped list of any uncertain words.

**Skip or simplify.** A verified caption file already matches this exact cut and only needs format conversion.

**Acceptance.** All cue times fit the locked cut. Verify flagged cues, proper nouns, and any captions covering essential on-screen content.

### Spoken-audio delivery check

`spoken-audio-conform` · standard · build-first

A multiclip edit has uneven dialogue, music masking, or multiple delivery targets. Delivery master and before-and-after measurement sheet.

**Skip or simplify.** A clean single-source master already has a verified measurement report for the same delivery brief.

**Acceptance.** Measured output meets the supplied targets, channel layout and duration; spot-listen for distortion and pumping at the loudest transitions.

### Social clip adaptations

`social-clip-adaptations` · standard · build-first

One long interview or essay needs several clips with different self-contained audience promises. Draft clip pack with source timecodes, proposed captions and platform-specific previews.

**Skip or simplify.** One exact excerpt and caption have already been approved. Use the normal export path.

**Acceptance.** Each clip is intelligible alone; source quotes retain their qualifiers and important faces, labels and captions remain inside the chosen crop. Deliver drafts locally and leave posting to the owner.

### Retention-led edit experiment

`retention-edit-hypothesis` · investigate-first · parallel

Audience retention has unexpected dips or spikes and the next edit needs a testable change. Annotated timeline and one local experiment brief.

**Skip or simplify.** Only total views are available, or the edit decision is already specified.

**Acceptance.** Each proposed edit cites a timestamp, visible or audible event, and comparison. Label interpretations as hypotheses until comparable follow-up data exists.

### Visual Atlas reference direction

`visual-reference-direction` · standard · parallel

A layout or motion treatment needs an original visual direction supported by actual reference images. Contact sheet with source IDs, observation notes and two comparable local studies.

**Skip or simplify.** The project already has an approved direction and the task is a mechanical resize or token change.

**Acceptance.** Every reference has an allowed review state for its intended use; every observation points to a visible feature; the selected study works with the actual content.

### Asset attribution and reuse ledger

`asset-attribution-ledger` · investigate-first · parallel

A video, course or visual essay combines images, music or footage from multiple collections. Asset ledger, draft credits and a short list of items requiring owner resolution.

**Skip or simplify.** Every asset is owner-created and that provenance is already recorded against this edit.

**Acceptance.** Each used asset maps to a source record and the ledger distinguishes verified terms from unknowns. Check generated credits against the exact item and licence.

### CourseForge objective and assessment alignment

`course-objective-alignment` · standard · test-first

A draft course explains a topic but it is unclear whether its assessments test the decisions learners need to make. Objective-to-assessment map and proposed revisions for the current CourseForge stage.

**Skip or simplify.** Only a cosmetic revision is requested and objectives or assessments are untouched.

**Acceptance.** Every required objective has a scored or observable action, a success criterion and a source-backed feedback explanation. Preserve stage locks and existing approvals.

### CourseForge learner-path rehearsal

`course-learner-path` · standard · test-first

Branching interactions, quiz retries or completion changes could strand a learner in a published course. Replayable path matrix, evidence and a short repair list.

**Skip or simplify.** The existing rehearsal already covers this unchanged package and delivery target.

**Acceptance.** A fresh session reaches the intended ending by keyboard. Expected score and completion agree with the test environment on each path; offline Web results alone cannot establish LMS behavior.

### Essay source and counterreading pass

`essay-source-counterreading` · investigate-first · parallel

A researched essay blends quotation, historical claims and interpretation that might drift apart during editing. Annotated draft with pinpoint citations and proposed edits preserving the author’s voice.

**Skip or simplify.** The requested edit concerns typography or spacing only.

**Acceptance.** Each quotation and material factual claim has a retrievable locator or an explicit unresolved flag. Metadata verifies the work’s identity; verify quoted wording from the text.

### Lorekeeper continuity investigation

`lorekeeper-continuity` · investigate-first · parallel

A scene revision changes who knew what, where a character was, or the order of events. Contradiction ledger linked to scenes and a minimal proposed continuity patch.

**Skip or simplify.** Only spelling changes and the existing continuity check is green.

**Acceptance.** Each issue cites two conflicting passages or timeline records. Unapproved retcons remain proposals, and the rerun introduces no new affected-record failures.

### Video-to-notes intake and reconciliation

`video-to-vault-intake` · standard · parallel

A batch of saved videos contains spoken and visual information to route into the knowledge system. Source-linked raw notes, duplicate manifest and proposed wiki changes.

**Skip or simplify.** A content hash and matching note already exist for every file.

**Acceptance.** Re-running unchanged input creates zero duplicate notes. Each accepted note has traceable speech or frame evidence, and only the designated maintainer writes curated pages.

### Second-brain claim reconciliation

`knowledge-conflict-reconcile` · investigate-first · parallel

A new source conflicts with an existing wiki entry or a private note overlaps a shareable topic. Proposed wiki patch with a conflict note and source links.

**Skip or simplify.** The item is an exact duplicate with no changed evidence or privacy state.

**Acceptance.** Every changed claim points to a permitted source. Check links from shareable pages against the protected paths and preserve meaningful uncertainty.

### Visual essay shot plan

`visual-essay-shot-plan` · standard · build-first

An essay or lesson needs footage that illustrates its argument without turning analogy into apparent evidence. Timed animatic and a shot list with claim mappings, provenance and gaps.

**Skip or simplify.** The approved shot list already has material, rights and timing for every beat.

**Acceptance.** A documentary claim is supported by its cited evidence; illustrations are identifiable as such. Every placed shot has a source ID and every beat fits the intended duration.

### CourseForge source-change impact review

`course-research-refresh` · investigate-first · parallel

An authoritative source changed after a course was approved and its effect on lessons and assessments is unclear. Versioned impact ledger and proposed edits at the appropriate course stage.

**Skip or simplify.** The change is metadata-only and no course claim or assessment references that field.

**Acceptance.** Every changed passage has a disposition. Recheck any answer key or feedback tied to a superseded claim and preserve approval gates for locked content.

## Additional workflows from your project portfolio

### Qualitative codebook drift audit

`codebook-drift` · investigate-first · test-first

A revised codebook or new interview batch may change how the same passage is coded. Change matrix with passage IDs, definition versions and unresolved decisions.

**Skip or simplify.** Only labels were renamed with a verified one-to-one map.

**Acceptance.** Same sampled IDs under both versions; one row per passage/code pair; report per-code counts and counterexamples. Treat agreement as agreement, not truth. Blind the second pass to first-pass decisions or describe anchoring as a limitation.

### Answer Engine citation audit

`answer-citation-audit` · standard · build-first

An answer combines retrieved passages and numbered citations. Claim-to-passage table and a corrected local answer draft.

**Skip or simplify.** An exact lookup already returns the original passage verbatim.

**Acceptance.** Verify every cited ID resolves and manually inspect the strongest contradictory passage; report coverage and unsupported claims separately.

### Course transfer assessment

`course-objective-transfer` · standard · test-first

A learner can pass a lesson by memorizing the wording. Assessment, answer rationale and objective-to-item map.

**Skip or simplify.** The objective only asks for recall and the existing item already measures it.

**Acceptance.** Every distractor has an explanatory rationale; a changed scenario cannot be solved solely by matching the lesson wording.

### Job application evidence check

`job-evidence-match` · standard · parallel

A tailored application introduces claims about experience, metrics or tools. Local application draft and claim ledger ready for owner review.

**Skip or simplify.** Simple formatting change with a verified identical claim set.

**Acceptance.** Every factual claim resolves to supplied evidence; unsupported requirements remain gaps; produce no submission.

### Fare radar anomaly audit

`fare-anomaly-audit` · investigate-first · test-first

An unusually cheap trip survives the deterministic schedule and fare filters. Local shortlist with evidence time, uncertainty and rejected candidates.

**Skip or simplify.** Ordinary fares or incomplete return legs can be removed by a filter.

**Acceptance.** Test timezone cutoffs at both boundaries; an expired quote, one-way price or one-person fare cannot pass as a verified two-person trip.

### Private-to-shareable project log

`project-log-disclosure` · standard · test-first

A local project log needs a separate reviewable version for another audience. Local preview and field inclusion ledger.

**Skip or simplify.** The target is private and shares the source permissions.

**Acceptance.** Run forbidden-field sentinel tests on the exported artifact and inspect one nested path; preserve private original; no publication.

### Knowledge-vault orphan reconciliation

`vault-orphan-reconcile` · investigate-first · parallel

Capture imports fragment one concept into near-duplicate notes. Reversible merge map and local patch proposal.

**Skip or simplify.** Exact duplicate hashes or broken links can be handled by a script.

**Acceptance.** Every original ID resolves; conflicting definitions remain explicit; simulate redirects before writing any note.

### Skill transfer after a portfolio milestone

`skill-transfer-probe` · standard · test-first

A learning plan advances because a polished project shipped, but independent transfer has not been tested. Unseen exercise and rubric, followed by an evidence row only after the learner attempts it.

**Skip or simplify.** Reuse a recent blind probe when it used the same objective, an unseen task and a recorded rubric.

**Acceptance.** Withhold the solution from the learner packet. If no learner attempt exists, report assessment pending and do not advance the competency.

### Goal map dependency review

`goal-hierarchy-audit` · standard · parallel

A goal board has many active subgoals but little progress on its parent outcome. Revised local goal-map proposal and a short blocked list.

**Skip or simplify.** Reordering cards or checking off known actions is enough. Run cycle and orphan checks directly first; involve a planner only for a remaining prioritization decision.

**Acceptance.** No cycles or orphan actions; respect stated capacity; leave prioritization assumptions visible for owner review.

### Video-to-note fidelity audit

`video-note-fidelity` · standard · build-first

An existing clip note from intake has a disputed number, quotation, visual claim or timestamp that requires targeted verification. Timestamp-linked Markdown note and unresolved excerpt list.

**Skip or simplify.** A high-confidence transcript alone already answers the capture question.

**Acceptance.** Check every number, quotation and attribution against its modality and time range; preserve the source identifier for deduplication.


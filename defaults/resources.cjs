'use strict';

// These are briefing notes. Only the host planning the run resolves installed skills.
// Workers receive text evidence or author scoped scripts; the runner owns command execution.
const bindings = new Map();

function bind(ids, ...resources) {
  for (const id of ids.split(' ')) {
    const current = bindings.get(id) || [];
    bindings.set(id, [...current, ...resources]);
  }
}

const planner = (name, instruction) => ({owner: 'planner', name, instruction});
const builder = (name, instruction) => ({owner: 'builder', name, instruction});
const tester = (name, instruction) => ({owner: 'tester', name, instruction});
const reviewer = (name, instruction) => ({owner: 'reviewer', name, instruction});

bind('interview-paper-cut spoken-audio-conform social-clip-adaptations visual-essay-shot-plan',
  planner('video-editor', 'Consult the installed video-editor skill. Identify the exact source cut, destination, duration, permitted source paths and any supplied brand before briefing workers.'),
  builder('FFmpeg', 'Author a reversible edit list or script against the supplied timecodes. Render to a new filename through an independently confirmed local command.'),
  tester('ffprobe', 'Require the source and output stream reports. Assert the intended duration, dimensions and channel layout against the delivery brief.'));

bind('caption-repair',
  planner('embedded-captions', 'Confirm the locked cut and its supplied timecoded transcript. If the transcript is missing, hold this repair and propose transcription separately.'),
  tester('ffprobe and cue timing', 'Use the confirmed source duration to check sidecar cue bounds and overlaps. Check the rendered stream only when the approved deliverable includes burn-in or muxing.'),
  reviewer('Caption playback', 'Require actual playback evidence for legibility and synchronization; preserve disputed words as uncertain.'));

bind('social-clip-adaptations',
  planner('Whisper and embedded-captions', 'Reuse the transcript for the locked cut. If absent, scope a separate authorized local transcription step and confirm model and language before processing.'),
  reviewer('Caption playback', 'Inspect actual playback evidence from dense passages and edits. Cite the timecode where text obscures imagery, drifts, or changes the speaker’s meaning.'));

bind('spoken-audio-conform',
  reviewer('FFmpeg loudness measurements', 'Compare the encoded file’s measured peak and programme loudness against the supplied targets; require actual listening evidence for masking or distortion.'));

bind('visual-essay-shot-plan',
  planner('video-shotcraft', 'For shots requiring motion, consult the installed video-shotcraft skill. Select only relevant shot cards and carry each shot’s source, timing and intended visual effect into the brief.'));

bind('visual-reference-direction',
  planner('Visual Atlas and frontend-design', 'Obtain allowed Visual Atlas reference IDs and their observed techniques. Consult the installed frontend-design skill for a composition rooted in the actual subject and audience.'),
  reviewer('Matched visual studies', 'Compare actual renders at the same viewport and with identical content. Cite a visible compositional difference at full and thumbnail size.'));

bind('asset-attribution-ledger',
  planner('Visual Atlas', 'Request the used-item export with ID, creator, original item URL, licence version and review state. Preserve per-item evidence for derivative crops.'));

bind('video-to-vault-intake video-note-fidelity',
  planner('video-to-notes', 'Use the owner’s local feeder on approved inputs to supply source hashes, timecoded speech and frame descriptions within the stated processing cap.'),
  reviewer('Frame and speech evidence', 'Compare an ambiguous spoken claim and a visible fact with identified timecodes from the actual recording. Preserve the distinction between the two channels.'));

bind('knowledge-conflict-reconcile vault-orphan-reconcile video-to-vault-intake',
  planner('knowledge-ops', 'Read the installed knowledge-ops skill and the vault’s own maintainer policy. Provide only shareable note excerpts, source IDs and authorized link indexes.'),
  tester('Vault link checks', 'Use fixture notes to exercise an existing link, missing target, duplicate source, and private destination without inspecting live private notes.'));

bind('course-objective-alignment course-objective-transfer course-research-refresh',
  planner('CourseForge', 'Locate the current CourseForge stage, existing claim and objective IDs, stage locks, and the checks already responsible for that stage. Pass only the affected rows.'),
  reviewer('CourseForge evidence map', 'Trace each changed learning claim through the source, learner decision, feedback and answer key. List any stage or owner approval still required.'));

bind('course-learner-path clean-room-interaction-parity',
  planner('e2e-testing', 'Use the installed e2e-testing guidance to identify user-observable states and the confirmed local replay command. Schedule the shared Playwright MCP separately for any required visual verification.'),
  tester('Playwright fixtures', 'Write replay cases for keyboard traversal, focus, interrupted or repeated actions and terminal state. Retain the route, expected result and trace identifier for each.'),
  reviewer('Browser evidence', 'Distinguish results visible in recorded screenshots or traces from steps that still require an actual browser replay.'));

bind('literature-search-replay study-family-linkage observational-brief-review research-gap-triage essay-source-counterreading answer-citation-audit filing-change-brief investment-thesis-falsifier job-evidence-match',
  planner('research-ops', 'Consult the installed research-ops skill. Package authorized source excerpts with dates, stable IDs and precise locators; identify the source already held for each material claim.'),
  reviewer('Evidence-first claim checks', 'Trace each consequential claim to the cited passage and distinguish source-supported facts from inference or unresolved provenance.'));

bind('estimate-extraction-audit study-family-linkage filing-change-brief essay-source-counterreading',
  planner('pdf:pdf', 'When an approved source is a PDF, use the installed PDF skill to inspect the rendered page as well as extracted text. Supply page, table or figure locators and deidentified excerpts.'),
  reviewer('PDF table evidence', 'For multi-column tables or footnotes, require page-layout confirmation that the extracted value belongs to the cited row and column.'));

bind('portable-sheet-round-trip suppression-aware-table-refresh age-standardization-audit codebook-drift',
  planner('spreadsheets:Spreadsheets', 'When the authorized input is a workbook, consult the installed Spreadsheets skill for export, recalculation and displayed-value checks. Supply shareable schema and synthetic boundary rows.'),
  tester('Workbook round trip', 'For workbook outputs, verify expected types, leading zeros, missing values, formulas and displayed totals after saving and reopening a synthetic fixture.'));

bind('citation-retrieval-regression forecast-baseline-challenge probability-forecast-audit skill-transfer-probe',
  planner('eval-harness', 'Use the installed eval-harness skill to freeze the baseline, evaluation cases and scoring rule before changing the candidate.'),
  tester('Held-out regression fixtures', 'Report per-case deltas and compare the candidate with the same baseline on the same frozen inputs. Keep development cases separate.'));

bind('macro-vintage-replay paper-strategy-friction cohort-flow-reconciliation health-indicator-crosswalk human-gene-identifier-audit human-expression-design-audit human-expression-results-qc fare-anomaly-audit travel-radar-dry-run feed-change-triage',
  tester('python-testing', 'If Python is the project’s test runtime, use parametrized synthetic fixtures covering the normal case, a missing or unknown value, and an invalid boundary. Report expected and observed values from the confirmed test command.'));

bind('rea-package-asset-diff',
  planner('reverse-engineer-anything', 'For an owner-authorized package inventory, use the installed REA skill to obtain offline asset names, sizes, format identifiers and hashes. Supply that text manifest to the workers.'));

bind('image-export-fidelity',
  tester('FFmpeg and ffprobe', 'For compatible image formats, compare decoded dimensions, orientation, alpha and colour metadata against known synthetic fixture expectations using an independently confirmed local command.'));

bind('project-log-disclosure',
  reviewer('documents:documents', 'When delivering a Word document, require rendered-page and extracted-text evidence for the redacted export and check metadata and retained comments separately.'));

bind('lorekeeper-continuity',
  planner('Lorekeeper', 'Obtain the local continuity report plus authorized scene IDs and excerpts. Distinguish established canon, chronology assumptions and possible retcons in the plan.'));

function resourcesFor(id) {
  return (bindings.get(id) || []).map(resource => ({...resource}));
}

module.exports = {resourcesFor};


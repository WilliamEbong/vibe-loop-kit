'use strict';

// Phrases from the owner's projects that do not appear in recipe titles.
const topics = [
  [['bioinformatics', 'transcriptomics', 'rna seq', 'rnaseq'], ['human-expression-design-audit','human-expression-results-qc','human-gene-identifier-audit']],
  [['public health', 'epidemiology'], ['observational-brief-review','health-indicator-crosswalk','cohort-flow-reconciliation','age-standardization-audit','suppression-aware-table-refresh']],
  [['biomed', 'biomedical research', 'medical research'], ['literature-search-replay','research-gap-triage','estimate-extraction-audit','study-family-linkage']],
  [['financial prediction', 'financial forecasting', 'forecasting', 'backtest', 'backtesting'], ['forecast-baseline-challenge','macro-vintage-replay','probability-forecast-audit','paper-strategy-friction']],
  [['investing', 'investment research'], ['investment-thesis-falsifier','filing-change-brief','forecast-baseline-challenge','paper-strategy-friction']],
  [['video editing', 'postproduction', 'post production'], ['interview-paper-cut','caption-repair','spoken-audio-conform','visual-essay-shot-plan','social-clip-adaptations']],
  [['social media', 'social marketing'], ['social-clip-adaptations','retention-edit-hypothesis','caption-repair']],
  [['reverse engineering', 'rea'], ['rea-package-asset-diff','clean-room-interaction-parity','portable-sheet-round-trip','image-export-fidelity']],
  [['craft anything'], ['clean-room-interaction-parity','portable-sheet-round-trip','image-export-fidelity']],
  [['qualia', 'qualitative research'], ['codebook-drift']],
  [['courseforge', 'e learning'], ['course-objective-alignment','course-learner-path','course-objective-transfer','course-research-refresh']],
  [['visualatlas', 'visual atlas'], ['visual-reference-direction','asset-attribution-ledger']],
  [['second brain'], ['knowledge-conflict-reconcile','vault-orphan-reconcile','video-to-vault-intake']],
];
const filler = new Set('and the for with from help find workflow workflows loop loops agent agents default defaults some that would like need want use'.split(' '));
function words(text) {
  return String(text ?? '').toLowerCase().match(/[a-z0-9]+/g) ?? [];
}
function search(entries, query) {
  const phrase = ' ' + words(query).join(' ') + ' ';
  const terms = new Set(words(query).filter(t => t.length > 2 && !filler.has(t)));
  const boost = new Map();
  for (const [aliases, ids] of topics) {
    if (!aliases.some(a => phrase.includes(' ' + a + ' '))) continue;
    ids.forEach((id, rank) => boost.set(id, Math.max(boost.get(id) || 0, 24 - rank)));
  }
  return entries.map(p => {
    if (p.id.toLowerCase() === String(query).trim().toLowerCase()) return {p, score: Infinity};
    const title = new Set(words([p.id,p.title,p.pack].join(' ')));
    const detail = new Set(words([p.when,p.input,p.output].join(' ')));
    const extra = new Set(words([...(p.steps || []),p.check,p.skip].join(' ')));
    let score = boost.get(p.id) || 0;
    for (const term of terms) score += title.has(term) ? 6 : detail.has(term) ? 2 : extra.has(term) ? 0.25 : 0;
    return {p, score};
  }).filter(hit => hit.score >= 1).sort((a,b) => b.score - a.score || a.p.id.localeCompare(b.p.id)).slice(0,5).map(hit => hit.p);
}
module.exports = { search };

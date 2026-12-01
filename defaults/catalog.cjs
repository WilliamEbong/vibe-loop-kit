'use strict';
const fs = require('node:fs');
const path = require('node:path');
const playbooks = require('./playbooks.json');
const packs = ['analysis', 'creative', 'portfolio', 'science'];
// Any other <name>.json here is a pack too (playbooks.json is not).
for (const f of fs.readdirSync(__dirname).sort()) { const m = /^([a-z0-9][a-z0-9-]*)\.json$/.exec(f); if (m && m[1] !== 'playbooks' && !packs.includes(m[1])) packs.push(m[1]); }
const entries = packs.flatMap(pack => JSON.parse(fs.readFileSync(path.join(__dirname, pack + '.json'), 'utf8')).map(item => ({...item, pack})));

function validate() {
  const ids = new Set();
  for (const p of entries) {
    for (const key of ['id','title','when','skip','input','output','check']) {
      if (typeof p[key] !== 'string' || !p[key].trim()) throw Error('Missing ' + key + ' in ' + p.id);
    }
    if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(p.id) || ids.has(p.id) || p.id === 'scratch') throw Error('Invalid or duplicate ID: ' + p.id);
    ids.add(p.id);
    const feedback = feedbackOf(p);
    if (!feedback || !['measure','change','stop'].every(k => typeof feedback[k] === 'string' && feedback[k].trim())) throw Error('Missing feedback: ' + p.id);
    for (const r of resourcesOf(p)) {
      if (!['planner','builder','tester','reviewer'].includes(r.owner) || !r.name?.trim() || !r.instruction?.trim()) throw Error('Invalid resource: ' + p.id);
    }
    if (!['standard','investigate-first'].includes(p.route) || !['parallel','build-first','test-first'].includes(p.workOrder)) throw Error('Invalid route: ' + p.id);
    if (!Array.isArray(p.steps) || p.steps.length < 2 || p.steps.length > 5 || !p.steps.every(s => typeof s === 'string' && /^.+ — .+/.test(s))) throw Error('Invalid steps: ' + p.id);
    if (!Array.isArray(p.owners) || p.owners.length !== p.steps.length || !p.owners.every(x => ['planner','builder','tester','reviewer'].includes(x))) throw Error('Invalid role assignment: ' + p.id);
    if (!Array.isArray(p.sources) || !p.sources.length || !p.sources.every(s => new URL(s).protocol === 'https:')) throw Error('Invalid sources: ' + p.id);
    checkTeam(p);
    if (p.allowSpecialist !== undefined && typeof p.allowSpecialist !== 'boolean') throw Error('Invalid allowSpecialist: ' + p.id);
    if (p.briefs !== undefined && (typeof p.briefs !== 'object' || !Object.entries(p.briefs).every(([k, b]) => ['builder', 'tester', 'reviewer'].includes(k) && b && typeof b.objective === 'string' && b.objective.trim()))) throw Error('Invalid briefs: ' + p.id);
    if (p.next !== undefined && (!Array.isArray(p.next) || !p.next.every(n => n && typeof n.to === 'string' && typeof n.when === 'string' && n.when.trim()))) throw Error('Invalid next: ' + p.id);
  }
  for (const p of entries) for (const n of p.next || []) if (!ids.has(n.to) || n.to === p.id) throw Error('Unknown next stage ' + n.to + ' in ' + p.id);
  const bookIds = new Set();
  for (const b of playbooks) {
    if (typeof b.id !== 'string' || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(b.id) || bookIds.has(b.id) || !ids.has(b.start) || !Array.isArray(b.edges) || !b.edges.length || ![b.title,b.stop].every(x => typeof x === 'string' && x.trim())) throw Error('Invalid playbook: ' + b.id);
    bookIds.add(b.id);
    const reachable = new Set([b.start]);
    // Each path is bounded and listed in execution order; a fresh proposal handles any retry.
    for (const e of b.edges) {
      if (!reachable.has(e.from) || !ids.has(e.to) || !e.when || !e.when.trim()) throw Error('Broken playbook edge: ' + b.id);
      reachable.add(e.to);
    }
    const visiting = new Set(), done = new Set();
    function walk(id) {
      if (visiting.has(id)) throw Error('Cycle in ' + b.id);
      if (done.has(id)) return;
      visiting.add(id);
      for (const e of b.edges.filter(x => x.from === id)) walk(e.to);
      visiting.delete(id);
      done.add(id);
    }
    walk(b.start);
  }
}
const search = query => require('./search.cjs').search(entries, query);
// Feedback and tool briefs come from the shared tables, or from a recipe's own `feedback` and `resources` fields.
const feedbackOf = p => require('./feedback.cjs').feedbackFor(p.id) || p.feedback;
const resourcesOf = p => [...require('./resources.cjs').resourcesFor(p.id), ...(Array.isArray(p.resources) ? p.resources : [])];
// Match the reviewer's preset prefix only in the observation column of approved rows.
function approvedLessons(project, id) {
  const file = path.join(project, '.vibe-loop', 'lessons.md');
  let body;
  try { body = fs.readFileSync(file, 'utf8'); }
  catch (error) { if (error.code === 'ENOENT' && fs.statSync(project).isDirectory()) return []; throw error; }
  const notes = [];
  for (const line of body.split(/\r?\n/)) {
    const cells = line.trim().split('|').map(cell => cell.trim());
    if (cells.length !== 8 || cells[0] || cells[7] || !/^L-\d+$/.test(cells[1]) || cells[2] !== 'approved') continue;
    const prefix = 'Preset ' + id + ': ';
    if (cells[4].startsWith(prefix) && cells[4].length <= 200) notes.push(cells[1] + ' ' + cells[4].slice(prefix.length));
  }
  return notes;
}
function nextStages(id) {
  return playbooks.flatMap(b => b.edges.filter(edge => edge.from === id).map(edge => ({
    playbook:b.id, when:edge.when, next:edge.to, handoff:edge.handoff || entries.find(p => p.id === id).output, stop:b.stop
  }))).concat((entries.find(p => p.id === id)?.next || []).map(n => ({ playbook:null, when:n.when, next:n.to, handoff:entries.find(p => p.id === id).output, stop:'' })));
}
// A preset's team (contract A17): size, helpers per lead, per-agent review, fix rounds, a one-line reason, and
// optional helper focus lines that are folded into the lead's brief.
const SIZES = ['small', 'medium', 'large', 'research'];
function checkTeam(p) {
  const t = p.team;
  if (!t || typeof t !== 'object') throw Error('Missing team: ' + p.id);
  if (!SIZES.includes(t.size)) throw Error('Invalid team size: ' + p.id);
  // Only fields a draft carries: anything else would pass here and then be dropped silently.
  for (const key of Object.keys(t)) if (!['size', 'why', 'fixRounds', 'builder', 'tester', 'reviewer'].includes(key)) throw Error('Unsupported team key ' + key + ': ' + p.id);
  if (typeof t.why !== 'string' || !t.why.trim() || t.why.length > 200 || /[\r\n]/.test(t.why)) throw Error('Invalid team reason: ' + p.id);
  if (!(Number.isInteger(t.fixRounds) && t.fixRounds >= 0 && t.fixRounds <= 2)) throw Error('Invalid fixRounds: ' + p.id);
  for (const lead of ['builder', 'tester', 'reviewer']) {
    const l = t[lead];
    if (!l || !Number.isInteger(l.scouts) || l.scouts < 0 || l.scouts > 5) throw Error('Invalid ' + lead + ' helpers: ' + p.id);
    if (lead !== 'reviewer' && typeof l.review !== 'boolean') throw Error('Invalid ' + lead + ' review: ' + p.id);
    if (lead === 'reviewer' && 'review' in l) throw Error('The reviewer has no per-agent review: ' + p.id);
    for (const key of Object.keys(l)) if (!['scouts', 'review', 'focus'].includes(key)) throw Error('Unsupported ' + lead + ' key ' + key + ': ' + p.id);
    const focus = l.focus ?? [];
    if (!Array.isArray(focus) || focus.length > l.scouts || !focus.every(f => typeof f === 'string' && f.trim() && f.length <= 200)) throw Error('Invalid ' + lead + ' helper focus: ' + p.id);
  }
}
// The runner's team fields only (A15): helper counts, reviews, fix rounds.
function teamOf(p) {
  const t = p.team;
  return { builder: { scouts: t.builder.scouts, review: t.builder.review }, tester: { scouts: t.tester.scouts, review: t.tester.review }, reviewer: { scouts: t.reviewer.scouts }, fixRounds: t.fixRounds };
}
const focusLine = (p, lead) => { const f = p.team[lead].focus || []; return f.length ? 'Helper focus: ' + f.join(' | ') + '.' : ''; };
// A recipe may give a lead a four-part brief: objective, output format, tools and what it must not cover.
const leadBrief = (p, lead) => { const b = p.briefs && p.briefs[lead]; return b ? ['Objective: ' + b.objective, b.format && 'Output: ' + b.format, b.tools && 'Tools: ' + b.tools, b.notCover && 'Do not cover: ' + b.notCover].filter(Boolean).join(' ') : ''; };
function draft(p, task, lessons = []) {
  if (!task?.trim()) throw Error('Supply the project-specific task.');
  if (!p) return {task, criteria:'', graph:'standard', workOrder:'parallel', allowSpecialist:false, reason:'', builder:'', tester:'', reviewer:''};
  const brief = owner => p.steps.filter((_,i) => p.owners[i] === owner).join(' ');
  const inputs = 'Use only supplied authorized material. Before approval confirm available inputs, project paths and a relevant check: ' + p.input;
  const boundary = p.pack === 'science' ? 'Population-level research only. Use only authorized, model-shareable inputs and outputs. Keep restricted records and matrices outside model-bound paths.' : '';
  const feedback = feedbackOf(p);
  const resources = resourcesOf(p);
  const hints = role => resources.filter(x => x.owner === role).map(x => x.name + ': ' + x.instruction).join(' ');
  return {
    defaultId:p.id, task, criteria: ['1. Produce ' + p.output, '2. Verify: ' + p.check, '3. ' + inputs, boundary, brief('planner') && 'Planning duty: ' + brief('planner'), p.handsOff && 'Hands off: ' + p.handsOff, hints('planner') && 'Scope resources during planning; execute only after approval via confirmed tools/checks. ' + hints('planner')].filter(Boolean).join('\n'),
    graph:p.route, workOrder:p.workOrder || 'parallel', allowSpecialist:p.route === 'investigate-first' && p.allowSpecialist === true,
    reason:'Starting default: ' + p.id + '. ' + p.when + ' Skip if applicable: ' + p.skip + (lessons.length ? '\nProject-approved lessons to evaluate for this case; cite only applicable IDs: ' + lessons.join(' | ') : ''),
    size:p.team.size, team:teamOf(p), teamReason:p.team.why,
    builder:[leadBrief(p, 'builder'), brief('builder'), hints('builder'), focusLine(p, 'builder'), 'Deliver: ' + p.output, 'Use scoped text artifacts or author reproducible local scripts. Identify any missing external evidence; never claim an unperformed operation.'].filter(Boolean).join(' '),
    tester:[leadBrief(p, 'tester'), brief('tester'), hints('tester'), focusLine(p, 'tester'), 'On repeated, comparable work with authorized evidence, use this feedback measure: ' + feedback.measure, 'Fixture inputs: ' + p.input, 'Independently design tests or evidence fixtures under test paths for: ' + p.check, 'Include a failing counterexample. The runner executes confirmed checks.'].filter(Boolean).join(' '),
    reviewer:[leadBrief(p, 'reviewer'), brief('reviewer'), hints('reviewer'), focusLine(p, 'reviewer'), 'If the measured result supports a reusable process change: ' + feedback.change + ' Stop rule: ' + feedback.stop, 'Use the existing proposal field for at most one conditional lesson beginning precisely with “Preset ' + p.id + ': ” (200 characters total). Leave it empty without qualifying evidence.', 'Verify the delivered artifact against the evidence and confirmed results: ' + p.check, 'Flag unsupported claims, unexecuted checks and unresolved exceptions.'].filter(Boolean).join(' ')
  };
}
// Session mode (specs/session-agents/contract.md section 2): a built-in shape or a recipe as a graph file.
// Helpers never go below the size row (D10); builder and tester paths are filled from checks.json at Propose.
const SIZE_ROW = { small: [0, 0, 0], medium: [1, 1, 0], large: [2, 2, 1], research: [2, 1, 2] };
const oneLine = (text, max) => String(text || '').replace(/\s+/g, ' ').trim().slice(0, max);
function graphOf(id) {
  const shapes = { standard: 'Build and test', 'investigate-first': 'Investigate, then build and test' };
  const p = shapes[id] ? null : entries.find(x => x.id === id);
  if (!shapes[id] && !p) throw Error('Unknown graph: ' + id + '. Use standard, investigate-first or a catalog ID.');
  const route = p ? p.route : id, order = p ? p.workOrder : 'parallel';
  const d = p ? draft(p, p.title) : null;
  const row = SIZE_ROW[p ? p.team.size : route === 'investigate-first' ? 'medium' : 'small'];
  const helpers = (lead, i) => Math.max(p ? p.team[lead].scouts : 0, row[i]);
  const job = (lead, fallback) => oneLine(d ? d[lead] : '', 600) || fallback;
  const nodes = [];
  if (route === 'investigate-first') nodes.push({ id: 'investigator', kind: 'investigator', label: 'Investigator', job: 'Find the cause and the facts the builder and tester need, and write them in your report.', paths: [], helpers: row[0], review: true, after: [] });
  const first = nodes.length ? ['investigator'] : [];
  nodes.push({ id: 'builder', kind: 'builder', label: 'Builder', job: job('builder', 'Make the change the criteria ask for.'), paths: [], helpers: helpers('builder', 0), review: true, after: order === 'test-first' ? [...first, 'tester'] : first });
  nodes.push({ id: 'tester', kind: 'tester', label: 'Tester', job: job('tester', 'Write the tests that prove the criteria.'), paths: [], helpers: helpers('tester', 1), review: true, after: order === 'build-first' ? [...first, 'builder'] : first });
  return { id, label: p ? oneLine(p.title, 60) : shapes[id], source: p ? 'catalog' : 'built-in', reason: '', defaultId: p ? p.id : '', nodes,
    reviewer: { job: job('reviewer', 'Judge the proof against the criteria, with the diff second.'), helpers: helpers('reviewer', 2) } };
}
const PACK_TITLES = { science: 'Biomedical, bioinformatics and public health', analysis: 'Investing, prediction, data products and artifact compatibility', creative: 'Video, social, design, courses and knowledge work', portfolio: 'Additional workflows', social: 'Social media and audiences', operations: 'Operations, inventory and purchasing', general: 'General work' };
const teamText = p => {
  const t = p.team, on = x => x ? 'review on' : 'review off';
  return 'Size ' + t.size + '. Builder: ' + t.builder.scouts + ' helper(s), ' + on(t.builder.review) + '. Tester: ' + t.tester.scouts + ' helper(s), ' + on(t.tester.review) + '. Reviewer: ' + t.reviewer.scouts + ' helper(s). Fix rounds: ' + t.fixRounds + '. ' + t.why;
};
// CATALOG.md is generated from the data; edit the pack files, then run: node defaults/catalog.cjs markdown --write
function markdown() {
  const out = ['# Vibe Loop catalog', '', 'A default is a starting graph: the orchestrator may add agents the job needs, and saves the result as a project graph. The team shown is the minimum; it is never cut without the owner\'s own words. Each ID opens a full recipe with `node defaults/catalog.cjs show ID`. A route describes the initial graph. The work order controls the builder and tester. Every preset runs as a team: each lead that produces work has its own Codex review, helpers are sized to the work, and the final review and project checks run afterward.', '', '## ' + (['No','One','Two','Three','Four','Five','Six','Seven','Eight','Nine','Ten','Eleven','Twelve'][playbooks.length] ?? playbooks.length) + ' conditional playbooks', ''];
  for (const b of playbooks) {
    out.push('### ' + b.title, '', 'Start with `' + b.start + '`. ' + b.stop, '');
    for (const e of b.edges) out.push('- `' + e.from + '` → `' + e.to + '` when ' + e.when.charAt(0).toLowerCase() + e.when.slice(1).replace(/\.?\s*$/, '.') + (e.handoff ? ' ' + e.handoff : ''));
    out.push('');
  }
  const order = ['science', 'analysis', 'creative', 'portfolio', ...packs.filter(x => !['science', 'analysis', 'creative', 'portfolio'].includes(x))];
  for (const pack of order) {
    out.push('## ' + (PACK_TITLES[pack] || pack.charAt(0).toUpperCase() + pack.slice(1)), '');
    for (const p of entries.filter(x => x.pack === pack)) {
      out.push('### ' + p.title, '', '`' + p.id + '` · ' + p.route + ' · ' + p.workOrder, '', p.when + ' ' + p.output, '', '**When this default does not apply.** ' + p.skip, '', '**Acceptance.** ' + p.check, '', '**Team.** ' + teamText(p), '');
      if (p.next?.length) out.push('**Next.** ' + p.next.map(n => '`' + n.to + '` when ' + n.when.charAt(0).toLowerCase() + n.when.slice(1).replace(/\.?\s*$/, '.')).join(' '), '');
    }
  }
  return out.join('\n').replace(/\n+$/, '\n');
}
function main([cmd='list',arg,...rest]) {
  validate();
  const rows = list => list.map(p => [p.id,p.pack,p.title].join('\t')).join('\n');
  if (cmd === 'validate') return 'Validated ' + entries.length + ' unique defaults in ' + packs.length + ' packs.';
  if (cmd === 'markdown' && arg === '--write') { fs.writeFileSync(path.join(__dirname, 'CATALOG.md'), markdown().replace(/\n/g, '\r\n'), 'utf8'); return 'Wrote ' + path.join(__dirname, 'CATALOG.md'); }
  if (cmd === 'markdown') return markdown().replace(/\n$/, '');
  if (cmd === 'paths') return playbooks.map(b => b.id + '\t' + b.title).join('\n');
  if (cmd === 'path') {
    const b = playbooks.find(x => x.id === arg);
    if (!b) throw Error('Unknown playbook: ' + arg);
    return JSON.stringify(b,null,2);
  }
  if (cmd === 'list') {
    if (arg && !packs.includes(arg)) throw Error('Unknown pack. Options: ' + packs.join(', '));
    return rows(entries.filter(p => !arg || arg === p.pack));
  }
  if (cmd === 'find') {
    if (!arg) throw Error('Supply search words.');
    return rows(search([arg,...rest].join(' '))) || 'No match. Try another term, list a pack, or start from scratch.';
  }
  if (cmd === 'graph') return JSON.stringify(graphOf(arg), null, 2);
  const p = entries.find(item => item.id === arg);
  if (cmd === 'next' && p) return JSON.stringify(nextStages(p.id),null,2);
  if (cmd === 'show' && p) return JSON.stringify({...p, feedback:feedbackOf(p), resources:resourcesOf(p)},null,2);
  if (cmd === 'draft' && (p || arg === 'scratch')) {
    const [task,...flags] = rest;
    const options = {};
    for (let i=0;i<flags.length;i+=2) {
      const key = flags[i];
      if (!['--project','--out'].includes(key) || !flags[i+1] || Object.hasOwn(options,key)) throw Error('Use draft ID "task" [--project PROJECT] [--out NEW_FILE].');
      options[key] = flags[i+1];
    }
    const lessons = p && options['--project'] ? approvedLessons(options['--project'], p.id) : [];
    const json = JSON.stringify(draft(p,task,lessons),null,2);
    if (!options['--out']) return json;
    fs.writeFileSync(options['--out'],json+'\n',{encoding:'utf8',flag:'wx'});
    return 'Editable starter: ' + path.resolve(options['--out']);
  }
  throw Error('Use list [pack], find WORDS, show ID, paths, path ID, next ID, draft ID|scratch "task" [--project PROJECT] [--out NEW_FILE], graph standard|investigate-first|ID, markdown [--write], or validate.');
}
if (require.main === module) {
  try { console.log(main(process.argv.slice(2))); }
  catch (e) { console.error(e.message); process.exitCode=1; }
}
module.exports = {graphOf,validate,entries,search,draft,nextStages,approvedLessons,markdown,teamOf,checkTeam};


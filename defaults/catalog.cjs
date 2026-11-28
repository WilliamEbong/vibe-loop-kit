'use strict';
const fs = require('node:fs');
const path = require('node:path');
const playbooks = require('./playbooks.json');
const packs = ['analysis', 'creative', 'portfolio', 'science'];
const entries = packs.flatMap(pack => JSON.parse(fs.readFileSync(path.join(__dirname, pack + '.json'), 'utf8')).map(item => ({...item, pack})));

function validate() {
  const ids = new Set();
  for (const p of entries) {
    for (const key of ['id','title','when','skip','input','output','check']) {
      if (typeof p[key] !== 'string' || !p[key].trim()) throw Error('Missing ' + key + ' in ' + p.id);
    }
    if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(p.id) || ids.has(p.id) || p.id === 'scratch') throw Error('Invalid or duplicate ID: ' + p.id);
    ids.add(p.id);
    const feedback = require('./feedback.cjs').feedbackFor(p.id);
    if (!feedback || !['measure','change','stop'].every(k => typeof feedback[k] === 'string' && feedback[k].trim())) throw Error('Missing feedback: ' + p.id);
    for (const r of require('./resources.cjs').resourcesFor(p.id)) {
      if (!['planner','builder','tester','reviewer'].includes(r.owner) || !r.name?.trim() || !r.instruction?.trim()) throw Error('Invalid resource: ' + p.id);
    }
    if (!['standard','investigate-first'].includes(p.route) || !['parallel','build-first','test-first'].includes(p.workOrder)) throw Error('Invalid route: ' + p.id);
    if (!Array.isArray(p.steps) || p.steps.length < 2 || p.steps.length > 5 || !p.steps.every(s => typeof s === 'string' && /^.+ — .+/.test(s))) throw Error('Invalid steps: ' + p.id);
    if (!Array.isArray(p.owners) || p.owners.length !== p.steps.length || !p.owners.every(x => ['planner','builder','tester','reviewer'].includes(x))) throw Error('Invalid role assignment: ' + p.id);
    if (!Array.isArray(p.sources) || !p.sources.length || !p.sources.every(s => new URL(s).protocol === 'https:')) throw Error('Invalid sources: ' + p.id);
  }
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
  })));
}
function draft(p, task, lessons = []) {
  if (!task?.trim()) throw Error('Supply the project-specific task.');
  if (!p) return {task, criteria:'', graph:'standard', workOrder:'parallel', allowSpecialist:false, reason:'', builder:'', tester:'', reviewer:''};
  const brief = owner => p.steps.filter((_,i) => p.owners[i] === owner).join(' ');
  const inputs = 'Use only supplied authorized material. Before approval confirm available inputs, project paths and a relevant check: ' + p.input;
  const boundary = p.pack === 'science' ? 'Population-level research only. Use only authorized, model-shareable inputs and outputs. Keep restricted records and matrices outside model-bound paths.' : '';
  const feedback = require('./feedback.cjs').feedbackFor(p.id);
  const resources = require('./resources.cjs').resourcesFor(p.id);
  const hints = role => resources.filter(x => x.owner === role).map(x => x.name + ': ' + x.instruction).join(' ');
  return {
    defaultId:p.id, task, criteria: ['1. Produce ' + p.output, '2. Verify: ' + p.check, '3. ' + inputs, boundary, brief('planner') && 'Planning duty: ' + brief('planner'), hints('planner') && 'Scope resources during planning; execute only after approval via confirmed tools/checks. ' + hints('planner')].filter(Boolean).join('\n'),
    graph:p.route, workOrder:p.workOrder || 'parallel', allowSpecialist:false,
    reason:'Starting default: ' + p.id + '. ' + p.when + ' Skip if applicable: ' + p.skip + (lessons.length ? '\nProject-approved lessons to evaluate for this case; cite only applicable IDs: ' + lessons.join(' | ') : ''),
    builder:[brief('builder'), hints('builder'), 'Deliver: ' + p.output, 'Use scoped text artifacts or author reproducible local scripts. Identify any missing external evidence; never claim an unperformed operation.'].filter(Boolean).join(' '),
    tester:[brief('tester'), hints('tester'), 'On repeated, comparable work with authorized evidence, use this feedback measure: ' + feedback.measure, 'Fixture inputs: ' + p.input, 'Independently design tests or evidence fixtures under test paths for: ' + p.check, 'Include a failing counterexample. The runner executes confirmed checks.'].filter(Boolean).join(' '),
    reviewer:[brief('reviewer'), hints('reviewer'), 'If the measured result supports a reusable process change: ' + feedback.change + ' Stop rule: ' + feedback.stop, 'Use the existing proposal field for at most one conditional lesson beginning precisely with “Preset ' + p.id + ': ” (200 characters total). Leave it empty without qualifying evidence.', 'Verify the delivered artifact against the evidence and confirmed results: ' + p.check, 'Flag unsupported claims, unexecuted checks and unresolved exceptions.'].filter(Boolean).join(' ')
  };
}
function main([cmd='list',arg,...rest]) {
  validate();
  const rows = list => list.map(p => [p.id,p.pack,p.title].join('\t')).join('\n');
  if (cmd === 'validate') return 'Validated ' + entries.length + ' unique defaults in ' + packs.length + ' packs.';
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
  const p = entries.find(item => item.id === arg);
  if (cmd === 'next' && p) return JSON.stringify(nextStages(p.id),null,2);
  if (cmd === 'show' && p) return JSON.stringify({...p, feedback:require('./feedback.cjs').feedbackFor(p.id), resources:require('./resources.cjs').resourcesFor(p.id)},null,2);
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
  throw Error('Use list [pack], find WORDS, show ID, paths, path ID, next ID, draft ID|scratch "task" [--project PROJECT] [--out NEW_FILE], or validate.');
}
if (require.main === module) {
  try { console.log(main(process.argv.slice(2))); }
  catch (e) { console.error(e.message); process.exitCode=1; }
}
module.exports = {validate,entries,search,draft,nextStages,approvedLessons};


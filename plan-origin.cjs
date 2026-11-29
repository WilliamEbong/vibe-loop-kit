'use strict';
// Describe where a proposal came from: a named default used as drafted, a customised default, or scratch.
// Usage: node plan-origin.cjs <proposal.json>. Prints {origin, defaultId, changes, responsibilities, proposedTools, followUps}.
const fs = require('node:fs');
const path = require('node:path');

const labels = { graph: 'Graph', workOrder: 'Work order', allowSpecialist: 'Specialist consultation',
  criteria: 'Acceptance criteria', reason: 'Rationale', builder: 'Builder brief', tester: 'Tester brief', reviewer: 'Reviewer brief' };
const show = (key, value) => key === 'allowSpecialist' ? (value ? 'allowed' : 'not allowed') : String(value);

function describe(proposal, catalog) {
  const id = proposal.defaultId;
  if (id === undefined || id === null || id === 'scratch') return { origin: 'scratch', defaultId: '', changes: [], responsibilities: [], proposedTools: [], followUps: [] };
  if (typeof id !== 'string' || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(id)) throw Error('Invalid defaultId.');
  const recipe = catalog.entries.find(p => p.id === id);
  if (!recipe) throw Error(catalog.entries.length ? 'Unknown default: ' + id + '. Run node defaults/catalog.cjs find WORDS.' : 'No defaults catalog is installed, so ' + id + ' is unknown; plan from scratch.');
  const start = catalog.draft(recipe, proposal.task);
  const changes = [];
  for (const key of ['graph', 'workOrder', 'allowSpecialist']) {
    if (start[key] !== proposal[key]) changes.push(labels[key] + ': ' + show(key, start[key]) + ' → ' + show(key, proposal[key]));
  }
  // Team shape (contract A17): size, helpers and reviews per lead, fix rounds, reason.
  if (start.team) {
    if (start.size !== proposal.size) changes.push('Size: ' + start.size + ' → ' + (proposal.size ?? 'not stated'));
    const team = proposal.team;
    if (!team || typeof team !== 'object') changes.push('Team: left to the size default');
    else {
      for (const lead of ['builder', 'tester', 'reviewer']) {
        const was = start.team[lead], now = team[lead] ?? {};
        if ((now.scouts ?? null) !== was.scouts) changes.push('Team: ' + lead + ' helpers ' + was.scouts + ' → ' + (now.scouts ?? 'size default'));
        if (lead !== 'reviewer' && (now.review ?? null) !== was.review) changes.push('Team: ' + lead + ' review ' + (was.review ? 'on' : 'off') + ' → ' + (now.review === undefined ? 'size default' : now.review ? 'on' : 'off'));
      }
      if ((team.fixRounds ?? null) !== start.team.fixRounds) changes.push('Team: fix rounds ' + start.team.fixRounds + ' → ' + (team.fixRounds ?? 'size default'));
      if (team.maxCalls) changes.push('Team: call cap ' + team.maxCalls);
    }
    if (String(start.teamReason ?? '').trim() !== String(proposal.teamReason ?? '').trim()) changes.push('Team reason edited');
    if (proposal.ownerReview === false) changes.push('Owner review: off');
  }
  const responsibilities = [];
  recipe.steps.forEach((step, i) => {
    const owner = recipe.owners[i];
    const field = owner === 'planner' ? 'criteria' : owner;
    const duty = step.split(' — ')[0].trim();
    if (String(proposal[field] ?? '').includes(step)) responsibilities.push({ duty, owner, text: step });
    else changes.push('Removed duty: ' + duty + ' (' + owner + ')');
  });
  // `draft --project` appends approved project lessons to the rationale; citing them is not a change to the default.
  // Only the exact line the catalog writes: lesson IDs with their text, joined by " | ".
  const lessonNote = /\r?\nProject-approved lessons to evaluate for this case; cite only applicable IDs: L-\d+ [^|\r\n]+(?: \| L-\d+ [^|\r\n]+)*$/;
  for (const key of ['criteria', 'reason', 'builder', 'tester', 'reviewer']) {
    const own = String(proposal[key] ?? '');
    const mine = key === 'reason' ? own.replace(lessonNote, '') : own;
    if (String(start[key]).trim() !== mine.trim()) changes.push(labels[key] + ' edited');
  }
  // Tool and skill briefs and playbook follow-ups are proposals only: workers get scoped text and the runner
  // executes only confirmed checks, and a follow-up needs its own proposal and approval.
  const fieldOf = owner => owner === 'planner' ? 'criteria' : owner;
  // Shared tool briefs plus any the recipe declares itself.
  const resources = [...(catalog.resourcesFor ? catalog.resourcesFor(id) : []), ...(Array.isArray(recipe.resources) ? recipe.resources : [])];
  const proposedTools = resources.filter(r => String(proposal[fieldOf(r.owner)] ?? '').includes(r.name + ': ')).map(r => ({ name: r.name, owner: r.owner }));
  const followUps = (catalog.nextStages ? catalog.nextStages(id) : []).map(s => ({ next: s.next, when: s.when }));
  return { origin: changes.length ? 'customised' : 'default', defaultId: id, changes, responsibilities, proposedTools, followUps };
}

if (require.main === module) {
  try {
    const proposal = JSON.parse(fs.readFileSync(process.argv[2], 'utf8').trim());
    // The defaults catalog is optional. Without it a scratch plan is described as usual and a named default is refused.
    const file = name => path.join(__dirname, 'defaults', name);
    const catalog = fs.existsSync(file('catalog.cjs'))
      ? { ...require(file('catalog.cjs')), ...(fs.existsSync(file('resources.cjs')) ? require(file('resources.cjs')) : {}) }
      : { entries: [], draft: () => { throw Error('No defaults catalog is installed; plan from scratch.'); } };
    process.stdout.write(JSON.stringify(describe(proposal, catalog)));
  } catch (e) { console.error(e.message); process.exitCode = 1; }
}
module.exports = { describe };

'use strict';
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { entries, validate, search, draft } = require('./catalog.cjs');
const fs = require('node:fs'), os = require('node:os'), path = require('node:path');
validate();
for (const p of entries) {
  const plan = draft(p,'Local fixture task');
  const {feedbackFor} = require('./feedback.cjs');
  const {resourcesFor} = require('./resources.cjs');
  const feedback = feedbackFor(p.id) || p.feedback;
  assert.ok(plan.tester.includes(feedback.measure) && plan.reviewer.includes(feedback.change) && plan.reviewer.includes(feedback.stop),p.id);
  assert.ok(plan.reviewer.includes('Preset ' + p.id + ': '));
  for (const resource of [...resourcesFor(p.id), ...(p.resources || [])]) {
    const owner = resource.owner === 'planner' ? 'criteria' : resource.owner;
    assert.ok(plan[owner].includes(resource.instruction),p.id);
  }
  assert.equal(plan.defaultId,p.id);
  assert.equal(plan.graph,p.route);
  assert.equal(plan.workOrder,p.workOrder || 'parallel');
  assert.equal(plan.allowSpecialist, p.route === 'investigate-first' && p.allowSpecialist === true);
  assert.ok(plan.criteria.includes(p.check));
  assert.ok(plan.reason.includes(p.id));
  p.steps.forEach((step,i) => assert.ok(plan[p.owners[i] === 'planner' ? 'criteria' : p.owners[i]].includes(step)));
  plan.workOrder = 'test-first';
  assert.equal(draft(p,'Local fixture task').workOrder,p.workOrder || 'parallel');
  assert.equal(search(p.id)[0].id,p.id);
}
const {nextStages} = require('./catalog.cjs');
const recut = nextStages('retention-edit-hypothesis');
assert.ok(recut.some(e => e.next === 'video-note-fidelity' && e.handoff && e.stop));
assert.deepEqual(nextStages('nonexistent'),[]);
assert.ok(!nextStages('caption-repair').some(e => e.playbook === 'retention-to-source-checked-recut'));
const caption = draft(entries.find(p => p.id === 'caption-repair'),'Repair sidecar captions');
assert.ok(!caption.tester.includes('channel layout') && !caption.builder.includes('Render to a new filename'));
assert.ok(caption.criteria.includes('propose transcription separately'));
const cases = [
 ['bioinformatics','human-expression-design-audit'],['public health','health-indicator-crosswalk'],
 ['financial prediction','forecast-baseline-challenge'],['reverse engineering','rea-package-asset-diff'],
 ['Craft Anything','clean-room-interaction-parity'],['video editing','interview-paper-cut'],['social media','social-clip-adaptations']
];
for (const [q,id] of cases) assert.ok(search(q).some(r=>r.id===id),q);
assert.equal(search('zzzzzzzz').length,0);
assert.equal(draft(null,'Novel task').builder,'');
const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'vibe-catalog-test-'));
try {
  const memory = path.join(tmp,'.vibe-loop','lessons.md');
  fs.mkdirSync(path.dirname(memory));
  const recipe = entries[0];
  const marker = 'Preset ' + recipe.id + ': rerun the cutoff fixture when the filing changes.';
  const row = state => '| L-001 | ' + state + ' | Reviewing similar work | ' + marker + ' | Reviewer (run fixture). | Project rules change |';
  const other = '| L-002 | approved | Reviewing similar work | Preset other: unrelated observation | run B | revisit |';
  const argsForProject = [path.join(__dirname,'catalog.cjs'),'draft',recipe.id,'Repeat task','--project',tmp];
  for (const [state,eligible] of [['proposed',false],['approved',true],['retired',false]]) {
    fs.writeFileSync(memory,row(state)+'\n'+other+'\n');
    const result = JSON.parse(execFileSync(process.execPath,argsForProject,{encoding:'utf8'}));
    assert.equal(result.reason.includes('L-001'),eligible,state);
    assert.ok(!result.reason.includes('L-002'));
    assert.equal(result.criteria,draft(recipe,'Repeat task').criteria);
  }
  const dest=path.join(tmp,'working copy.json');
  const args=[path.join(__dirname,'catalog.cjs'),'draft',entries[0].id,'An editable task','--out',dest];
  execFileSync(process.execPath,args);
  assert.equal(JSON.parse(fs.readFileSync(dest,'utf8')).task,'An editable task');
  assert.throws(()=>execFileSync(process.execPath,args,{stdio:'pipe'}),/Command failed/);
} finally { fs.rmSync(tmp,{recursive:true}); }
// Team shape (contract A17): every draft carries a considered team, folded helper focus, and CATALOG.md is generated.
{
  const { teamOf, markdown, checkTeam } = require('./catalog.cjs');
  const sizes = new Set(), shapes = new Set();
  for (const p of entries) {
    const plan = draft(p, 'Team fixture task');
    assert.deepEqual(plan.team, teamOf(p), p.id);
    assert.equal(plan.size, p.team.size, p.id);
    assert.equal(plan.teamReason, p.team.why, p.id);
    assert.ok(plan.team.builder.review && plan.team.tester.review, 'builder and tester reviews on: ' + p.id);
    for (const lead of ['builder', 'tester', 'reviewer']) for (const f of p.team[lead].focus || []) assert.ok(plan[lead].includes(f), 'focus in brief: ' + p.id);
    sizes.add(p.team.size);
    shapes.add(JSON.stringify(plan.team));
  }
  assert.equal(sizes.size, 4, 'all four sizes are used');
  assert.ok(shapes.size >= 6, 'teams differ with the work, not one blanket number');
  const research = entries.filter(p => p.team.size === 'research');
  assert.ok(research.every(p => p.team.reviewer.scouts < 2 || (p.team.reviewer.focus || []).length === p.team.reviewer.scouts), 'research reviewer helpers have distinct focus');
  assert.equal(fs.readFileSync(path.join(__dirname, 'CATALOG.md'), 'utf8').split(String.fromCharCode(13)).join(''), markdown(), 'CATALOG.md is out of date: node defaults/catalog.cjs markdown --write');
  assert.throws(() => checkTeam({ ...entries[0], team: { ...entries[0].team, builder: { scouts: 6, review: true } } }), /helpers/, 'helper cap enforced');
  assert.throws(() => checkTeam({ ...entries[0], team: { ...entries[0].team, maxCalls: 12 } }), /Unsupported team key maxCalls/, 'a team key a draft would drop is refused');
  assert.throws(() => checkTeam({ ...entries[0], team: { ...entries[0].team, tester: { scouts: 0, review: true, model: 'x' } } }), /Unsupported tester key/);
}
// A new pack file is picked up by itself, with its own feedback, tool briefs and next stages.
{
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'vibe-pack-test-'));
  try {
    for (const f of fs.readdirSync(__dirname)) if (/\.(cjs|json)$/.test(f)) fs.copyFileSync(path.join(__dirname, f), path.join(dir, f));
    const base = entries[0];
    const recipe = { id: 'new-pack-fixture', title: 'Fixture', when: 'Testing a new pack.', skip: 'Never.', input: 'One file.', output: 'One report.', check: 'The report exists.', route: 'standard', workOrder: 'parallel',
      steps: ['Writer — write the report.', 'Checker — check the report.'], owners: ['builder', 'tester'], sources: ['https://example.org/'],
      team: { size: 'small', why: 'One file.', fixRounds: 1, builder: { scouts: 0, review: true }, tester: { scouts: 0, review: true }, reviewer: { scouts: 0 } },
      feedback: { measure: 'Count reports.', change: 'Change nothing.', stop: 'Stop.' }, resources: [{ owner: 'tester', name: 'fixture-tool', instruction: 'Use the fixture tool.' }],
      next: [{ to: base.id, when: 'More work is needed.' }] };
    fs.writeFileSync(path.join(dir, 'extra-2.json'), JSON.stringify([recipe]));
    const run = (...a) => execFileSync(process.execPath, [path.join(dir, 'catalog.cjs'), ...a], { encoding: 'utf8', stdio: 'pipe' });
    assert.ok(run('validate').includes('Validated ' + (entries.length + 1) + ' unique defaults in ' + (new Set(entries.map(e => e.pack)).size + 1) + ' packs'));
    const plan = JSON.parse(run('draft', 'new-pack-fixture', 'A task'));
    assert.ok(plan.tester.includes('Count reports.') && plan.tester.includes('Use the fixture tool.'));
    assert.equal(JSON.parse(run('next', 'new-pack-fixture'))[0].next, base.id);
    assert.match(run('markdown'), /## Extra[\s\S]*new-pack-fixture/);
    fs.writeFileSync(path.join(dir, 'extra-2.json'), JSON.stringify([{ ...recipe, next: [{ to: 'no-such-id', when: 'x' }] }]));
    assert.throws(() => run('validate'), /Unknown next stage/);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
}
console.log('PASS: every recipe compiled, ownership and checks preserved, named/edited/scratch, domain discovery, overwrite protection, considered teams and a generated CATALOG.md.');


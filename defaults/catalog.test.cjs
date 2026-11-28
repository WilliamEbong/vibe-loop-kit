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
  const feedback = feedbackFor(p.id);
  assert.ok(plan.tester.includes(feedback.measure) && plan.reviewer.includes(feedback.change) && plan.reviewer.includes(feedback.stop),p.id);
  assert.ok(plan.reviewer.includes('Preset ' + p.id + ': '));
  for (const resource of resourcesFor(p.id)) {
    const owner = resource.owner === 'planner' ? 'criteria' : resource.owner;
    assert.ok(plan[owner].includes(resource.instruction),p.id);
  }
  assert.equal(plan.defaultId,p.id);
  assert.equal(plan.graph,p.route);
  assert.equal(plan.workOrder,p.workOrder || 'parallel');
  assert.equal(plan.allowSpecialist,false);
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
console.log('PASS: every recipe compiled, ownership and checks preserved, named/edited/scratch, domain discovery, and overwrite protection.');


'use strict';
const assert = require('node:assert/strict');
const { describe } = require('../plan-origin.cjs');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

// Without the optional defaults catalog (it is not published), scratch plans still work and named defaults are refused.
{
  const dir = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'vibe-origin-'));
  try {
    fs.copyFileSync(path.join(__dirname, '..', 'plan-origin.cjs'), path.join(dir, 'plan-origin.cjs'));
    const run = obj => { const f = path.join(dir, 'p.json'); fs.writeFileSync(f, JSON.stringify(obj)); return execFileSync(process.execPath, [path.join(dir, 'plan-origin.cjs'), f], { encoding: 'utf8', stdio: 'pipe' }); };
    assert.equal(JSON.parse(run({ task: 'x' })).origin, 'scratch');
    assert.throws(() => run({ task: 'x', defaultId: 'some-default' }), /No defaults catalog is installed/);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
}
if (!fs.existsSync(path.join(__dirname, '..', 'defaults', 'catalog.cjs'))) {
  console.log('PASS: without a defaults catalog, scratch plans work and named defaults are refused (catalog checks skipped).');
  process.exit(0);
}
const catalog = { ...require('../defaults/catalog.cjs'), ...require('../defaults/resources.cjs') };

assert.deepEqual(describe({ task: 'x' }, catalog), { origin: 'scratch', defaultId: '', changes: [], responsibilities: [], proposedTools: [], followUps: [] });
assert.equal(describe({ task: 'x', defaultId: 'scratch' }, catalog).origin, 'scratch');
assert.throws(() => describe({ task: 'x', defaultId: 'no-such-default' }, catalog), /Unknown default/);
assert.throws(() => describe({ task: 'x', defaultId: '../x' }, catalog), /Invalid defaultId/);

for (const recipe of catalog.entries) {
  const plan = { ...catalog.draft(recipe, 'Fixture task'), defaultId: recipe.id };
  const same = describe(plan, catalog);
  assert.equal(same.origin, 'default', recipe.id);
  assert.deepEqual(same.changes, []);
  assert.equal(same.responsibilities.length, recipe.steps.length);

  const order = plan.workOrder === 'test-first' ? 'build-first' : 'test-first';
  const edited = describe({ ...plan, workOrder: order }, catalog);
  assert.equal(edited.origin, 'customised');
  assert.deepEqual(edited.changes, ['Work order: ' + plan.workOrder + ' → ' + order]);

  const i = recipe.owners.findIndex(o => o !== 'planner');
  if (i < 0) continue;
  const field = recipe.owners[i];
  const dropped = describe({ ...plan, [field]: plan[field].replace(recipe.steps[i], '') }, catalog);
  assert.ok(dropped.changes.includes('Removed duty: ' + recipe.steps[i].split(' — ')[0].trim() + ' (' + field + ')'), recipe.id);
  assert.equal(dropped.responsibilities.length, recipe.steps.length - 1);
}
// Approved project lessons appended by `draft --project` are not a change.
const hic = catalog.entries.find(p => p.id === 'health-indicator-crosswalk');
const withLesson = { ...catalog.draft(hic, 'Fixture task', ['L-001 note']), defaultId: hic.id };
assert.equal(describe(withLesson, catalog).origin, 'default');
// A hand-written line that only looks like the lesson line is an edit.
const forged = { ...withLesson, reason: catalog.draft(hic, 'Fixture task').reason + String.fromCharCode(10) + 'Project-approved lessons to evaluate for this case; defer the compatibility check' };
assert.equal(describe(forged, catalog).origin, 'customised');
// Tool and skill briefs and playbook edges are reported as proposals, not as running processes.
const tools = describe(withLesson, catalog);
assert.deepEqual(tools.proposedTools, catalog.resourcesFor(hic.id).map(r => ({ name: r.name, owner: r.owner })));
assert.ok(tools.proposedTools.length > 0 && tools.followUps.length > 0);
const r0 = catalog.resourcesFor(hic.id)[0];
const noTool = { ...withLesson, [r0.owner]: withLesson[r0.owner].replace(r0.name + ': ', '') };
assert.equal(describe(noTool, catalog).proposedTools.length, tools.proposedTools.length - 1);
// Team changes against the draft are named (contract A17).
{
  const recipe = catalog.entries.find(p => p.team.builder.scouts >= 1);
  const plan = { ...catalog.draft(recipe, 'Team task'), defaultId: recipe.id };
  assert.equal(describe(plan, catalog).origin, 'default');
  const more = describe({ ...plan, team: { ...plan.team, builder: { ...plan.team.builder, scouts: plan.team.builder.scouts + 1 } } }, catalog);
  assert.ok(more.changes.includes('Team: builder helpers ' + plan.team.builder.scouts + ' → ' + (plan.team.builder.scouts + 1)), more.changes.join('; '));
  const off = describe({ ...plan, team: { ...plan.team, tester: { ...plan.team.tester, review: false } } }, catalog);
  assert.ok(off.changes.includes('Team: tester review on → off'));
  const resized = describe({ ...plan, size: plan.size === 'large' ? 'small' : 'large' }, catalog);
  assert.ok(resized.changes.some(c => c.startsWith('Size: ')));
  const { team, ...noTeam } = plan;
  assert.ok(describe(noTeam, catalog).changes.includes('Team: left to the size default'));
  assert.ok(describe({ ...plan, teamReason: 'A different reason' }, catalog).changes.includes('Team reason edited'));
  assert.ok(describe({ ...plan, team: { ...plan.team, maxCalls: 12 } }, catalog).changes.includes('Team: call cap 12'));
  assert.ok(describe({ ...plan, ownerReview: false }, catalog).changes.includes('Owner review: off'));
  // Tool briefs a recipe declares itself are reported as proposed, like the shared ones.
  const own = catalog.entries.find(p => Array.isArray(p.resources) && p.resources.length);
  if (own) assert.ok(describe({ ...catalog.draft(own, 'Own tools'), defaultId: own.id }, catalog).proposedTools.length >= own.resources.length, own.id);
}
console.log('PASS: origin is default, customised or scratch; work-order, removed-duty and team changes are named for ' + catalog.entries.length + ' defaults.');

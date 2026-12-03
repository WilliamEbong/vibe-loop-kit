'use strict';
// D8: trials, switch-off and retirement from measured runs, with no model call.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const L = require(path.resolve(__dirname, '..', 'lessons.cjs'));

const project = fs.mkdtempSync(path.join(os.tmpdir(), 'vibe-lessons-test-'));
const vl = path.join(project, '.vibe-loop');
fs.mkdirSync(vl, { recursive: true });
const row = (id, state, revisit) => `| ${id} | ${state} | Planning | Text of ${id} | Run 1 | ${revisit} |`;
fs.writeFileSync(path.join(vl, 'lessons.md'), ['# Lessons', '', '| ID | State | Applies when | Observation and next check | Evidence | Revisit when |', '|---|---|---|---|---|---|',
  row('L-001', 'proposed', 'sign: rounds; kind: builder'), row('L-002', 'proposed', 'sign: reviewCalls; kind: builder'),
  row('L-003', 'proposed', 'The tool changes'), row('L-004', 'approved', 'sign: agentMinutes; kind: tester')].join('\n'));
const state = id => L.load(project).rows.find(r => r.id === id).state;

// Approval: a sign means a trial; a second trial for the same kind waits; no sign means plain approval.
assert.match(L.approve(project, 'L-001'), /trial/);
assert.match(L.approve(project, 'L-002'), /waiting/);
assert.match(L.approve(project, 'L-003'), /approved/);

// Runs: four baselines without lessons (rounds 2), then three runs using L-001 with no gain (rounds 2).
const runs = [];
let n = 0;
function run(lessons, rounds, agentMinutes = 10) {
  runs.push({ kind: 'run', session: 's' + (++n), revision: 1, graph: 'g', size: 'small', elapsedMinutes: 5, rounds, agentMinutes, lessons });
  fs.writeFileSync(path.join(vl, 'measurements.jsonl'), runs.map(r => JSON.stringify(r)).join('\n') + '\n');
  return L.settle(project, 's' + n, 1);
}
for (let i = 0; i < 4; i++) run(['L-004'], 2);
assert.match(run(['L-001', 'L-004'], 2), /L-001 trial 1\/3/);
assert.equal(L.settle(project, 's5', 1).includes('trial 1/3'), true, 'a settled run is never counted twice');
assert.equal(L.load(project).rows.find(r => r.id === 'L-001').deltas.length, 1);
run(['L-001'], 2);
const third = run(['L-001'], 3);
assert.match(third, /L-001 switched off by the kit/);
assert.match(third, /L-002 starts its trial/);
assert.equal(state('L-001'), 'off');
assert.equal(state('L-002'), 'trial');
assert.match(third, /\| rounds \| 3 \| 2 \|/);
assert.match(third, /Furthest behind: rounds 3 against 2 \(\+50%\)/, 'the number furthest behind is named');

// Retirement: L-004 has been used in every run, with no earlier runs without it, so no evidence either way;
// add runs without it that were faster, then one with it, and it becomes a candidate.
for (let i = 0; i < 3; i++) run([], 2, 5);
for (let i = 0; i < 3; i++) run(['L-004'], 2, 12);
assert.match(run(['L-004'], 2, 12), /Retire L-004\?/);
assert.match(run([], 1), /Improved against earlier runs: .*rounds 1 \(earlier 2\)/, 'a lower number is listed as improved');
console.log('lessons.test.cjs: PASS');

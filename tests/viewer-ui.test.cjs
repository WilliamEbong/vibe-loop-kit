'use strict'
// Deterministic checks for the viewer model (viewer/app.js) against recorded fixtures.
// Run: node tests/viewer-ui.test.cjs
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const { blamed, plain, plainStop, plainSetup, nodeWord, agentName, atRest, shortTitle, model, layoutMode, ambitionRail, teamRail, teamChanges, sessionView, orbitOf, satAt, ORBIT_TURN, TYPE, layoutGraph, routeEdge, termEdge, pathAt, pathLength, createSim, grab, dragTo, letGo, sendHome, step, settled } = require('../viewer/app.js')

const kit = path.join(__dirname, '..')
const read = rel => fs.readFileSync(path.join(kit, rel), 'utf8').replace(/^\uFEFF/, '').split(/\r?\n/).filter(Boolean).map(l => JSON.parse(l))
const fixture = name => read(`tests/fixtures/${name}/events.jsonl`)
const edges = M => M.edges.map(([a, b, k]) => `${a}>${b}:${k}`)
const base = { kind: 'proposal', revision: 1, task: 'T', text: '1. One.', graph: 'standard', workOrder: 'parallel', allowSpecialist: false, reason: 'r', builder: 'b', tester: 't', reviewer: 'v' }
let passed = 0
const test = (name, fn) => { fn(); passed++; console.log('PASS ' + name) }

test('revision awaiting approval shows origin, default changes and the per-revision diff', () => {
  const M = model(fixture('a-proposal-rev2'))
  assert.equal(M.state, 'Awaiting approval')
  assert.equal(M.revision, 2)
  assert.deepEqual([M.origin.kind, M.origin.id], ['customised', 'standard-parallel'])
  assert.ok(M.origin.changes.includes('Work order: parallel → test-first'))
  assert.ok(M.revisionChanges.includes('work order') && M.revisionChanges.includes('graph'))
  assert.equal(M.duties[0].owner, 'builder')
  assert.equal(M.status.investigator, 'planned', 'before a run, roles are planned, not idle processes')
})

test('Codex 14: a task-only change is reported as a change', () => {
  const M = model([base, { ...base, revision: 2, task: 'T2' }])
  assert.deepEqual(M.revisionChanges, ['task'])
})

test('Codex 10: test-first with a specialist never draws Specialist to Tester', () => {
  const M = model([{ ...base, graph: 'investigate-first', workOrder: 'test-first', allowSpecialist: true }])
  assert.ok(!edges(M).some(e => e.startsWith('specialist>tester')))
  assert.ok(edges(M).includes('tester>builder:plan'))
  assert.ok(edges(M).includes('investigator>specialist:optional'))
})

test('Codex 10: the builder waits, not idles, while a test-first tester works', () => {
  const p = { ...base, graph: 'standard', workOrder: 'test-first' }
  const M = model([p, { kind: 'approved', revision: 1 }, { kind: 'start' }, { kind: 'route', ...p, revision: 1 }, { kind: 'handoff', from: 'planner', to: 'tester', text: 'x' }, { kind: 'working', role: 'tester', text: 'x' }])
  assert.equal(M.status.builder, 'waiting')
  assert.equal(M.waitText.builder, 'Waiting on Tester')
})

test('mid-execution: working, waiting event, finished, idle, live and moved handoffs', () => {
  const M = model(fixture('b-mid-execution'))
  assert.equal(M.status.specialist, 'working')
  assert.equal(M.status.builder, 'waiting')
  assert.equal(M.waitText.builder, 'Waiting for the specialist finding.')
  assert.equal(M.status.tester, 'done')
  assert.equal(M.status.reviewer, 'idle')
  assert.equal(M.edgeState['investigator>specialist'].state, 'live')
  assert.equal(M.edgeState['planner>investigator'].state, 'moved')
  assert.ok(!edges(M).includes('investigator>builder:optional'), 'the path not taken is not drawn once the specialist was consulted')
})

test('dense run: every timed event is placed, and only real handoffs become moved edges', () => {
  const ev = fixture('c-dense'), M = model(ev)
  assert.ok(ev.length >= 40)
  assert.equal(M.timed.length, ev.filter(e => e.utc && ['handoff', 'working', 'done', 'waiting'].includes(e.kind)).length)
  for (const k of Object.keys(M.edgeState)) { const [a, b] = k.split('>'); assert.ok(ev.some(e => e.kind === 'handoff' && e.from === a && e.to === b), k) }
})

test('STOP: failed check is marked failed, nothing stays working, outcome carries the evidence text', () => {
  const M = model(fixture('d-stop'))
  assert.equal(M.state, 'STOP')
  assert.equal(M.status.checks, 'failed')
  assert.ok(!Object.values(M.status).includes('working'))
  assert.match(M.outcome.text, /evidence/i)
})

test('marks come only from records: one output per result, handoff sent or proposal', () => {
  const ev = fixture('b-mid-execution'), M = model(ev)
  const expected = ev.filter(e => e.kind === 'done' || e.kind === 'handoff' || e.kind === 'proposal').length
  assert.equal(M.records.filter(r => r.output).length, expected)
})

test('real acceptance run (host): customised default, executed revision, PASS', () => {
  const M = model(fixture('acceptance'))
  assert.equal(M.state, 'PASS')
  assert.equal(M.revision, 2)
  assert.equal(M.origin.kind, 'customised')
  assert.ok(edges(M).includes('builder>tester:plan') && edges(M).includes('investigator>tester:plan'))
})

test('older proposals without origin fall back to the reason prefix, else scratch', () => {
  assert.deepEqual(model([{ ...base, reason: 'Starting default: macro-vintage-replay. x' }]).origin.id, 'macro-vintage-replay')
  assert.equal(model([base]).origin.kind, 'scratch')
})


test('Codex final 1: the approval shows the numbered criteria and the rationale at rest', () => {
  const M = model(fixture('a-proposal-rev2'))
  assert.equal(M.criteria.filter(l => /^\d+\./.test(l)).length, 3)
  assert.match(M.criteria[0], /^1\. /)
  assert.match(M.reason, /Trace it first/)
})

test('Codex final 8: proposed tools keep a proposed-only label; follow-ups are kept', () => {
  const M = model([{ ...base, proposedTools: [{ name: 'python-testing', owner: 'tester' }], followUps: [{ next: 'macro-vintage-replay', when: 'the signal survives' }] }])
  assert.deepEqual(M.proposedTools, [{ name: 'python-testing', owner: 'tester' }])
  assert.equal(M.followUps[0].next, 'macro-vintage-replay')
})

test('Codex final 10: one layout decision for every width from 360 to 1440', () => {
  for (const w of [360, 390, 760, 761, 900, 1024, 1200]) assert.equal(layoutMode(w, 6), 'stack', 'stacked at ' + w)
  for (const w of [1280, 1366, 1440]) assert.equal(layoutMode(w, 6), 'wide', 'wide at ' + w)
  assert.equal(layoutMode(1024, 3), 'wide')
})

test('Codex final 11: every working interval is drawn, and bars (role type hues) reach 3:1 on black', () => {
  const ev = fixture('c-dense'), M = model(ev)
  assert.equal(M.intervals.length, ev.filter(e => e.kind === 'working').length)
  const lum = h => { const c = [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255).map(x => x <= .03928 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4); return .2126 * c[0] + .7152 * c[1] + .0722 * c[2] }
  for (const [r, { hue: h }] of Object.entries(TYPE)) assert.ok((lum(h) + .05) / .05 >= 3, r + ' ' + h)
})

test('Codex final 7: an interrupted run shows who stopped, nobody waits, no open bars', () => {
  const ev = fixture('b-mid-execution').concat([{ kind: 'end', status: 'STOP', text: 'Runner exited before recording its final status.' }])
  const M = model(ev)
  assert.equal(M.status.specialist, 'stopped')
  assert.ok(!M.waitText.builder)
  assert.ok(M.intervals.every(i => !i.open))
})

test('Codex final 7: a wait ends when the awaited role finishes', () => {
  const p = { ...base, workOrder: 'test-first' }
  const M = model([p, { kind: 'approved', revision: 1 }, { kind: 'start' }, { kind: 'route', ...p, revision: 1 }, { kind: 'waiting', role: 'builder', text: 'Waiting for independent tests.' }, { kind: 'working', role: 'tester', text: 'x' }, { kind: 'done', role: 'tester', text: 'ok' }])
  assert.ok(!M.waitText.builder, 'builder no longer says it awaits tests')
  assert.notEqual(M.status.builder, 'waiting')
})

test('Codex recheck 7: a blocked build ending in STOP shows nobody finished or waiting', () => {
  const p = { ...base, workOrder: 'build-first' }
  const M = model([p, { kind: 'approved', revision: 1 }, { kind: 'start' }, { kind: 'route', ...p, revision: 1 },
    { kind: 'handoff', from: 'planner', to: 'builder', text: 'b' }, { kind: 'working', role: 'builder', text: 'b' },
    { kind: 'waiting', role: 'tester', text: 'Waits for the production changes.' },
    { kind: 'done', role: 'tester', status: 'STOP', text: 'Did not start because the run stopped.' },
    { kind: 'done', role: 'builder', status: 'STOP', text: 'Stopped before finishing.' },
    { kind: 'end', status: 'STOP', text: 'STOP. builder needs a decision. BLOCKED: builder missing evidence or assignment' }])
  assert.equal(M.status.builder, 'stopped')
  assert.equal(M.status.tester, 'stopped')
  assert.ok(!M.waitText.tester)
  assert.equal(M.records.filter(r => r.kind === 'result').length, 0, 'a stopped role has no result')
})

test('Codex recheck 11: a re-render keeps focus inside an open detail (guard; behaviour checked in Playwright)', () => {
  const src = fs.readFileSync(path.join(kit, 'viewer/app.js'), 'utf8')
  assert.match(src, /closest\('#detail'\)/, 'render remembers focus inside the detail')
  assert.match(src, /querySelector\('#detail ' \+ inDetail\)/, 'and restores it after drawing')
})

const ran = (extra) => { const p = { ...base }; return [p, { kind: 'approved', revision: 1 }, { kind: 'start' }, { kind: 'route', ...p, revision: 1 }, ...extra] }

test('A8: notes say where they were filed, and refused notes say they were not', () => {
  const M = model(ran([{ kind: 'note', scope: 'global', id: 'G-004', state: 'proposed', text: 'Prefer test-first for parsers.' }, { kind: 'note', scope: 'project', id: '', state: 'refused', text: 'Memory full for observed.' }]))
  assert.deepEqual(M.notes.map(n => n.title), ['Note filed: G-004 (global notes, proposed)', 'Note not filed'])
})

test('A9: a role shows the model its process ran with; no subagent nodes', () => {
  const M = model(ran([{ kind: 'working', role: 'investigator', model: 'Sonnet', process: 'worker', text: 'x' }]))
  assert.equal(M.models.investigator, 'Sonnet')
  assert.ok(M.roles.every(r => ['planner', 'investigator', 'specialist', 'builder', 'tester', 'checks', 'reviewer', 'codex-review'].includes(r)))
})

test('A9: Codex review is its own reviewer; skipped stays skipped, findings are counted', () => {
  const before = model([base])
  assert.equal(before.status['codex-review'], 'planned')
  const skipped = model(ran([{ kind: 'working', role: 'codex-review', process: 'review' }, { kind: 'done', role: 'codex-review', status: 'skipped', text: 'codex CLI not found' }, { kind: 'end', status: 'PASS', text: 'PASS.' }]))
  assert.equal(skipped.status['codex-review'], 'skipped')
  assert.equal(skipped.stopText['codex-review'], 'Skipped: codex CLI not found')
  assert.equal(skipped.records.filter(r => r.role === 'codex-review' && r.output).length, 0, 'a skipped review produced nothing')
  const found = model(ran([{ kind: 'working', role: 'codex-review' }, { kind: 'done', role: 'codex-review', status: 'findings', text: '2 findings in src/a.js' }, { kind: 'handoff', from: 'codex-review', to: 'builder', text: 'Fix 2 findings' }]))
  assert.equal(found.status['codex-review'], 'done')
  assert.equal(found.stopText['codex-review'], 'Findings: 2')
  assert.ok(found.edges.some(([a, b]) => a === 'codex-review' && b === 'builder'))
})

const real = n => fixture('self-improve-' + n)
test('real runner output R7-R9: notes, models, Codex review pass, findings then pass, skipped', () => {
  // case 1 was re-recorded without notes; notes are checked on case 3
  const one = model(real('1-codex-pass'))
  assert.equal(one.status.planner, 'done', 'a recorded route means the plan was made')
  assert.deepEqual(model(real('3-codex-pass')).notes.map(n => n.title), ['Note filed: G-001 (global notes, proposed)', 'Note filed: L-001 (project notes, proposed)'])
  const two = real('2-codex-revise'), M2 = model(two)
  assert.ok(two.some(e => e.role === 'codex-review' && e.status === 'findings'))
  assert.equal(M2.status['codex-review'], 'done')
  const three = model(real('3-codex-pass'))
  assert.equal(three.status['codex-review'], 'skipped')
  assert.match(three.stopText['codex-review'], /^Skipped: /)
  const four = model(real('4-claude-pass'))
  assert.equal(four.models.investigator, 'sonnet')
})

// ---- linework ----
const appSrc = fs.readFileSync(path.join(kit, 'viewer/app.js'), 'utf8'), css = fs.readFileSync(path.join(kit, 'viewer/style.css'), 'utf8')
test('linework 1: markers use userSpaceOnUse and there is no midpoint chevron', () => {
  const markers = appSrc.match(/el\('marker', \{[^}]*\}/g) || []
  assert.ok(markers.length > 0 && markers.every(m => m.includes("markerUnits: 'userSpaceOnUse'")))
  assert.ok(!/class: 'mid'/.test(appSrc))
})
test('linework 2: the hub radius does not depend on output count', () => {
  const L = layoutGraph(model(fixture('c-dense')), 1045, false)
  assert.equal(typeof L.R, 'number')
  assert.ok(!/Math\.sqrt\(outputs/.test(appSrc))
})
test('linework 5: every edge state has its own form, not just its own colour', () => {
  const dash = st => (new RegExp('\.edge\.' + st + ' \.line\{[^}]*stroke-dasharray:([^;}]+)').exec(css) || [, 'none'])[1]
  const tapered = st => st === 'moved' ? '1.3>0.45' : st === 'live' ? '1>0.4+light' : 'line'
  const sig = ['plan', 'optional', 'revise', 'moved', 'live'].map(st => dash(st) + '|' + tapered(st))
  assert.equal(new Set(sig).size, sig.length, sig.join(' '))
  assert.match(appSrc, /taper\(S, state === 'live' \? 1 : 1\.3, state === 'live' \? \.4 : \.45\)/)
})
test('linework 6: every hub state differs in shape, not only in colour', () => {
  const rule = st => css.split(/\r?\n/).filter(l => l.includes('.hub.' + st + ' .disc')).map(l => l.slice(l.indexOf('{'))).join('')
  const mark = st => appSrc.split(/\r?\n/).filter(l => l.includes("s === '" + st + "'")).map(l => [...l.matchAll(/class: '(\w+)'/g)].map(m => m[1]).join('+')).join('+')
  const shape = st => { const r = rule(st); return [/fill:var/.test(r) ? 'filled' : 'hollow', (/stroke-dasharray:([^;]+)/.exec(r) || [, 'solid'])[1], mark(st)].join('|') }
  const states = ['planned', 'idle', 'notrun', 'waiting', 'working', 'done', 'stopped', 'failed'], sig = states.map(shape)
  assert.equal(new Set(sig).size, states.length, states.map((s, i) => s + '=' + sig[i]).join(' '))
})

// ---- linework v2. Node has no layout engine, so text is
// estimated: name 14 px bold about 8 px per character, status about 6.3, line height 16. ----
const sampleEdge = (S, stepPx = 2) => { const n = Math.max(2, Math.ceil(pathLength(S) / stepPx)); return Array.from({ length: n + 1 }, (_, i) => pathAt(S, i / n)) }
// plain window: the label is the plain agent name and one status word (the viewer's own functions)
const roleName = r => agentName(null, r)
const roleWord = (M, r) => nodeWord(M, r)
function marks(M, L) {
  const boxes = [], outs = r => M.records.filter(x => x.role === r && x.output).length, R = L.R
  for (const r of M.roles) {
    const p = L.pos[r], n = outs(r), rows = Math.ceil(n / 6), oW = Math.min(n, 6) * 8 - 3, lw = L.labelWidth(r), side = L.side(r)
    // the symbol's extent: a gate is a 5 px bar, a triangle reaches 1.25 r up, the rest about 1.2 r
    const q = L.rad(r), gate = TYPE[r] && TYPE[r].sym === 'gate', hx = gate ? 2.5 : q * 1.2, up = gate ? q + 2 : q * 1.25
    boxes.push({ owner: r, kind: 'disc', x0: p.x - hx - 3, x1: p.x + hx + 3, y0: p.y - up - 3, y1: p.y + L.below(r) + 3 })
    // v4: name and status only (model and outputs moved to the reveal)
    const lines = [8 * roleName(r).length, 6.3 * roleWord(M, r).length]
    let y = side === 'below' ? p.y + L.below(r) + 8 : p.y - 10
    for (const w of lines) {
      const k = Math.max(1, Math.ceil(w / lw)), ww = Math.min(w, lw), x0 = side === 'below' ? p.x - ww / 2 : side === 'right' ? p.x + L.gap(r) : p.x - L.gap(r) - ww
      boxes.push({ owner: r, kind: 'label', x0, x1: x0 + ww, y0: y, y1: y + 16 * k }); y += 16 * k
    }
  }
  return boxes
}
const V2 = ['c-dense', 'e-review-notes', 'a-proposal-rev2', 'b-mid-execution', 'd-stop', 'f-real-pass-skips', 'g-owner-review/sent-back', 'g-owner-review', 'i-live-codex', 'j-team', 'team-learn-test', 'team-large', 'team-plan']
test('linework v2 1 (text may sit over a line): no edge passes through a role; no marks touch; no edges run together', () => {
  for (const fx of V2) for (const W of [1005, 944, 358]) {
    const M = model(fixture(fx)), L = layoutGraph(M, W, W < 600), boxes = marks(M, L), R = L.R
    const edges = M.edges.map(e => ({ key: e[0] + '>' + e[1], ends: [e[0], e[1]], pts: sampleEdge(routeEdge(L, e)) }))
    edges.push({ key: 'start>planner', ends: ['planner'], pts: sampleEdge(termEdge(L, 'start')) }, { key: L.last + '>end', ends: [L.last], pts: sampleEdge(termEdge(L, 'end')) })
    for (const E of edges) for (const q of E.pts.slice(1, -1)) for (const B of boxes) {
      if (B.kind !== 'disc' || E.ends.includes(B.owner)) continue   // labels carry a black keyline, so a line may pass under them
      assert.ok(!(q.x > B.x0 && q.x < B.x1 && q.y > B.y0 && q.y < B.y1), `${fx} @${W}: ${E.key} passes through ${B.owner}'s ${B.kind}`)
    }
    for (let i = 0; i < boxes.length; i++) for (let j = i + 1; j < boxes.length; j++) {
      const A = boxes[i], B = boxes[j]; if (A.owner === B.owner) continue
      assert.ok(!(A.x0 < B.x1 && B.x0 < A.x1 && A.y0 < B.y1 && B.y0 < A.y1), `${fx} @${W}: ${A.owner} ${A.kind} touches ${B.owner} ${B.kind}`)
    }
    for (let i = 0; i < edges.length; i++) for (let j = i + 1; j < edges.length; j++) {
      const A = edges[i], B = edges[j], shared = A.ends.filter(x => B.ends.includes(x)).map(x => L.pos[x])
      let run = 0, worst = 0
      // running along = close (under 3 px) and heading the same way (within 30 degrees); a crossing at an angle is test 6's
      const dir = (P, i) => { const p = P[Math.max(0, i - 1)], q = P[Math.min(P.length - 1, i + 1)], l = Math.hypot(q.x - p.x, q.y - p.y) || 1; return [(q.x - p.x) / l, (q.y - p.y) / l] }
      A.pts.forEach((p, i) => { const near = shared.some(c => Math.hypot(p.x - c.x, p.y - c.y) < R + 40), u = dir(A.pts, i); const close = !near && B.pts.some((c, j) => { if (!(Math.abs(c.x - p.x) < 3 && Math.abs(c.y - p.y) < 3)) return false; const v = dir(B.pts, j); return Math.abs(u[0] * v[0] + u[1] * v[1]) > .866 }); run = close ? run + 2 : 0; worst = Math.max(worst, run) })
      assert.ok(worst < 8, `${fx} @${W}: ${A.key} runs along ${B.key} for ${worst} px`)
    }
  }
})
test('linework v2 3: with no drag the physics leaves every role exactly at home', () => {
  const M = model(fixture('c-dense')), L = layoutGraph(M, 1005, false), idx = Object.fromEntries(M.roles.map((r, i) => [r, i]))
  const sim = createSim(M.roles.map(r => L.pos[r]), M.edges.filter(e => e[2] !== 'revise').map(([a, b]) => [idx[a], idx[b]]))
  for (let k = 0; k < 60; k++) step(sim, 1 / 60)
  assert.ok(settled(sim))
  for (const r of M.roles) { const d = sim.N[idx[r]]; assert.ok(Math.abs(d.x - L.pos[r].x) < .01 && Math.abs(d.y - L.pos[r].y) < .01, r) }
})
test('linework v3 5 / v4: the line token is at least 3:1 on black', () => {
  const lum = h => { const c = [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255).map(x => x <= .03928 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4); return .2126 * c[0] + .7152 * c[1] + .0722 * c[2] }
  for (const t of ['line']) { const h = new RegExp('--' + t + ':(#[0-9a-f]{6})').exec(css)[1]; assert.ok((lum(h) + .05) / .05 >= 3, t + ' ' + h) }
})

// ---- linework v3 ----
test('linework v3 6: no two edges cross on any fixture (Node routes, sampled every 3 px)', () => {
  const X = (a, b, c, d) => { const den = (b.x - a.x) * (d.y - c.y) - (b.y - a.y) * (d.x - c.x); if (!den) return null; const t = ((c.x - a.x) * (d.y - c.y) - (c.y - a.y) * (d.x - c.x)) / den, u = ((c.x - a.x) * (b.y - a.y) - (c.y - a.y) * (b.x - a.x)) / den; return t >= 0 && t <= 1 && u >= 0 && u <= 1 ? { x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y) } : null }
  for (const fx of V2) for (const W of [1005, 944, 358]) {
    const M = model(fixture(fx)), L = layoutGraph(M, W, W < 600), at = r => r === 'start' ? L.T.start : r === 'end' ? L.T.end : L.pos[r]
    const P = M.edges.map(e => ({ key: e[0] + '>' + e[1], ends: [e[0], e[1]], pts: sampleEdge(routeEdge(L, e), 3) }))
    P.push({ key: 'start>planner', ends: ['start', 'planner'], pts: sampleEdge(termEdge(L, 'start'), 3) }, { key: L.last + '>end', ends: [L.last, 'end'], pts: sampleEdge(termEdge(L, 'end'), 3) })
    const found = []
    for (let i = 0; i < P.length; i++) for (let j = i + 1; j < P.length; j++) {
      const A = P[i], B = P[j], shared = A.ends.filter(x => B.ends.includes(x)).map(at)
      for (let a = 1; a < A.pts.length; a++) for (let b = 1; b < B.pts.length; b++) {
        const q = X(A.pts[a - 1], A.pts[a], B.pts[b - 1], B.pts[b]); if (!q || shared.some(c => Math.hypot(q.x - c.x, q.y - c.y) < 34)) continue
        if (!found.some(f => Math.hypot(f.x - q.x, f.y - q.y) < 8)) found.push({ x: q.x, y: q.y, pair: A.key + ' x ' + B.key })
      }
    }
    // two skips whose spans interleave take opposite sides, so none cross (the pass run and the live run have them)
    assert.equal(found.map(f => f.pair).join(', '), '', `${fx} @${W}`)
  }
})
test('linework v3 7: every role type has its own symbol and radius; only the two judges share the octagon', () => {
  const sig = Object.entries(TYPE).map(([r, t]) => t.sym + '/' + t.r)
  assert.equal(new Set(sig).size, sig.length)
  const syms = Object.values(TYPE).map(t => t.sym), shared = syms.filter((x, i) => syms.indexOf(x) !== i)
  assert.deepEqual(shared, ['oct']); assert.equal(TYPE.reviewer.r, 8); assert.equal(TYPE['codex-review'].r, 6.5)
})
test('linework v3 8 / v4 4: no role hue is within delta E 10 of the line colour, and every hue is 3:1 on black', () => {
  const lab = h => {
    const [r, g, b] = [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255).map(x => x <= .04045 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4)
    const f = t => t > 216 / 24389 ? Math.cbrt(t) : (24389 / 27 * t + 16) / 116
    const X = f((.4124 * r + .3576 * g + .1805 * b) / .95047), Y = f(.2126 * r + .7152 * g + .0722 * b), Z = f((.0193 * r + .1192 * g + .9505 * b) / 1.08883)
    return [116 * Y - 16, 500 * (X - Y), 200 * (Y - Z)]
  }
  const lines = ['line'].map(t => new RegExp('--' + t + ':(#[0-9a-f]{6})').exec(css)[1])
  for (const [r, { hue }] of Object.entries(TYPE)) for (const l of lines) { const a = lab(hue), b = lab(l); assert.ok(Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]) >= 10, r + ' vs ' + l) }
  for (const [r, { hue }] of Object.entries(TYPE)) assert.ok(contrast(hue) >= 3, r + ' ' + hue)
})

// ---- v4 polish ----
function contrast(h) { const c = [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255).map(x => x <= .03928 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4); return (.2126 * c[0] + .7152 * c[1] + .0722 * c[2] + .05) / .05 }
test('v4 1: no blur filter: no feGaussianBlur and no filter attribute (glow is radial-gradient light only)', () => {
  assert.ok(!/feGaussianBlur/.test(appSrc))
  assert.ok(!/filter['"]?\s*[:,]\s*['"`]?url\(#glow/.test(appSrc) && !/'filter'/.test(appSrc) && !/\bfilter: /.test(appSrc))
  assert.ok(!/glow-(past|now)/.test(appSrc + css))
})
test('v4 2: forward edges carry no marker-end; only a planned return gets the open head', () => {
  const lines = appSrc.split(/\r?\n/).filter(l => l.includes("'marker-end':"))
  assert.equal(lines.length, 1); assert.match(lines[0], /back && !solid \? \{ class: 'line', 'marker-end': 'url\(#h-plan\)' \}/)
  assert.ok(!/head\('h-(moved|live)'/.test(appSrc))
})
test('v5.1 4: halo by state: working .34 (breathing), finished .09, waiting .14, nothing else glows', () => {
  assert.match(appSrc, /const glow = s === 'working' \? \.34 : s === 'done' \? \.09 : s === 'waiting' \? \.14 : 0/)
  assert.match(appSrc, /const halo = glow \? el\('circle'/)
  assert.match(appSrc, /if \(halo && s === 'working'\) breathers\.push/)
  assert.equal(appSrc.split("class: 'halo'").length, 2)
  assert.match(css, /\.hub\.planned \.disc\{[^}]*stroke-opacity:\.55/)
})
test('v5.1 1-3: returns carry a mid-arc chevron; edge words live in their own layer above the lines; the gate is 7 px with a faint fill', () => {
  assert.match(appSrc, /const chev = back \? el\('path', \{ class: 'chev ' \+ state \}, g\) : null/)
  assert.match(appSrc, /\}, gWord, text\) : null/)
  assert.match(css, /\.edge-word\{[^}]*paint-order:stroke;stroke:#000;stroke-width:5px/)
  assert.match(appSrc, /M-3\.5,\$\{-q - 2\}h7v/)
  // timeline (v4 section 6): a plain finish draws no end cap; only a waiting event gets the hollow square
  assert.match(appSrc, /else if \(e\.kind === 'waiting'\) el\('rect'/)
  assert.match(css, /\.origin b\{font-weight:400\}/)
  const i = css.indexOf('.hub.t-gate .disc{fill:var(--c);fill-opacity:.2}'); assert.ok(i > css.indexOf('.hub.stopped .disc'), 'gate fill after the state rules')
})
test('v4 5: the type family is Segoe UI, never Helvetica or Arial', () => {
  assert.match(css, /font-family:"Segoe UI Variable Text","Segoe UI",system-ui,sans-serif/)
  assert.ok(!/Helvetica|Arial/.test(css))
})
test('v4 6: no text under 10.5 px, and text colours are 4.5:1 on black', () => {
  const sizes = [...css.matchAll(/font-size:([\d.]+)px/g)].map(m => +m[1])
  assert.ok(sizes.length && sizes.every(x => x >= 10.5), sizes.join(' '))
  for (const h of ['#b4c2d4', '#7f8fa6', '#8fa6c8', '#a9b8cc', '#c9d5e3', '#e3eaf3']) assert.ok(contrast(h) >= 4.5, h)
  for (const h of ['#b4c2d4', '#7f8fa6', '#a9b8cc', '#c9d5e3']) assert.ok(css.includes(h), 'uses ' + h)
})

// ---- the owner's narrow-view notes: centre axis, no hard bends, pins ----
test('Narrow view 2: no edge has a corner (bend radius at least 10 px: at most 17.2 degrees per 3 px step)', () => {
  for (const fx of V2) for (const W of [1005, 944, 358]) {
    const M = model(fixture(fx)), L = layoutGraph(M, W, W < 600)
    // at the layout, and with Builder dropped 60 px right and 50 px down (a pinned role keeps smooth lines too)
    const moved = { ...L.pos, builder: { x: L.pos.builder.x + 60, y: L.pos.builder.y + 50 } }
    for (const S of M.edges.map(e => routeEdge(L, e)).concat(M.edges.map(e => routeEdge(L, e, moved)), [termEdge(L, 'start'), termEdge(L, 'end')])) {
      const P = sampleEdge(S, 3); let worst = 0
      for (let i = 2; i < P.length - 1; i++) { let d = Math.abs(Math.atan2(P[i].y - P[i - 1].y, P[i].x - P[i - 1].x) - Math.atan2(P[i - 1].y - P[i - 2].y, P[i - 1].x - P[i - 2].x)); if (d > Math.PI) d = 2 * Math.PI - d; worst = Math.max(worst, d * 180 / Math.PI) }
      assert.ok(worst <= 17.2, `${fx} @${W}: ${worst.toFixed(1)} deg`)
    }
  }
})
test('Narrow view 4: a dropped role stays where it is dropped; sending it home returns it to the layout', () => {
  const M = model(fixture('c-dense')), L = layoutGraph(M, 1005, false), idx = Object.fromEntries(M.roles.map((r, i) => [r, i]))
  const sim = createSim(M.roles.map(r => L.pos[r]), M.edges.filter(e => e[2] !== 'revise').map(([a, b]) => [idx[a], idx[b]])), b = idx.builder, H = L.pos.builder
  grab(sim, b); dragTo(sim, H.x + 140, H.y + 90)
  for (let k = 0; k < 90; k++) step(sim, 1 / 60)
  letGo(sim); for (let k = 0; k < 240; k++) step(sim, 1 / 60)
  assert.ok(settled(sim)); assert.ok(Math.abs(sim.N[b].x - H.x - 140) < .5 && Math.abs(sim.N[b].y - H.y - 90) < .5, 'stays where dropped')
  for (const r of M.roles) if (r !== 'builder') assert.ok(Math.hypot(sim.N[idx[r]].x - L.pos[r].x, sim.N[idx[r]].y - L.pos[r].y) < .5, r + ' back at its own place')
  sendHome(sim, b, H.x, H.y); for (let k = 0; k < 240; k++) step(sim, 1 / 60)
  assert.ok(settled(sim) && Math.abs(sim.N[b].x - H.x) < .5 && Math.abs(sim.N[b].y - H.y) < .5, 'released')
})

// ---- v5 line grammar: straight on one row, one S across rows, one arc going back ----
function grammar(M, L, at = L.pos) {
  const bad = [], st = L.stacked, col = L.depth, row = L.row
  const cross = (p, q, r) => (q.x - p.x) * (r.y - q.y) - (q.y - p.y) * (r.x - q.x)
  const pts = (e, n) => { const S = routeEdge(L, e, at); return Array.from({ length: n + 1 }, (_, i) => pathAt(S, i / n)) }
  for (const e of M.edges) {
    const P = pts(e, 80), key = e[0] + '>' + e[1], fwd = col[e[0]] < col[e[1]] && !L.skipSide[key]
    const turns = []; for (let i = 1; i < 80; i++) { const c = cross(P[i - 1], P[i], P[i + 1]); if (Math.abs(c) > 1e-3) turns.push(Math.sign(c)) }
    let flips = 0; for (let i = 1; i < turns.length; i++) if (turns[i] !== turns[i - 1]) flips++
    const off = st ? Math.abs(P[80].x - P[0].x) : Math.abs(P[80].y - P[0].y)
    if (fwd && off < 1 && turns.length) bad.push(key + ': same row but not straight')
    if (fwd && off >= 1 && flips !== 1) bad.push(key + ': S with ' + flips + ' inflections')
    if (fwd && off >= 1) { const a0 = Math.atan2(P[1].y - P[0].y, P[1].x - P[0].x), a1 = Math.atan2(P[80].y - P[79].y, P[80].x - P[79].x), ax = st ? Math.PI / 2 : 0; if (Math.abs(a0 - ax) > .12 || Math.abs(a1 - ax) > .12) bad.push(key + ': not tangent to the flow axis') }
    if (!fwd) {
      if (flips) bad.push(key + ': arc has an inflection')
      const bow = L.skipSide[key] || L.lowBack[key], back = col[e[0]] >= col[e[1]] && !L.lowBack[key] || (L.skipSide[key] && L.skipSide[key].side < 0), side = st ? (back ? P.every(p => p.x <= Math.max(P[0].x, P[80].x) + .5) : P.every(p => p.x >= Math.min(P[0].x, P[80].x) - .5)) : (back ? P.every(p => p.y <= Math.max(P[0].y, P[80].y) + .5) : P.every(p => p.y >= Math.min(P[0].y, P[80].y) - .5))
      if (!side) bad.push(key + ': arc crosses to the wrong side')
      const p0 = P[0], p1 = pathAt(routeEdge(L, e, at), .01), q0 = pathAt(routeEdge(L, e, at), .99), q1 = P[80]
      const perp = st ? Math.abs(p1.y - p0.y) < Math.abs(p1.x - p0.x) && Math.abs(q1.y - q0.y) < Math.abs(q1.x - q0.x) : Math.abs(p1.x - p0.x) < Math.abs(p1.y - p0.y) && Math.abs(q1.x - q0.x) < Math.abs(q1.y - q0.y)
      if (!perp && !bow) bad.push(key + ': arc ends not perpendicular to the flow')
    }
  }
  // fork and merge legs mirror about the spine
  const mirror = (x, y, c) => { const X = pts(x, 20), Y = pts(y, 20); return Math.max(...X.map((p, i) => st ? Math.hypot(p.x - (2 * c.x - Y[i].x), p.y - Y[i].y) : Math.hypot(p.x - Y[i].x, p.y - (2 * c.y - Y[i].y)))) }
  for (const a of M.roles) { const out = M.edges.filter(e => e[0] === a && col[e[1]] === col[a] + 1); for (const x of out) for (const y of out) if (x !== y && row[x[1]] === -row[y[1]] && row[x[1]] < 0 && mirror(x, y, at[a]) > 1.5) bad.push(x.join('>') + ' / ' + y.join('>') + ': fork not mirrored') }
  for (const b of M.roles) { const ins = M.edges.filter(e => e[1] === b && col[e[0]] === col[b] - 1); for (const x of ins) for (const y of ins) if (x !== y && row[x[0]] === -row[y[0]] && row[x[0]] < 0 && mirror(x, y, at[b]) > 1.5) bad.push(x.join('>') + ' / ' + y.join('>') + ': merge not mirrored') }
  // peers share x (y when stacked) and two peers mirror about the spine
  for (const d in L.cols) { const list = L.cols[d]; if (new Set(list.map(r => Math.round(st ? L.pos[r].y : L.pos[r].x))).size > 1) bad.push('column ' + d + ' not aligned')
    if (list.length === 2) { const sp = st ? L.W / 2 : L.pos[M.roles.find(r => row[r] === 0) || list[0]].y, o = list.map(r => (st ? L.pos[r].x : L.pos[r].y) - sp); if (Math.abs(o[0] + o[1]) > 1) bad.push('column ' + d + ' peers not mirrored') } }
  return bad
}
test('v5 grammar: straight on one row, one S across rows (axis tangents), one arc going back (perpendicular, one side), mirrored forks and merges, aligned and mirrored peers', () => {
  for (const fx of V2) for (const W of [1005, 944, 358]) { const M = model(fixture(fx)), L = layoutGraph(M, W, W < 600); assert.deepEqual(grammar(M, L), [], fx + ' @' + W) }
})
test('v5 grammar holds for a dragged role: lines are computed from live positions', () => {
  for (const fx of V2) for (const W of [1005, 358]) {
    const M = model(fixture(fx)), L = layoutGraph(M, W, W < 600), moved = { ...L.pos, builder: { x: L.pos.builder.x + 30, y: L.pos.builder.y + 40 } }
    // only the shape rules apply to a moved role (alignment and mirroring are about the layout)
    assert.deepEqual(grammar(M, L, moved).filter(x => !/mirrored|aligned/.test(x)), [], fx + ' @' + W)
  }
})

test('No line hugs another: away from a role both touch, two lines never run within 6 px of each other, side by side, for 16 px or more', () => {
  for (const fx of V2) for (const W of [1005, 944, 358]) {
    const M = model(fixture(fx)), L = layoutGraph(M, W, W < 600), R = L.R
    const E = M.edges.map(e => ({ key: e.join('>'), ends: [e[0], e[1]], pts: sampleEdge(routeEdge(L, e), 2) }))
    const dir = (P, i) => { const p = P[Math.max(0, i - 1)], q = P[Math.min(P.length - 1, i + 1)], l = Math.hypot(q.x - p.x, q.y - p.y) || 1; return [(q.x - p.x) / l, (q.y - p.y) / l] }
    for (let i = 0; i < E.length; i++) for (let j = i + 1; j < E.length; j++) {
      const A = E[i], B = E[j], shared = A.ends.filter(x => B.ends.includes(x)).map(x => L.pos[x]); let run = 0, worst = 0
      A.pts.forEach((p, k) => { const near = shared.some(c => Math.hypot(p.x - c.x, p.y - c.y) < R + 40), u = dir(A.pts, k)
        const close = !near && B.pts.some((c, m) => Math.hypot(c.x - p.x, c.y - p.y) < 6 && (v => Math.abs(u[0] * v[0] + u[1] * v[1]) > .866)(dir(B.pts, m)))
        run = close ? run + 2 : 0; worst = Math.max(worst, run) })
      assert.ok(worst < 16, `${fx} @${W}: ${A.key} hugs ${B.key} for ${worst} px`)
    }
  }
})

test('On a narrow screen the status card comes first; the plan comes before the board only while it waits for your OK', () => {
  const order = sel => { const i = css.indexOf(sel + '{order:'); return i < 0 ? NaN : parseInt(css.slice(i + sel.length + 7), 10) }
  assert.ok(order('body.stack #card') < order('body.stack .stage') && order('body.stack .stage') < order('body.stack #more'))
  assert.ok(order('body.stack.awaiting #more') < order('body.stack.awaiting .stage'))
  assert.match(appSrc, /document\.body\.classList\.toggle\('awaiting', st\.dataset\.state === 'awaiting-approval'\)/)
})

// ---- ambition lenses (contract A10, docs/EVENT-CONTRACT.md) ----
test('A10: without ambition the rail shows nothing about it', () => {
  assert.equal(model([base]).ambition, null)
  assert.deepEqual(ambitionRail(model([base]).ambition), [])
  assert.equal(model([{ ...base, ambition: {} }]).ambition, null)
})
test('A10: with ambition the rail shows the lenses and why, the target and check, and a ladder where only rung 1 is approved', () => {
  const amb = { lenses: ['depth', 'altitude', 'bogus', 'depth'], why: 'a measurable fix', expert: 'profile first', source: 'raw traces', target: 'p95 under 200 ms', check: 'bench/p95.test.js', ladder: ['fix the hot path', 'cache the index', 'rewrite the store'], extra: 'ignored' }
  const A = model([{ ...base, ambition: amb }]).ambition, rail = ambitionRail(A), flat = rail.flatMap(s => s.items.map(i => i.b + ': ' + (i.t || '')))
  assert.deepEqual(A.lenses, ['depth', 'altitude']); assert.ok(!('extra' in A))
  assert.equal(flat[0], 'Depth, Altitude: a measurable fix')
  assert.ok(flat.includes('Hard target: p95 under 200 ms') && flat.includes('Judged by: bench/p95.test.js'))
  const ladder = rail.find(s => s.h === 'Ambition ladder').items
  assert.equal(ladder[0].b, 'This revision, what approval covers')
  for (const r of ladder.slice(1)) { assert.equal(r.b, 'Not approved: a possible next proposal'); assert.ok(r.muted); assert.ok(!/(^|[^t] )approved/i.test(r.b.replace('Not approved', ''))) }
  // no lens: the why reads as such; only present keys show
  const none = ambitionRail(model([{ ...base, ambition: { lenses: [], why: 'a one-line typo fix' } }]).ambition)
  assert.deepEqual(none, [{ h: 'Ambition', items: [{ b: 'No ambition lens', t: 'a one-line typo fix' }] }])
  // strings are capped at 300 characters
  assert.equal(model([{ ...base, ambition: { why: 'x'.repeat(400) } }]).ambition.why.length, 300)
  // the ladder never becomes graph nodes
  assert.deepEqual(model([{ ...base, ambition: amb }]).roles, model([base]).roles)
})

// ---- owner review and visible learning (contract A11) ----
test('A11: a run that passes waits for you: a You node after the last agent, waiting, reached by a moved line', () => {
  const M = model(fixture('g-owner-review/waiting'))
  assert.equal(M.state, 'Waiting for your review'); assert.equal(M.status.you, 'waiting'); assert.equal(M.waitText.you, 'Waiting for your review')
  assert.ok(M.edges.some(e => e[0] === 'codex-review' && e[1] === 'you')); assert.equal(M.edgeState['codex-review>you'].state, 'moved')
  const L = layoutGraph(M, 1005, false); assert.equal(L.depth.you, Math.max(...Object.values(L.depth))); assert.equal(L.last, 'you')
  assert.equal(TYPE.you.sym, 'capsule')   // distinct from every agent symbol
})
test('A11: sent back shows your reason and a return arc from You to the Planner that does not change the layout', () => {
  const M = model(fixture('g-owner-review/sent-back')), L = layoutGraph(M, 1005, false)
  assert.equal(M.state, 'Sent back'); assert.equal(M.status.you, 'failed'); assert.match(M.stopText.you, /^Sent back: The comparison table cuts off/)
  assert.ok(M.edges.some(e => e[0] === 'you' && e[1] === 'planner' && e[2] === 'sendback')); assert.equal(M.edgeState['you>planner'].count, 1)
  assert.equal(L.depth.planner, 0); assert.ok(L.depth.you > L.depth.planner)
  assert.deepEqual(grammar(M, L), [])
})
test('A11: after the fix the run passes again and you accept it; Planner lists the lessons it used', () => {
  const M = model(fixture('g-owner-review'))
  assert.equal(M.state, 'Accepted'); assert.equal(M.status.you, 'done'); assert.equal(M.stopText.you, 'Accepted')
  assert.deepEqual(M.lessonsUsed.map(l => l.id + ' ' + l.store), ['L-002 project', 'G-001 global'])
  assert.equal(M.ownerFix.category, 'visual layout')
})
test('A11: "Learned from this run" says where each note went, asks for your OK with an id only when needed, and lists checks and gaps', () => {
  const L = model(fixture('g-owner-review')).learned.map(x => x.b + (x.t ? ': ' + x.t : ''))
  assert.ok(L.some(x => /^Missed by the checks, the reviewer, Codex review \(visual layout\): "The comparison table/.test(x)))
  assert.ok(L.some(x => x === 'Filed in project lessons, from you: Check that wide tables fit a 1366 px laptop screen.'))   // approved: no id
  assert.ok(L.some(x => /^Proposed for global notes, from the reviewer: .*To keep it, say "approve G-005"\.$/.test(x)))   // needs the owner: id
  assert.ok(L.some(x => x === 'Proposed check: node tests/table-width.js. It runs only after you confirm it in checks.json.'))
  assert.ok(L.some(x => /^No check possible: The print layout/.test(x)))
  assert.ok(!L.some(x => /L-007/.test(x)))
})
test('A11: on a wide stacked board (1024 px) the send-back arc encloses the fork instead of cutting through it', () => {
  const X = (a, b, c, d) => { const den = (b.x - a.x) * (d.y - c.y) - (b.y - a.y) * (d.x - c.x); if (!den) return false; const t = ((c.x - a.x) * (d.y - c.y) - (c.y - a.y) * (d.x - c.x)) / den, u = ((c.x - a.x) * (b.y - a.y) - (c.y - a.y) * (b.x - a.x)) / den; return t >= 0 && t <= 1 && u >= 0 && u <= 1 }
  for (const fx of ['g-owner-review/sent-back', 'g-owner-review']) {
    const M = model(fixture(fx)), L = layoutGraph(M, 984, true), S = sampleEdge(routeEdge(L, ['you', 'planner', 'sendback']), 3), ends = [L.pos.you, L.pos.planner]
    for (const e of M.edges.filter(e => e[2] !== 'sendback')) { const P = sampleEdge(routeEdge(L, e), 3)
      for (let i = 1; i < S.length; i++) for (let j = 1; j < P.length; j++) if (X(S[i - 1], S[i], P[j - 1], P[j]) && !ends.some(c => e.includes(c === L.pos.you ? 'you' : 'planner') && Math.hypot(S[i].x - c.x, S[i].y - c.y) < 34)) assert.fail(`${fx}: you>planner crosses ${e.join('>')}`) }
  }
})
test("A11: the runner's real owner-review events (accepted session, and a session waiting on revision 2)", () => {
  const rd = f => fixture(f)
  const A = model(rd('owner-review-accepted')), B = model(rd('owner-review-waiting-rev2'))
  assert.equal(A.state, 'Accepted'); assert.equal(A.status.you, 'done'); assert.equal(A.edgeState['you>planner'].count, 1)
  assert.ok(A.learned.some(x => /^Filed in project lessons, from you/.test(x.b)) && A.learned.some(x => x.b === 'Proposed check') && A.learned.some(x => /^(Missed|Caught) by /.test(x.b)))
  assert.equal(B.state, 'Waiting for your review'); assert.deepEqual(B.lessonsUsed.map(l => l.id), ['L-001'])
  assert.ok(B.learned.some(x => x.b === 'No check possible') && B.learned.some(x => /^Filed in global notes, from you/.test(x.b)))
  for (const M of [A, B]) for (const W of [1005, 358]) assert.deepEqual(grammar(M, layoutGraph(M, W, W < 600)), [])
})
test('A10 (Codex review): a blank first rung keeps its place; rung 2 is never shown as what approval covers; ambition changes are named', () => {
  const lad = ambitionRail(model([{ ...base, ambition: { ladder: ['\uFEFF', 'Move drafts to a worker', 'Sync across devices'] } }]).ambition).find(s => s.h === 'Ambition ladder').items
  assert.deepEqual(lad[0], { b: 'This revision, what approval covers', t: 'No first rung stated' })
  assert.ok(lad.slice(1).every(r => r.b === 'Not approved: a possible next proposal'))
  assert.ok(!lad.some(r => r.b.startsWith('This revision') && /worker/.test(r.t)))
  const M = model([{ ...base, ambition: { target: 'p95 200 ms', ladder: ['a'] } }, { ...base, revision: 2, ambition: { target: 'p95 150 ms', ladder: ['a', 'b'] } }])
  assert.ok(M.revisionChanges.includes('ambition (target, ladder)'), M.revisionChanges.join('; '))
})
// ---- autonomous runs (contracts A13 and A14) ----
const lg = (entry, text) => ({ kind: 'log', entry, text, utc: '2026-11-27T10:00:00Z' })
test('A13: the mode in plain words, and a start by the assistant is never shown as your approval', () => {
  const auto = sessionView(model([{ ...base, mode: 'autonomous' }, { kind: 'approved', revision: 1, by: 'orchestrator' }, { kind: 'start' }]))
  assert.equal(auto.mode, 'Runs by itself'); assert.equal(auto.startedBy, 'Started by the assistant under your standing instruction')
  assert.ok(!/approved by you/i.test(auto.startedBy))
  const rf = sessionView(model([{ ...base, mode: 'review-first' }, { kind: 'approved', revision: 1, by: 'owner' }]))
  assert.equal(rf.mode, 'Waits for your go-ahead'); assert.equal(rf.startedBy, 'Approved by you')
  const old = sessionView(model([base, { kind: 'approved', revision: 1 }]))   // older runs: no claim either way
  assert.equal(old.mode, ''); assert.equal(old.startedBy, '')
})
test('A14: decisions made for you, newest last; a blocker shows what was finished; the session log reads as lines', () => {
  const ev = [{ ...base, mode: 'autonomous' }, { kind: 'approved', revision: 1, by: 'orchestrator' }, { kind: 'start' },
    lg('plan', 'Fix the settings title.'), lg('decision', 'Used the existing grid instead of a new layout; undo by reverting one file.'), lg('done', 'Title fits at 390 px.'),
    lg('decision', 'Skipped the print stylesheet; nothing prints.'), lg('done', 'Checks pass.'), lg('blocker', 'The deploy needs a production key that was not provided.')]
  const v = sessionView(model(ev))
  assert.deepEqual(v.decisions.map(d => d.t), ['Used the existing grid instead of a new layout; undo by reverting one file.', 'Skipped the print stylesheet; nothing prints.'])
  assert.deepEqual(v.blocked.finished, ['Title fits at 390 px.', 'Checks pass.']); assert.match(v.blocked.t, /production key/)
  assert.deepEqual(v.log.map(l => l.kind), ['Plan', 'Decision', 'Done', 'Decision', 'Done', 'Blocked'])
  assert.equal(sessionView(model([...ev, lg('resume', 'Key provided.')])).blocked, null)   // resumed: no longer blocked
})
test('A14: "Needs you" at the end lists held lines, notes that need your OK, proposed checks and a waiting review, and nothing mid-run', () => {
  const mid = [{ ...base, mode: 'autonomous' }, { kind: 'approved', revision: 1, by: 'orchestrator' }, { kind: 'start' }, lg('held', 'Publishing the page waits for you.')]
  assert.deepEqual(sessionView(model(mid)).needs, [])
  const v = sessionView(model([...mid, { kind: 'note', id: 'G-009', scope: 'global', state: 'proposed', needsOwner: true, source: 'reviewer', text: 'A note.' }, { kind: 'proposed-check', id: 'w', state: 'proposed', text: 'node w.js' }, { kind: 'end', status: 'PASS', text: 'PASS.' }]))
  const n = v.needs.map(x => x.b + ': ' + x.t)
  assert.ok(n.includes('Held for you: Publishing the page waits for you.'))
  assert.ok(n.some(x => /approve G-009/.test(x)) && n.some(x => /^Proposed check: node w\.js/.test(x)))
  const w = sessionView(model(fixture('owner-review-waiting-rev2')))
  assert.ok(w.needs.some(x => x.b === 'Your review'))
})
test('A13 (live smoke): an autonomous proposal never asks for approval; review-first still does', () => {
  assert.equal(model([{ ...base, mode: 'autonomous' }]).state, 'Ready to start')
  assert.equal(model([{ ...base, mode: 'review-first' }]).state, 'Awaiting approval')
  assert.equal(model([base]).state, 'Awaiting approval')
  assert.equal(plain(model([{ ...base, mode: 'autonomous' }])).say.length, 0, 'an autonomous plan asks nothing')
  assert.deepEqual(plain(model([{ ...base, mode: 'review-first' }])).say, ['"Go" to start, or say what to change.'])
  assert.ok(appSrc.includes("kind === 'revise' ? `If tests fail, the work goes back to the"), 'the planned return is explained in its tip, not as a word at rest')
})
// ---- lead agents, per-agent review, learned enforcement, proof (contract A15) ----
const team = [{ ...base, workOrder: 'parallel' }, { kind: 'approved', revision: 1 }, { kind: 'start' },
  { kind: 'working', role: 'builder', phase: 'plan', text: 'Plan the fix.' },
  { kind: 'working', role: 'builder-scout-1', lead: 'builder', process: 'subagent', model: 'sonnet', text: 'Find every caller of total().' },
  { kind: 'working', role: 'builder-scout-2', lead: 'builder', process: 'subagent', model: 'sonnet', text: 'Read the cart tests.' },
  { kind: 'done', role: 'builder-scout-1', lead: 'builder', process: 'subagent', text: 'Two callers.' },
  { kind: 'working', role: 'builder-review', lead: 'builder', process: 'review', text: 'Review the change.' },
  { kind: 'done', role: 'builder-review', lead: 'builder', process: 'review', status: 'findings', text: 'Null input not handled.' },
  { kind: 'handoff', from: 'builder-review', to: 'builder', text: 'Fix the null case.' },
  { kind: 'working', role: 'builder', phase: 'fix', text: 'Fix the null case.' },
  { kind: 'working', role: 'codex-review', final: true, text: 'Overall review.' },
  { kind: 'learned', id: 'T-001', type: 'test', state: 'adopted', text: 'total(null) returns 0.', proof: { before: 'failed', after: 'passed' } },
  { kind: 'learned', id: 'B-001', type: 'ban', state: 'proposed', text: 'No silent catch blocks in src/.' },
  { kind: 'learned', id: 'T-002', type: 'test', state: 'note-only', text: 'Tone cannot be tested.' },
  { kind: 'gap', category: 'edge case', caughtBy: 'builder-review', passed: ['checks'], text: 'Null input.' },
  { kind: 'owner', state: 'waiting', revision: 1, proof: { criteria: ['1. total() of an empty cart is 0.'], checks: [{ id: 'suite', command: 'node --test', exit: 0, file: 'proof.json' }], file: 'proof.json' } },
  { kind: 'end', status: 'PASS', text: 'PASS.', calls: 9, promptChars: 41000, ownerReview: 'waiting' }]
test('A15: scouts appear under their lead only once started; the review of its work and its fix rounds are kept; phases read plainly', () => {
  const M = model(team)
  assert.deepEqual(M.scouts.builder.map(s => s.id + ' ' + s.status + ' ' + s.model), ['builder-scout-1 done sonnet', 'builder-scout-2 working sonnet'])
  assert.ok(!M.roles.some(r => /scout|-review$/.test(r) && r !== 'codex-review'))   // never their own roles or lines
  assert.deepEqual(M.peer.builder, { fixes: 1, status: 'findings', text: 'Null input not handled.' })
  assert.equal(M.phaseText.builder, 'Fixing what its review found'); assert.ok(M.finalReview)
  assert.equal(model(team.slice(0, 4)).scouts.builder, undefined)   // no scout until its working event
  const L = layoutGraph(M, 1005, false), o = orbitOf(L, 'builder')
  assert.equal(o.n, 2); assert.equal(orbitOf(L, 'tester'), null)   // no orbit for a lead with no helpers
})
// ---- helpers on an orbit round their lead ----
const orbitRuns = ['j-team', 'team-large', 'team-plan']
const sampleOrbit = (L, o, step) => Array.from({ length: Math.round(360 / step) }, (_, i) => i * step * Math.PI / 180).map(a => ({ x: L.pos[o.lead].x + o.R * Math.sin(a), y: L.pos[o.lead].y - o.R * Math.cos(a) }))
test('Orbit: one point per helper the plan gives the lead or that ran; tiny next to the lead', () => {
  for (const fx of orbitRuns) {
    const ev = fixture(fx), M = model(ev), L = layoutGraph(M, 1005, false)
    for (const lead of Object.keys(M.scouts)) {
      const real = new Set(ev.filter(e => e.process === 'subagent' && e.lead === lead && (e.kind === 'working' || e.kind === 'done')).map(e => e.role))
      const planned = +((ev.filter(e => e.kind === 'proposal').pop().team || {})[lead] || {}).scouts || 0
      const o = orbitOf(L, lead); assert.equal(o.n, Math.max(planned, real.size), fx + ' ' + lead)
      // 4 to 5 px across: seen in a still, and clearly smaller than any role
      assert.ok(o.s * 2 >= 4 && o.s * 2 <= 5, `${fx} ${lead}: helper is ${o.s * 2} px`)
      assert.ok(o.s < .5 * Math.min(...M.roles.map(r => L.rad(r))), 'smaller than any role')
      assert.ok(o.R > Math.max(L.rad(lead), L.below(lead)) + 9, 'outside the working arc and focus ring')
    }
  }
  // a plan with no team (before contract A17) draws no orbit
  const M = model(fixture('a-proposal-rev2')), L = layoutGraph(M, 1005, false)
  assert.ok(M.roles.every(r => orbitOf(L, r) === null))
})
test('Orbit: every point of the circle (so every helper, mid-turn too) stays clear of labels, other roles and other lines; the label keeps outside it', () => {
  const bad = []
  for (const fx of orbitRuns) for (const W of [1005, 944, 358]) {
    const M = model(fixture(fx)), L = layoutGraph(M, W, W < 600)
    for (const lead of Object.keys(M.scouts)) {
      const o = orbitOf(L, lead), pad = o.s + 2
      const lines = M.edges.filter(e => e[0] !== lead && e[1] !== lead).map(e => ({ key: e.join('>'), Q: sampleEdge(routeEdge(L, e), 3) }))
      for (const q of sampleOrbit(L, o, 5)) {
        for (const r of M.roles) {
          const b = L.labBox(r); if (q.x > b.x0 - pad && q.x < b.x1 + pad && q.y > b.y0 - pad && q.y < b.y1 + pad) bad.push(`${fx} @${W}: ${lead}'s orbit x ${r}'s label`)
          if (r !== lead && Math.hypot(q.x - L.pos[r].x, q.y - L.pos[r].y) < L.rad(r) + pad) bad.push(`${fx} @${W}: ${lead}'s orbit x role ${r}`)
        }
        for (const l of lines) if (l.Q.some(p => Math.hypot(p.x - q.x, p.y - q.y) < pad)) bad.push(`${fx} @${W}: ${lead}'s orbit x ${l.key}`)
      }
    }
  }
  assert.deepEqual([...new Set(bad)], [])
})
test('Orbit: state reads from shape, and helpers in one state look alike: working a filled point, finished a ring, failed a cross', () => {
  const css = fs.readFileSync(path.join(kit, 'viewer', 'style.css'), 'utf8')
  assert.match(css, /\.hub \.scout\.done \.sat\{fill:none;stroke:/, 'finished is a ring')
  assert.match(css, /\.hub \.scout\.working \.sat\{fill:/, 'working is filled')
  assert.match(css, /\.hub \.scout\.failed \.sat\{fill:none\}/, 'failed is a cross')
  assert.ok(!/\.scout:nth|\.scout\[/.test(css), 'no rule picks out one helper by position')
  const M = model(fixture('team-large')), L = layoutGraph(M, 1005, false)
  for (const lead of Object.keys(M.scouts)) assert.equal(new Set(orbitOf(L, lead).sc.map(() => orbitOf(L, lead).s)).size, 1)
})
test("Orbit: a resting helper never sits on a line, the lead's own included (every width)", () => {
  const bad = []
  for (const fx of orbitRuns) for (const W of [1005, 944, 358]) {
    const M = model(fixture(fx)), L = layoutGraph(M, W, W < 600)
    for (const lead of Object.keys(M.scouts)) {
      const o = orbitOf(L, lead), Q = M.edges.flatMap(e => sampleEdge(routeEdge(L, e), 2))
      for (let k = 0; k < o.n; k++) { const q = satAt(o, k, 0, true), x = L.pos[lead].x + q.x, y = L.pos[lead].y + q.y; if (Q.some(p => Math.hypot(p.x - x, p.y - y) < o.s + 3)) bad.push(`${fx} @${W}: ${lead} helper ${k + 1}`) }
    }
  }
  assert.deepEqual(bad, [])
})
test('Orbit: working helpers turn slowly and smoothly, finished ones rest in their slots, reduced motion rests all; slots share the circle evenly', () => {
  const M = model(fixture('j-team')), L = layoutGraph(M, 1005, false), o = orbitOf(L, 'builder')
  const turn = { ...o, sc: o.sc.map(x => ({ ...x, status: 'working' })) }, rest = { ...o, sc: o.sc.map(x => ({ ...x, status: 'done' })) }
  const a0 = satAt(turn, 0, 0, false), a1 = satAt(turn, 0, 1, false), step = Math.hypot(a1.x - a0.x, a1.y - a0.y)
  assert.ok(step > 0 && step < o.R * 2 * Math.PI / 20, 'moves, under a twentieth of a turn per second')
  assert.equal(ORBIT_TURN, 30)
  for (const t of [0, 7, 13.5]) { assert.deepEqual(satAt(rest, 1, t, false), satAt(rest, 1, 0, false)); assert.deepEqual(satAt(turn, 1, t, true), satAt(turn, 1, 0, true)) }
  const p = [0, 1].map(k => satAt(rest, k, 0, true)), ang = Math.abs(Math.atan2(p[0].x * p[1].y - p[0].y * p[1].x, p[0].x * p[1].x + p[0].y * p[1].y))
  assert.ok(Math.abs(ang - Math.PI) < 1e-9, 'two helpers sit opposite')
  // a failed helper is kept as failed
  const f = model([...fixture('j-team'), { kind: 'done', role: 'builder-scout-2', lead: 'builder', process: 'subagent', status: 'failed', text: 'Timed out.' }])
  assert.equal(f.scouts.builder[1].status, 'failed'); assert.equal(f.scouts.builder[1].result, 'Timed out.')
})
test('A17: a plan shows its helpers on each lead before they run, and a run replaces each in its own slot', () => {
  const ev = fixture('team-plan'), M = model(ev)
  assert.deepEqual(Object.fromEntries(Object.entries(M.scouts).map(([k, v]) => [k, v.map(x => x.n + ':' + x.status)])), { builder: ['1:planned', '2:planned'], tester: ['1:planned'], reviewer: ['1:planned', '2:planned'] })
  const R = model([...ev, { kind: 'approved', revision: 1, by: 'owner' }, { kind: 'start' }, { kind: 'working', role: 'builder-scout-2', lead: 'builder', process: 'subagent', text: 'Read the registry.' }])
  assert.deepEqual(R.scouts.builder.map(x => x.n + ':' + x.status), ['1:planned', '2:working'], 'no extra helper, its slot is kept')
  const none = model([{ ...ev[0], team: { builder: { scouts: 0, review: false }, tester: { scouts: 0, review: false }, reviewer: { scouts: 0 }, size: 'small' } }])
  assert.deepEqual(none.scouts, {}); assert.deepEqual(none.peer, {})
  const css = fs.readFileSync(path.join(kit, 'viewer', 'style.css'), 'utf8')
  assert.match(css, /\.hub \.scout\.planned \.sat\{fill:none;[^}]*stroke-dasharray/, 'planned is a dotted ring, like a planned role')
})
test('A17: a lead with its own review shows its gate, planned until that review runs; the reviewer has none', () => {
  const ev = fixture('team-plan'), M = model(ev)
  assert.deepEqual(M.peer, { builder: { fixes: 0, status: 'planned', text: '' }, tester: { fixes: 0, status: 'planned', text: '' } })
  const R = model([...ev, { kind: 'approved', revision: 1, by: 'owner' }, { kind: 'start' }, { kind: 'working', role: 'builder-review', lead: 'builder', process: 'review' }])
  assert.equal(R.peer.builder.status, 'working'); assert.equal(R.peer.tester.status, 'planned')
})
test('A17: investigate-first with a specialist draws its branch; the rail says the size and team in plain words', () => {
  const M = model(fixture('team-plan'))
  assert.ok(['planner>investigator:plan', 'investigator>specialist:optional', 'specialist>builder:optional'].every(e => edges(M).includes(e)))
  const T = teamRail(M.team)
  assert.equal(T.size, 'Research: evidence to retrieve or many sources to read')
  assert.deepEqual(T.lines.map(l => l.b + ': ' + l.t), ['Builder: 2 helpers, and its own review', 'Tester: 1 helper, and its own review', 'Reviewer: 2 helpers, then the overall review', "Fixes: up to 2 rounds after a lead's review finds problems", 'You: review the result at the end'])
  assert.equal(T.why, 'Many registry records and papers to read before linking', 'its full stop comes from the rail'); assert.equal(T.from, 'Team from the size default')
  assert.equal(teamRail(null), null)
  assert.equal(teamRail({ builder: { scouts: 0, review: false }, size: 'small', source: 'proposal' }).lines[0].t, 'no helpers, no review of its own')
  assert.ok(!/[A-Z]{2,}|team\.|scouts/.test(JSON.stringify(T)), 'no code words')
})
const teamed = { ...base, team: { builder: { scouts: 1, review: true }, tester: { scouts: 0, review: true }, reviewer: { scouts: 0 }, fixRounds: 1, ownerReview: true, size: 'small', teamReason: '' } }
test('A17 recheck: a revision that changes only the team says what changed, never "nothing in the plan"', () => {
  const with2 = t => model([teamed, { ...teamed, revision: 2, team: { ...teamed.team, ...t } }]).revisionChanges
  assert.deepEqual(with2({ ownerReview: false }), ['team (your review)'])
  assert.deepEqual(with2({ builder: { scouts: 2, review: false } }), ["team (builder helpers, builder's review)"])
  assert.deepEqual(with2({ tester: { scouts: 1, review: true }, reviewer: { scouts: 1 } }), ['team (tester helpers, reviewer helpers)'])
  assert.deepEqual(with2({ fixRounds: 2, size: 'large', teamReason: 'More files.' }), ['team (fix rounds, size, team reason)'])
  assert.deepEqual(with2({}), [], 'an unchanged team is not a change')
  assert.deepEqual(teamChanges({ teamReason: 'a' }, { teamReason: 'b' }), ['team (team reason)'], 'a top-level reason counts too')
})
test('A17 recheck: a new revision after a run forgets that run\'s helpers and per-agent reviews', () => {
  const run = [teamed, { kind: 'approved', revision: 1 }, { kind: 'start' },
    { kind: 'working', role: 'builder-scout-1', lead: 'builder', process: 'subagent', text: 'Look' }, { kind: 'done', role: 'builder-scout-1', lead: 'builder', process: 'subagent', text: 'Completed in 12s.' },
    { kind: 'working', role: 'builder-review', lead: 'builder', process: 'review' }, { kind: 'done', role: 'builder-review', lead: 'builder', process: 'review', status: 'pass' },
    { kind: 'end', status: 'PASS', text: 'ok' }]
  const before = model(run)
  assert.equal(before.scouts.builder[0].status, 'done'); assert.equal(before.peer.builder.status, 'pass')
  const fix = model([...run, { ...teamed, revision: 2, team: { ...teamed.team, builder: { scouts: 0, review: false } } }])
  assert.deepEqual(fix.scouts, {}, 'no helper from the old run'); assert.deepEqual(fix.peer, { tester: { fixes: 0, status: 'planned', text: '' } }, 'only the new plan\'s review')
  const again = model([...run, { ...teamed, revision: 2 }])
  assert.deepEqual(again.scouts.builder.map(x => x.status), ['planned'], 'the new plan\'s helper starts planned')
})
test('A17 recheck: a helper\'s "Completed in" line is its time, not its findings; a real finding is still shown', () => {
  const M = model(fixture('team-large')), x = M.scouts.builder[0]
  assert.equal(x.result, ''); assert.equal(x.took, 1.7)
  assert.equal(model(fixture('j-team')).scouts.builder[0].result, 'Two callers: checkout and summary.')
  assert.ok(appSrc.includes('What it found went to the ') && /took\(x\.took\)/.test(appSrc), 'tip and detail give the time in plain words and say where the findings went')
})
test('A15: learned tests and bans in plain words; caught-by and missed-by; proof leads the review; calls; owner review off has no You', () => {
  const M = model(team), L = M.learned.map(x => x.b + ': ' + x.t)
  assert.ok(L.includes('Now enforced by a test: total(null) returns 0. Proved: failed before the fix, passed after. To undo: Undo -Item T-001'))
  assert.ok(L.includes('Proposed ban: No silent catch blocks in src/. It needs your OK before it is enforced (B-001).'))
  assert.ok(L.includes('Kept as a note only: Tone cannot be tested.'))
  assert.ok(L.some(x => /^Caught by the review of Builder's work; missed by the checks \(edge case\)/.test(x)))
  assert.match(sessionView(M).needs.find(n => n.b === 'Your review').t, /Proof: suite passed\./)
  assert.equal(M.outcome.calls, 9)
  const off = model([...team.slice(0, -2), { kind: 'end', status: 'PASS', text: 'PASS.', ownerReview: 'off' }])
  assert.ok(!off.roles.includes('you'))
})
test("A15: the runner's real team runs; a return to a role below the main row arcs below, never through the roles above", () => {
  const M = model(fixture('team-learn-test'))
  for (const W of [1005, 944, 358]) {
    const L = layoutGraph(M, W, W < 600), S = routeEdge(L, ['reviewer', 'tester', 'revise']), P = Array.from({ length: 41 }, (_, i) => pathAt(S, i / 40))
    assert.ok(L.lowBack['reviewer>tester'], 'reviewer>tester counts as a low return @' + W)
    assert.ok(P.every(p => L.stacked ? p.x >= L.pos.reviewer.x - .5 : p.y >= L.pos.reviewer.y - .5), 'below the main row (right when stacked) @' + W)
  }
  const big = model(fixture('team-large'))
  assert.deepEqual(Object.fromEntries(Object.entries(big.scouts).map(([k, v]) => [k, v.length])), { builder: 3, tester: 2, reviewer: 1 })
})
test('Skips: a skip (or a return to the lower row) never runs through a label (estimated text box) where a clear route exists; skips take a side each and never cross', () => {
  const bad = []
  for (const fx of V2) for (const W of [1005, 944, 358]) {
    const M = model(fixture(fx)), L = layoutGraph(M, W, W < 600)
    for (const e of M.edges) {
      const key = e[0] + '>' + e[1], f = L.arcK && L.arcK[key]
      if (f && f.bow && !f.clear) continue   // where no clear bow exists the fewest crossings stand
      const S = routeEdge(L, e)
      for (let i = 1; i < 120; i++) {
        const q = pathAt(S, i / 120)
        if ([e[0], e[1]].some(r => Math.hypot(q.x - L.pos[r].x, q.y - L.pos[r].y) < L.rad(r) + 4)) continue
        const hit = M.roles.find(r => { if (L.forced[r]) return false; const b = L.labBox(r); return q.x > b.x0 && q.x < b.x1 && q.y > b.y0 && q.y < b.y1 })   // a forced label has lines both ways
        if (hit) { bad.push(`${fx} @${W}: ${key} through ${hit}'s label`); break }
      }
    }
  }
  assert.deepEqual([...new Set(bad)], [])
  // the live run (test-first): both skips are real handoffs, drawn as bows on opposite sides, clear of every label
  const M = model(fixture('i-live-codex')), L = layoutGraph(M, 1005, false)
  assert.deepEqual([L.skipSide['planner>builder'].side, L.skipSide['tester>checks'].side].sort(), [-1, 1])
  // rounds 2-3: the wider "Project tests" label leaves the tester>checks bow crossing the top corner of its own target's label (under its black keyline)
  assert.ok(L.arcK['planner>builder'].clear && (L.arcK['tester>checks'].clear || L.arcK['tester>checks'].n <= 4))
})
// ---- demo replay (contract A16) ----
test('A16: a demo event becomes a persistent header label above everything, and never an activity line', () => {
  const said = 'Demo: a replay of a recorded run. No AI is running and nothing is being changed.'
  const M = model([{ kind: 'demo', text: said }, ...team])
  assert.equal(M.demo, said)
  assert.ok(!M.records.some(r => /Demo|replay/.test(r.label)), 'not in the activity feed')
  assert.equal(model(team).demo, '')
  // still there after the run ends and after a new proposal resets the round
  assert.equal(model([{ kind: 'demo', text: said }, ...team, { kind: 'proposal', revision: 2, task: 'x', text: '1. y' }]).demo, said)
  const html = require('fs').readFileSync(require('path').join(__dirname, '..', 'viewer', 'index.html'), 'utf8')
  assert.match(html, /<body>\s*<p class="demo" id="demo" role="note" hidden><\/p>\s*<header/, 'first thing in the page, before the header')
})
test('A11: a run without owner events has no You node', () => {
  for (const fx of ['a-proposal-rev2', 'c-dense', 'd-stop']) assert.ok(!model(fixture(fx)).roles.includes('you'), fx)
})

// ---- plain window (opus3 spec, section 7): what a person who has never coded reads at rest ----
const plainFx = (() => {
  const lines = (rel, n) => fs.readFileSync(path.join(kit, rel), 'utf8').replace(/^\uFEFF/, '').split(/\r?\n/).filter(Boolean).slice(0, n).map(l => JSON.parse(l))
  const D = 'tests/fixtures/live-smoke-demo/events.jsonl', O = 'tests/fixtures/owner-review-run/events.jsonl'
  const live = [{ ...base, task: 'Fix the price total.' }, { kind: 'approved', revision: 1 }, { kind: 'start' }, { kind: 'route', ...base, revision: 1 }]
  return {
    plan: lines(D, 4), working: lines(D, 29), 'waiting for you': lines(D, 51), 'sent back': lines(O, 33), learned: lines(O, 67),
    accepted: fixture('owner-review-accepted'), stopped: fixture('live-claude-attempt1'),
    'setup needed': [...live, { kind: 'end', status: 'SETUP NEEDED', text: 'SETUP NEEDED. Confirm a command in .vibe-loop/checks.json. Move a suitable proposed check into checks.' }],
    blocked: [...live, { kind: 'working', role: 'builder', text: 'x' }, { kind: 'log', entry: 'blocker', text: 'The payment key is missing from C:\\proj\\.env; ask the owner for it.' }],
    'skipped review': fixture('f-real-pass-skips'), demo: fixture('k-demo')
  }
})()
const BANNED = /\b(scouts?|briefs?|revisions?|gates?|leads?|proofs?|bundles?|model calls?|fixtures?|hash(es)?|sessions?|evidence|objective|output:|paths:|do not cover|acceptance criteria|rationale|topology|graph|work order|parallel|test-first|build-first|investigate-first|orchestrator|process(es)?|workers?|subagents?|JSON|checks\.json|Codex review|Overall review|exit code|exited|stdout)\b/i
const BANNED_CHECK = /\bchecks\b|\b(a|the|suggested|new|automatic) check\b/i  // the noun; "ready for you to check" is a verb
const BANNED_CASE = /\b(PASS|STOP|REVISE|SETUP NEEDED)\b/
const BANNED_PATTERN = [/\\/, /\w\/\w/, /\.(jsonl?|ps1|cjs|js)\b/, /\d:\d\d:\d\d/, /\d{4}-\d\d-\d\d/]
const unquoted = s => s.replace(/"[^"]*"/g, '""')
const offending = t => { const u = unquoted(t); return (BANNED.exec(u) || BANNED_CASE.exec(u) || BANNED_CHECK.exec(u) || [])[0] || (BANNED_PATTERN.find(re => re.test(u)) ? 'pattern ' + BANNED_PATTERN.find(re => re.test(u)) : '') || (/\b[TLGB]-\d{3}\b/.test(u) ? 'an id outside a quote' : '') }
test('Plain 1: every state, at rest (header, banner, card, node words): no internal word, path, id or seconds', () => {
  for (const [st, ev] of Object.entries(plainFx)) {
    const P = plain(model(ev)), texts = [...atRest(P), ...Object.values(P.nodes)]
    for (const t of texts) assert.equal(offending(t), '', `${st}: "${t}"`)
  }
})
// round 1: the fixed labels (the wordmark, "Say this in your chat" and the line under it) are the same in
// every state and are not counted; what changes per state stays within 45 words
const FIXED = new Set(['Vibe Loop', 'Say this in your chat', 'Type it in the chat where you asked for this. This window only shows progress.'])
test('Plain 2: at rest, header plus banner plus card is at most 45 words in every state (fixed labels aside)', () => {
  for (const [st, ev] of Object.entries(plainFx)) { const n = atRest(plain(model(ev))).filter(x => !FIXED.has(x)).join(' ').split(/\s+/).filter(Boolean).length; assert.ok(n <= 45, `${st}: ${n} words`) }
  for (const [st, ev] of Object.entries(plainFx)) for (const w of Object.values(plain(model(ev)).nodes)) assert.ok(w.split(' ').length <= 3, `${st}: node word "${w}"`)
})
test('Plain 3: every throw in codex/run.ps1 maps to a stopped or setup row with what and say; only the listed ones fall back', () => {
  const src = fs.readFileSync(path.join(kit, 'codex/run.ps1'), 'utf8')
  const msgs = [...src.matchAll(/throw\s+("([^"]*)"|'([^']*)')/g)].map(m => (m[2] != null ? m[2] : m[3]).replace(/\$\(\(.*?\)\s*-join[^)]*\)|\$\([^()]*(\([^()]*\)[^()]*)*\)|\$\{\w+\}|\$\w+/g, 'x'))
  const FALLBACK = [/^LiveEvents must be/]   // written before the event file exists: never reaches the window
  assert.ok(msgs.length > 70, 'found the throws: ' + msgs.length)
  for (const m of msgs) {
    const s = plainStop(m), u = plainSetup(m), row = !s.generic ? s : !u.generic ? u : null
    if (FALLBACK.some(re => re.test(m))) continue
    assert.ok(row, 'no plain row for: ' + m)
    assert.ok(row.what && row.say, 'what and say for: ' + m)
    for (const t of [row.what, row.why, row.say]) assert.equal(offending(t || ''), '', `${m} -> "${t}"`)
  }
})
test('Plain 4: stopped, blocked and needs-you states say what happened, then why, then a quoted sentence to say', () => {
  for (const st of ['stopped', 'setup needed', 'blocked', 'waiting for you']) {
    const P = plain(model(plainFx[st])), a = atRest(P)
    assert.ok(P.say.length && /"[^"]+"/.test(P.say[0]), `${st}: say is quoted: ${P.say[0]}`)
    const iNow = a.indexOf(P.now), iWhy = P.why ? a.indexOf(P.why) : iNow, iSay = a.indexOf(P.say[0])
    assert.ok(iNow >= 0 && iNow <= iWhy && iWhy < iSay, `${st}: order`)
  }
  const s = plain(model(plainFx.stopped))
  assert.deepEqual([s.chip, s.heading, s.now, s.why, s.say[0]], ['Stopped', 'What happened', 'The run stopped before it finished.', "The Tester's reply came back in a form the run couldn't read. It isn't something you did.", '"Run it again."'], 'a heading never repeats the chip')
  const b = plain(model(plainFx.blocked))
  assert.equal(b.heading, 'Paused for you'); assert.ok(!/\\|\.env/.test(b.why), 'no path in the blocker: ' + b.why)
  const d = plainStop('STOP. builder needs a decision. Which currency should totals use?')
  assert.deepEqual([d.chip, d.heading, d.what, d.why], ['Needs you', 'Needs your answer', 'The Builder needs a decision from you.', 'Its question: Which currency should totals use?'])
})
test('Plain 5: truth beats calm: a review that never ran, a failed test and a stop are always said', () => {
  const sk = plain(model(plainFx['skipped review']))
  assert.ok(atRest(sk).some(t => /didn't run/.test(t)), 'the missing second review is said at rest')
  const fail = plain(model([...plainFx.blocked.slice(0, 4), { kind: 'working', role: 'checks', text: 'Running suite.' }, { kind: 'done', role: 'checks', text: 'suite exited 1.' }]))
  assert.equal(fail.nodes.checks, 'Tests failed')
  for (const st of ['stopped', 'setup needed']) { const P = plain(model(plainFx[st])); assert.ok(![P.chip, P.heading, P.now].some(t => /\b(Done|Passed)\b/.test(t)), st) }
  const skip = plain(model([...plainFx.blocked.slice(0, 4), { kind: 'done', role: 'codex-review', status: 'skipped', text: 'codex CLI not found' }, { kind: 'end', status: 'PASS', text: 'PASS.' }]))
  assert.ok(skip.extra.includes("The second review didn't run: Codex isn't installed on this computer."))
})
test('Plain 6: Details are native closed <details>/<summary>; an agent opens with Enter and closes with Escape', () => {
  for (const t of ['Your request', 'The plan', 'What happened', 'What the team will remember', 'Technical details']) assert.ok(appSrc.includes(`'${t}`) || appSrc.includes('`' + t), t)
  assert.match(appSrc, /el\('details', \{ 'data-key': key \}, parent\)/); assert.match(appSrc, /el\('summary', \{\}, d, title\)/)
  assert.match(appSrc, /if \(e\.key === 'Enter' \|\| e\.key === ' '\) \{ e\.preventDefault\(\); detail\(h\.dataset\.role\) \}/)
  assert.match(appSrc, /if \(e\.key !== 'Escape'\) return; if \(pinned\) detail\(null\)/)
  const html = fs.readFileSync(path.join(kit, 'viewer/index.html'), 'utf8')
  assert.ok(!/id="rev"|No plan yet|Connecting/.test(html), 'no revision box and no connection word at rest')
})
test('Plain 5.3: the agent a stop reason names reads "Problem" ("Needs you" for a decision), never "Done"', () => {
  assert.equal(plain(model(plainFx.stopped)).nodes.tester, 'Unreadable reply', "live-smoke-claude: the Tester's unusable answer stopped the run")
  const run = plainFx.blocked.slice(0, 4), at = (text, r) => plain(model([...run, { kind: 'working', role: r, text: 'x' }, { kind: 'done', role: r, text: 'Completed in 3s.' }, { kind: 'end', status: 'STOP', text }])).nodes[r]
  assert.equal(at('STOP. builder needs a decision. Which currency?', 'builder'), 'Needs you')
  assert.equal(at("STOP. The builder's own review still finds problems after 2 fix round(s): a", 'builder'), "Couldn't fix")
  assert.equal(at('STOP. Worker tester exited 1. boom', 'tester'), 'Quit with an error')
  assert.equal(at('STOP. Invalid or protected edit: src/x.js by builder', 'builder'), 'Blocked')
  assert.equal(at('STOP. Total time limit reached.', 'builder'), 'Done', 'a stop that names no agent blames none')
})
test('Plain round 1: where to say it, a pass that skipped a review, fixes, the start chip and the edge words', () => {
  const w = plain(model(plainFx['waiting for you']))
  assert.equal(w.now, 'Everything passed. Look at the changes first, then decide.')
  assert.deepEqual(w.say, ['"Show me what changed."', '"Accept" if it\'s right, or say what\'s wrong in your own words.'])
  const a = atRest(w); assert.ok(a.indexOf('Say this in your chat') < a.indexOf(w.say[0]) && a[a.length - 1] === 'Type it in the chat where you asked for this. This window only shows progress.')
  assert.equal(plain(model([{ ...base, mode: 'autonomous' }])).chip, 'Starts by itself')
  const run = plainFx.blocked.slice(0, 4)
  const sk = plain(model([...run, { kind: 'done', role: 'codex-review', status: 'skipped', text: 'turned off by VIBE_LOOP_CODEX_REVIEW=off' }, { kind: 'end', status: 'PASS', text: 'PASS.' }]))
  assert.deepEqual([sk.now, ...sk.extra], ["Everything that ran passed. This run didn't wait for your review.", "The second review didn't run: it's turned off."])
  const peer = plain(model([...run, { kind: 'working', role: 'builder-review', lead: 'builder', process: 'review' }, { kind: 'done', role: 'builder-review', lead: 'builder', process: 'review', status: 'skipped', text: '' }, { kind: 'working', role: 'codex-review', final: true }, { kind: 'done', role: 'codex-review', status: 'pass', text: 'No findings.' }, { kind: 'end', status: 'PASS', text: 'PASS.' }]))
  assert.deepEqual([peer.now, ...peer.extra], ["Everything that ran passed. This run didn't wait for your review.", "The review of the Builder's work was skipped."])
  const fix = plain(model([...run, { kind: 'working', role: 'builder', phase: 'fix', text: 'Fix what the review found.' }]))
  assert.equal(fix.now, "A separate AI checked the Builder's work as it went and found problems. The Builder is fixing them."); assert.equal(fix.nodes.builder, 'Fixing')
  assert.equal(plain(model(fixture('owner-review-accepted'))).now, model(fixture('owner-review-accepted')).owners.some(o => o.state === 'sent-back') ? 'You accepted it after one fix.' : 'You accepted the result.')
  assert.equal(agentName(null, 'checks'), 'Project tests')
  const learned = plain(model(plainFx.learned)); assert.ok(learned.say.includes('It suggested a new automatic test for this project. Optional: say "Add the suggested test."'), learned.say.join(' | '))
  assert.ok(appSrc.includes("const text = kind === 'sendback' ? 'you sent it back' : state === 'live' ? 'in transit' : kind === 'revise' && !st ? 'if tests fail' : ''"), 'no count or optional word at rest; the return loop keeps "if tests fail"')
})
test('Plain round 2: sent back, passed after a pass, no-reason skip, headline to 90, the timeline key', () => {
  const run = plainFx.blocked.slice(0, 4), passEnd = [{ kind: 'working', role: 'checks', text: 'Running suite.' }, { kind: 'done', role: 'checks', text: 'suite exited 0.' }, { kind: 'working', role: 'reviewer', text: 'x' }, { kind: 'done', role: 'reviewer', text: 'Completed in 2s.' }]
  const pass = plain(model([...run, ...passEnd, { kind: 'working', role: 'codex-review', final: true }, { kind: 'done', role: 'codex-review', status: 'pass', text: 'No findings.' }, { kind: 'end', status: 'PASS', text: 'PASS.' }]))
  assert.deepEqual([pass.nodes.checks, pass.nodes.reviewer, pass.nodes['codex-review']], ['Passed', 'Passed', 'Passed']); assert.equal(pass.heading, 'Finished', 'a heading never repeats the chip')
  const noReason = plain(model([...run, ...passEnd, { kind: 'done', role: 'codex-review', status: 'skipped', text: '' }, { kind: 'end', status: 'PASS', text: 'PASS.' }]))
  assert.deepEqual(noReason.extra, ["The second review didn't run (no reason was recorded)."])
  const sent = [...run, ...passEnd, { kind: 'end', status: 'PASS', text: 'PASS.', ownerReview: 'waiting' }, { kind: 'owner', state: 'waiting', revision: 1 }, { kind: 'owner', state: 'sent-back', revision: 1, text: 'Too slow.' }]
  assert.deepEqual((({ chip, heading, now }) => ({ chip, heading, now }))(plain(model(sent))), { chip: 'Sent back', heading: 'You sent it back', now: 'Next, the Planner plans a fix.' })
  assert.equal(plain(model([...sent, { kind: 'working', role: 'planner', text: 'Fix it.' }])).now, 'The Planner is making the plan.')
  assert.equal(shortTitle({ task: 'Check whether the two regional smoking indicators can be compared across the last three survey waves.' }), 'Check whether the two regional smoking indicators can be compared across the last three…', 'over 90 characters: cut at a word, with …')
  assert.equal(shortTitle({ task: 'Check whether the two regional smoking indicators can be compared across survey waves.' }), 'Check whether the two regional smoking indicators can be compared across survey waves', 'under 90: whole')
  assert.ok(shortTitle({ task: 'word '.repeat(40) }).length <= 90 && shortTitle({ task: 'word '.repeat(40) }).endsWith('…'))
  assert.match(appSrc, /\['line', 'Line: working'\], \['hand', 'Joined dots: handed on'\], \['wait', 'Square: waiting'\]/)
  assert.match(appSrc, /key\.textContent = LANEKEY\.filter\(\(\[k\]\) => used\.has\(k\)\)/, 'only the marks this timeline draws')
})
test('Live Claude run (attempt 2): a lead whose plan step finished stays at work while its helper looks things up; only its main or fix call makes it done', () => {
  const ev = fixture('live-claude-attempt2')
  const at = n => model(ev.slice(0, n)), helper = at(13)   // builder plan done, builder-scout-1 working
  assert.equal(helper.status.builder, 'working'); assert.equal(nodeWord(helper, 'builder'), 'Helpers working')
  assert.equal(plain(helper).now, 'Helpers are looking things up for the Builder.')
  assert.equal(at(14).status.builder, 'working', 'the helper finished, the main call has not')
  assert.equal(nodeWord(at(16), 'builder'), 'Working', 'main build call running')
  const tester = at(21); assert.equal(nodeWord(tester, 'tester'), 'Helpers working')
  assert.equal(at(25).status.tester, 'done', 'the main call finished')
  assert.equal(at(33).status.tester, 'done', 'the fix call finished')
  assert.ok(!at(11).records.some(x => x.role === 'builder' && x.output), 'a plan step is not an output')
})
test('Plain round 3: the headline is the first clause (20 to 90 characters) with … when more follows, and holds no code', () => {
  const ev = fixture('live-claude-attempt1')
  assert.equal(shortTitle(model(ev)), 'Fix total so an empty or missing cart returns 0…')
  assert.equal(shortTitle({ task: 'Fix total() in src/cart.js so an empty or missing cart returns 0; add applyDiscount(amount) to checkout.' }), 'Fix total so an empty or missing cart returns 0…')
  assert.equal(shortTitle({ task: 'Make the settings page title match the menu.' }), 'Make the settings page title match the menu')
  assert.ok(!/[()]/.test(shortTitle({ task: 'Call applyDiscount(amount, rate) from checkout and keep totals right' })))
  assert.equal(shortTitle({ latest: { title: 'Empty carts cost nothing' }, task: 'x' }), 'Empty carts cost nothing')
})
test('Plain round 3: a pass that did not wait for you, a review with no recorded reason, Passed while it waits, ticks once each', () => {
  const sk = plain(model(plainFx['skipped review']))
  assert.equal(sk.now, "Everything that ran passed. This run didn't wait for your review.")
  assert.deepEqual(sk.extra, ["The second review didn't run (no reason was recorded)."]); assert.deepEqual(sk.say, ['"Show me the result."'])
  const acc = plain(model(fixture('owner-review-accepted'))); assert.equal(acc.say[0], '"Show me the result."')
  const w = plain(model(plainFx['waiting for you'])); assert.deepEqual([w.nodes.checks, w.nodes.reviewer], ['Passed', 'Passed'], 'waiting for you before any end event')
  assert.match(appSrc, /if \(lastTick && \(k\.t === lastTick\.t \|\| k\.x - lastTick\.x < 70\)\) continue/, 'no time is labelled twice')
  assert.match(appSrc, /if \(!M\.outcome\) \{ const xl = /, 'after the end no cursor hides the last marks')
})
test('Plain round 4: whole words on the board; the headline shows the full request on hover', () => {
  assert.ok(!/\.lab span\{[^}]*(overflow-wrap|word-break)/.test(css), 'a node word never breaks mid-word')
  assert.match(appSrc, /if \(\(side === 'right' \|\| side === 'left'\) && widest > room \+ 1\) \{\n\s+if \(widest <= lw && widest - room <= 6\) nudge = widest - room\n\s+else \{ place = 'below'/, 'a word a few px short is nudged in; one with no room beside its node goes under it')
  assert.match(appSrc, /lab\.style\.left = Math\.max\(4, Math\.min\(W - 4 - pw, want\)\)/, 'inside the board')
  assert.match(appSrc, /tk\.title = P\.task /)
})
test('Plain round 5: no word for planned or not yet started; headings never repeat the chip; the terminal reads Passed until you accept', () => {
  const plan = plain(model(plainFx.plan)); assert.deepEqual([...new Set(Object.entries(plan.nodes).filter(([r]) => r !== 'planner').map(([, w]) => w))], [''])
  const work = plain(model(plainFx.working)); assert.equal(work.nodes.reviewer, ''); assert.equal(work.heading, 'Right now')
  assert.equal(plain(model(plainFx.stopped)).nodes.reviewer, "Didn't run")
  assert.match(appSrc, /M\.outcome\.status === 'PASS' \? \(\['waiting', 'failed'\]\.includes\(M\.status\.you\) \|\| \(M\.intent && M\.intent\.state !== 'met'\) \? 'Passed' : 'Done'\)/)
  assert.match(appSrc, /if \(word\(r\)\) el\('span', \{\}, lab, word\(r\)\)/, 'no empty word line under a name')
})
test('No stall (A20): last activity while live; a stall on the agent and in the panel; a dead run has its own state', () => {
  const live = model(fixture('n-stall-live')), L = plain(live)
  assert.equal(L.chip, 'Working'); assert.equal(L.now, 'The Builder has gone quiet. Trying once more.'); assert.equal(L.nodes.builder, 'Gone quiet')
  assert.equal(L.activity, 'Last activity just now.'); assert.ok(atRest(L).includes(L.activity), 'the age is read at rest')
  assert.ok(!L.happened.some(x => /heartbeat/i.test(x.t)), 'the heartbeat is never a line in What happened')
  const old = fixture('n-stall-live').map(e => e.kind === 'heartbeat' ? { ...e, ageSeconds: 200 } : e)
  assert.equal(plain(model(old)).activity, 'Last activity 3 min ago.')
  // the retried agent finishing ends the stall
  const over = plain(model([...fixture('n-stall-live'), { kind: 'done', role: 'builder', text: 'Completed in 20s.', utc: '2026-11-27T01:09:00.000Z' }]))
  assert.notEqual(over.nodes.builder, 'Gone quiet'); assert.doesNotMatch(over.now, /gone quiet/)
  const stop = model(fixture('n-stall-stop')), S = plain(stop)
  assert.equal(S.now, 'The Builder went quiet again, so the run stopped.'); assert.equal(S.nodes.builder, 'Went quiet'); assert.ok(blamed(stop, 'builder'))
  assert.equal(S.activity, '', 'no age once the run has ended')
  for (const fx of ['n-dead', 'n-dead-exit']) {
    const D = plain(model(fixture(fx)))
    assert.equal(D.chip, 'Not responding', fx); assert.equal(D.now, 'The run stopped responding.', fx); assert.deepEqual(D.say, ['"Why did it stop?"'], fx)
    assert.equal(D.nodes.builder, 'Stopped', fx + ': nothing reads as working'); assert.equal(D.activity, '', fx)
  }
  // an agent quiet for 5 min with a fresh heartbeat is alive (a stall is the runner's call), not dead
  const quiet = fixture('n-dead').map(e => e.kind === 'heartbeat' ? { ...e, beatAgeSeconds: 20 } : e)
  assert.equal(model(quiet).state, 'Running'); assert.equal(plain(model(quiet)).activity, 'Last activity 5 min ago.')
})
test('Intent check (A21): checking, met, not met with its fix, held; an agent obstacle is a suggestion', () => {
  const run = fixture('live-smoke-demo').slice(0, 50), u = '2026-11-28T01:02:06Z'
  const end = { kind: 'end', status: 'PASS', text: 'PASS. All checks and the review passed in 1 round(s).', ownerReview: 'waiting', intent: 'waiting', utc: u }
  const wait = [...run, { kind: 'intent', state: 'waiting', revision: 2, ownerReview: true, text: 'Passed. Checking the result against the request.', utc: u }, end]
  const C = plain(model(wait))
  assert.equal(model(wait).state, 'Checking the result'); assert.equal(C.chip, 'Checking'); assert.match(C.now, /checking that it does what you asked/)
  assert.equal(C.nodes.you, 'After the check'); assert.deepEqual(C.say, [], 'nothing to say while it checks')
  assert.match(appSrc, /\['waiting', 'failed'\]\.includes\(M\.status\.you\) \|\| \(M\.intent && M\.intent\.state !== 'met'\) \? 'Passed'/, 'the end reads Passed until the check is met')
  const met = [...wait, { kind: 'intent', state: 'met', revision: 2, by: 'orchestrator', text: 'Checked against the request: this is what was asked.' }, { kind: 'owner', state: 'waiting', revision: 2, text: 'Passed, waiting for your review.' }]
  const Mt = plain(model(met)); assert.equal(Mt.chip, 'Needs you'); assert.match(Mt.now, /^Everything passed, and it does what you asked\./); assert.equal(Mt.nodes.you, 'Your turn')
  const noOwner = plain(model([...wait.slice(0, -1), { ...end, ownerReview: '' }, { kind: 'intent', state: 'met', revision: 2 }].map(e => e.kind === 'intent' && e.state === 'waiting' ? { ...e, ownerReview: false } : e)))
  assert.equal(noOwner.chip, 'Done')
  const gap = 'The total is right, but the receipt still shows the old price.'
  const notMet = [...wait, { kind: 'intent', state: 'not-met', revision: 2, by: 'orchestrator', text: gap }]
  const N = plain(model(notMet)); assert.equal(N.chip, 'Fixing'); assert.equal(N.why, 'Missing: ' + gap); assert.equal(N.nodes.you, 'After the fix')
  const fix = [...notMet, { ...run.find(e => e.kind === 'proposal'), revision: 3, intentFix: { gap, revision: 2 } }]
  const F = plain(model(fix)); assert.equal(F.why, 'This round fixes what was missing: ' + gap); assert.ok(!model(fix).intent, 'a new round starts clean')
  const held = [...wait, { kind: 'intent', state: 'held', revision: 2, text: gap }, { kind: 'owner', state: 'waiting', revision: 2, text: 'Passed its checks, but a gap remains: ' + gap }]
  const H = plain(model(held)); assert.equal(H.chip, 'Needs you'); assert.match(H.why, /still doesn't fully do what you asked: The total is right/)
  for (const [st, ev] of Object.entries({ wait, met, notMet, fix, held })) { const Q = plain(model(ev)); for (const x of atRest(Q)) assert.equal(offending(x), '', st + ': ' + x); const own = Q.happened.filter(h => /asked|request|gap is left/.test(h.t)); assert.ok(own.length && own.every(h => !offending(h.t)), st + ': ' + own.map(h => h.t).join(' | ')) }
  const ob = plain(model([...met, { kind: 'note', source: 'agent', state: 'proposed', id: 'L-104', text: 'The test runner needs a display to open the browser.' }]))
  assert.ok(ob.learned.some(l => /^An agent ran into an obstacle: The test runner needs a display/.test(l.t) && /approve L-104/.test(l.say)))
  const caught = plain(model([...fix, { kind: 'gap', caughtBy: 'orchestrator', passed: ['checks', 'reviewer', 'codex-review'], text: gap }]))
  assert.ok(caught.learned.some(l => /caught by the check against your request/.test(l.t)), JSON.stringify(caught.learned))
})
test('Codex no-stall review: a helper or review that goes quiet is said under its lead; a skipped review is never "reviews passed"; a bad stall limit is setup', () => {
  const run = fixture('n-stall-live').filter(e => e.kind !== 'stalled' && e.kind !== 'heartbeat'), u = '2026-11-27T01:08:00.000Z'
  const scout = [...run, { kind: 'working', role: 'builder-scout-1', lead: 'builder', process: 'subagent', text: 'Find the storage handler.', utc: u }, { kind: 'stalled', role: 'builder-scout-1', attempt: 1, text: 'The Builder scout 1 has gone quiet. Trying once more.', utc: u }]
  const S = model(scout), P = plain(S)
  assert.equal(P.now, 'A helper for the Builder has gone quiet. Trying once more.'); assert.equal(P.nodes.builder, 'Working', 'the lead is still at work')
  assert.ok(P.happened.some(h => h.t === P.now)); assert.match(appSrc, /const scoutWord = x => M\.stall && M\.stall\.id === x\.id/, 'the helper itself reads Gone quiet')
  const back = model([...scout, { kind: 'working', role: 'builder-scout-1', lead: 'builder', process: 'subagent', text: 'Find the storage handler.' }, { kind: 'done', role: 'builder-scout-1', lead: 'builder', process: 'subagent', text: 'Completed in 30s.' }])
  assert.equal(back.stall, null, 'the helper finishing ends the stall')
  const rv = [...run, { kind: 'stalled', role: 'tester-review-a1b2c3', attempt: 2, text: 'The Tester review went quiet again, so it is skipped.', utc: u }]
  assert.equal(plain(model(rv)).now, "The review of the Tester's work went quiet again, so it was skipped.")
  assert.equal(plain(model([...run, { kind: 'stalled', role: 'mystery', attempt: 1 }])).now, plain(model(run)).now, 'an unknown label is ignored')
  assert.equal(plainStop('STOP. The Builder scout 1 went quiet twice, so the run stopped.').what, 'A helper for the Builder went quiet again, so the run stopped.')
  // a pass whose second review was skipped, now waiting on the intent check
  const skip = [...fixture('f-real-pass-skips').filter(e => e.kind !== 'end'), { kind: 'intent', state: 'waiting', revision: 1, ownerReview: false, text: 'Passed. Checking the result against the request.' }, { ...fixture('f-real-pass-skips').find(e => e.kind === 'end'), intent: 'waiting' }]
  const K = plain(model(skip)); assert.equal(K.chip, 'Checking'); assert.ok(K.extra.length, 'the skip is said')
  assert.match(K.now, /^Everything that ran passed\. Now checking/); assert.doesNotMatch(K.now, /reviews passed/)
  const set = plainSetup('Set stallMinutes to a positive number in checks.json.'); assert.ok(!set.generic); assert.match(set.why, /limits/)
})
test('Fable: the agent the panel blames for a stop is the one marked as the problem in the graph; an interrupted agent reads Stopped', () => {
  const ev = fixture('live-claude-attempt1'), M = model(ev), P = plain(M)
  assert.match(ev.find(e => e.kind === 'end').text, /^STOP\. The tester returned no usable plan/, 'the events blame the Tester')
  const named = Object.keys(P.nodes).filter(r => new RegExp('\\b' + agentName(M, r) + '\\b').test(P.why))
  assert.deepEqual(named, ['tester'], 'the why sentence names one agent: ' + P.why)
  assert.ok(blamed(M, 'tester') && !['Done', 'Passed', 'Stopped'].includes(P.nodes.tester), 'Tester: ' + P.nodes.tester)
  assert.match(appSrc, /const s = blamed\(M, r\) \? 'failed' : M\.status\[r\]/, 'drawn with the failed mark, not a finished core')
  assert.equal(P.nodes.builder, 'Stopped', 'the Builder was only interrupted'); assert.ok(!blamed(M, 'builder'))
  for (const fx of ['d-stop', 'f-real-pass-skips', 'team-large']) { const N = model(fixture(fx)), Q = plain(N); for (const r of N.roles) if (blamed(N, r)) assert.ok(!['Done', 'Passed'].includes(Q.nodes[r]), fx + ' ' + r) }
})
test('Plain: names, times, headline and the runner report stay out of sight', () => {
  const M = model(plainFx['waiting for you'])
  assert.ok(M.finalReview); assert.equal(agentName(M, 'codex-review'), 'Second review', 'one name, final or not')
  assert.equal(agentName(null, 'codex-review'), 'Second review')
  assert.ok(!/\d:\d\d:\d\d/.test(require('../viewer/app.js').hm('2026-11-29T04:15:19Z')))
  assert.equal(shortTitle({ task: 'Fix total() in src/cart.js so an empty or missing cart returns 0. Keep the rest.' }), 'Fix total so an empty or missing cart returns 0…', 'more follows the first clause')
  assert.equal(shortTitle({ latest: { title: 'Make empty carts cost nothing' }, task: 'x' }), 'Make empty carts cost nothing')
  assert.ok(shortTitle({ task: 'word '.repeat(30) }).length <= 90 && shortTitle({ task: 'word '.repeat(30) }).endsWith('…'), 'a cut shows …')
  const P = plain(model(plainFx.stopped))
  assert.ok(!atRest(P).some(t => /Decide whether|Reviewer notes/.test(t)), 'the runner report is only in Technical details')
  assert.ok(P.happened.length && P.happened.every(x => !offending(x.t)), 'What happened is plain: ' + P.happened.map(x => x.t).filter(offending).join(' | '))
})

// ---------- session mode (D12, specs/session-agents/contract.md section 10) ----------
const SA = require('../viewer/app.js')
const apart = (M, W, st) => {
  const L = layoutGraph(M, W, st), bad = [], hit = (A, B) => A.x0 < B.x1 && B.x0 < A.x1 && A.y0 < B.y1 && B.y0 < A.y1
  for (const a of M.roles) for (const b of M.roles) if (a < b) {
    if (Math.hypot(L.pos[a].x - L.pos[b].x, L.pos[a].y - L.pos[b].y) < L.keep(a) + L.keep(b)) bad.push(`${a} x ${b}`)
    if (hit(L.labBox(a), L.labBox(b))) bad.push(`${a} label x ${b} label`)
  }
  return bad
}
test('Session graph: a custom graph with a kind the viewer does not know draws every node once, apart, under its own label', () => {
  const M = model(fixture('s-custom-graph')), ids = ['designer', 'builder', 'tester', 'a11y']
  for (const id of ids) assert.equal(M.roles.filter(r => r === id).length, 1, id)
  assert.deepEqual(M.roles.filter(r => !ids.includes(r)), ['planner', 'checks', 'reviewer', 'codex-review'], 'the fixed gates and nothing else')
  assert.deepEqual(edges(M).filter(e => e.endsWith(':plan')).slice(0, 6), ['planner>designer:plan', 'designer>builder:plan', 'planner>tester:plan', 'builder>a11y:plan', 'tester>checks:plan', 'a11y>checks:plan'])
  assert.equal(TYPE['accessibility-check'], undefined); assert.equal(agentName(M, 'a11y'), 'Accessibility checker'); assert.equal(agentName(M, 'designer'), 'Visual designer')
  for (const [W, st] of [[1005, false], [700, false], [390, true]]) assert.deepEqual(apart(M, W, st), [], `@${W}`)
})
test('Session graph: the two built-in shapes as graph files draw exactly the lines they drew before', () => {
  const spec = (nodes) => ({ ...base, run: 'session', graph: 'x', graphSpec: { id: 'x', label: 'X', source: 'built-in', nodes, gates: [] } })
  const std = model([spec([{ id: 'builder', kind: 'builder', label: 'Builder', paths: ['src'], after: [] }, { id: 'tester', kind: 'tester', label: 'Tester', paths: ['test'], after: [] }])])
  assert.deepEqual(edges(std), edges(model([base])))
  const inv = model([spec([{ id: 'investigator', kind: 'investigator', label: 'Investigator', paths: [], after: [] }, { id: 'builder', kind: 'builder', label: 'Builder', paths: ['src'], after: ['investigator'] }, { id: 'tester', kind: 'tester', label: 'Tester', paths: ['test'], after: ['investigator'] }])])
  assert.deepEqual(edges(inv), edges(model([{ ...base, graph: 'investigate-first' }])))
  assert.deepEqual(inv.roles, model([{ ...base, graph: 'investigate-first' }]).roles)
})
test('Session graph: each agent node carries its real session name and state, and its panel says how to open it', () => {
  const M = model(fixture('s-custom-graph'))
  assert.equal(SA.sessionOf(M, 'builder'), 'VL Site with visuals: Builder'); assert.equal(SA.sessionOf(M, 'a11y'), '', 'no name before the agent registers')
  assert.deepEqual([M.status.builder, nodeWord(M, 'builder'), M.status.designer, nodeWord(M, 'designer')], ['working', 'Working', 'done', 'Done'])
  const L = layoutGraph(M, 1005, false), M0 = { ...M, node: {} }, L0 = layoutGraph(M0, 1005, false)
  assert.ok(L.labBox('builder').y1 - L.labBox('builder').y0 > L0.labBox('builder').y1 - L0.labBox('builder').y0, 'the name line is part of the label box')
  assert.ok(appSrc.includes("el('span', { class: 'sess' }, lab, sessionOf(M, r))"), 'the label draws the session name')
  assert.ok(appSrc.includes("el('p', { class: 'session' }, d, sessionOf(M, r)); el('p', {}, d, SESSION_LINE)"), 'the panel names the session and how to open it')
  assert.equal(SA.SESSION_LINE, 'You can open this session in the Claude app sidebar to read it or talk to it.')
  const S = model(fixture('s-standard-session'))
  assert.equal(SA.sessionOf(S, 'reviewer'), 'VL Standard: Reviewer'); assert.equal(nodeWord(S, 'you'), 'Your turn')
})
test('Session graph: helper points are exactly the helper records, never the plan\'s helper count', () => {
  for (const fx of ['s-custom-graph', 's-standard-session']) {
    const ev = fixture(fx), M = model(ev), L = layoutGraph(M, 1005, false)
    for (const r of M.roles) {
      const want = [...new Set(ev.filter(e => e.kind === 'helper' && e.node === r && /^(started|finished)$/.test(e.state)).map(e => e.helper))]
      const o = orbitOf(L, r); assert.deepEqual(o ? o.sc.map(x => x.id) : [], want, `${fx} ${r}`)
    }
  }
  const S = model(fixture('s-standard-session')); assert.match(S.helperNone.tester, /nothing wide/); assert.equal(orbitOf(layoutGraph(S, 1005, false), 'tester'), null)
  assert.deepEqual(model(fixture('s-custom-graph')).scouts.builder.map(x => x.status), ['working', 'working'])
})
test('Session graph: the run mode is said plainly; background mode says its agents cannot be opened', () => {
  assert.equal(SA.BACKGROUND_LINE, 'Background mode: these agents cannot be opened.')
  assert.equal(sessionView(model(fixture('j-team'))).run + '.', SA.BACKGROUND_LINE)
  assert.match(sessionView(model(fixture('s-custom-graph'))).run, /^Session mode/)
  for (const fx of ['s-custom-graph', 's-standard-session']) { const P = plain(model(fixture(fx))); assert.ok(!atRest(P).concat(P.happened.map(x => x.t)).some(offending), fx + ': ' + atRest(P).concat(P.happened.map(x => x.t)).filter(offending).join(' | ')) }
})
// Codex review sa-viewer-1: each confirmed mistake as a check
test('Session graph review fixes: wide parallel fits a phone, kind beats id, bans fail the tests, held findings kept, nothing drawn without a record', () => {
  const g = (nodes, extra = []) => model([{ ...base, run: 'session', graph: 'x', graphSpec: { id: 'x', label: 'X', nodes } }, { kind: 'approved', revision: 1, run: 'session' }, ...extra])
  const four = g(['a', 'b', 'c', 'd'].map(id => ({ id, kind: 'researcher', label: 'R ' + id, paths: [], after: [] })))
  const L = layoutGraph(four, 390, true); for (const r of four.roles) assert.ok(L.pos[r].x - L.rad(r) >= 0 && L.pos[r].x + L.rad(r) <= 390, r + ' on screen')
  assert.deepEqual(['a', 'b', 'c', 'd'].map(r => [L.side(r), L.labBox(r).x0 >= 0 && L.labBox(r).x1 <= 390]), Array(4).fill(['below', true])); assert.deepEqual(apart(four, 390, true), [])
  // round 2: a helper's finish keeps its job; a stall's id never reads as an Object method; a broken rule fails the tests only once they ran
  const hj = g([{ id: 'builder', kind: 'builder', label: 'Builder', paths: ['src'], after: [] }], [{ kind: 'helper', node: 'builder', helper: 'h', state: 'started', job: 'Read the cart.' }, { kind: 'helper', node: 'builder', helper: 'h', state: 'finished', job: 'Two callers.', text: 'Two callers.' }])
  assert.deepEqual([hj.scouts.builder[0].text, hj.scouts.builder[0].result], ['Read the cart.', 'Two callers.'])
  assert.doesNotThrow(() => model([{ kind: 'stalled', role: 'constructor', attempt: 1 }]))
  const bf = g([{ id: 'builder', kind: 'builder', label: 'Builder', paths: ['src'], after: [] }], [{ kind: 'gate', gate: 'checks', state: 'running' }, { kind: 'gate', gate: 'bans', state: 'fail' }])
  assert.equal(bf.status.checks, 'working'); assert.equal(model([...bf.events, { kind: 'gate', gate: 'checks', state: 'pass' }]).status.checks, 'failed')
  const named = g([{ id: 'maker', kind: 'tester', label: 'Cart checker', paths: ['t'], after: [] }], [{ kind: 'node', node: 'maker', state: 'working', session: 's' }]); assert.equal(plain(named).now, 'The Cart checker is writing tests.')
  const swap = g([{ id: 'builder', kind: 'tester', label: 'Checker', paths: ['t'], after: [] }]); assert.equal(layoutGraph(swap, 1005, false).symbol('builder'), layoutGraph(model([base]), 1005, false).symbol('tester'))
  const odd = g([{ id: 'constructor', kind: 'constructor', label: 'C', paths: [], after: [] }, { id: 'maker', kind: 'constructor', label: 'M', paths: ['src'], after: [] }], [{ kind: 'node', node: 'maker', state: 'working', session: 'VL X: M' }])
  assert.ok(!odd.roles.includes('constructor')); assert.match(plain(odd).now, /The M is working/)
  assert.deepEqual(g([]).roles, ['planner'], 'a session graph with no usable node never falls back to the old shapes')
  const custom = model(fixture('s-custom-graph')); assert.ok(edges(custom).includes('checks>builder:revise'), 'a failed test goes back to the maker')
  const bans = g([{ id: 'builder', kind: 'builder', label: 'Builder', paths: ['src'], after: [] }], [{ kind: 'gate', gate: 'checks', state: 'pass' }, { kind: 'gate', gate: 'bans', state: 'fail', findings: ['x'] }, { kind: 'gate', gate: 'checks', state: 'odd' }])
  assert.equal(bans.status.checks, 'failed'); assert.equal(plain(bans).happened.filter(x => x.t === 'Your tests passed.').length, 1, 'an unknown gate state says nothing')
  const held = g([{ id: 'builder', kind: 'builder', label: 'Builder', paths: ['src'], after: [] }], [{ kind: 'review', node: 'builder', state: 'held', findings: ['src/a.js:1 - x'] }])
  assert.deepEqual([held.peer.builder.held, held.peer.builder.findings], [true, ['src/a.js:1 - x']])
  const skip = model(fixture('s-standard-session').filter(e => !(e.kind === 'gate' && e.gate === 'final-review')).concat([{ kind: 'review', node: 'final-review', state: 'unavailable', text: 'no CLI' }]))
  assert.equal(skip.edgeState['reviewer>codex-review'], undefined, 'a review that never ran is not a line crossed')
  const quiet = g([{ id: 'designer', kind: 'visual-design', label: 'Visual designer', paths: ['a'], after: [] }], [{ kind: 'node', node: 'designer', state: 'working', session: 's' }, { kind: 'stalled', node: 'designer', role: 'designer', attempt: 1, text: 'quiet' }])
  assert.match(plain(quiet).now, /The Visual designer has gone quiet/)
  const back = model([...quiet.events, { kind: 'node', node: 'designer', state: 'done', session: 's' }]); assert.equal(back.stall, null)
  const fix = g([{ id: 'builder', kind: 'builder', label: 'Builder', paths: ['src'], after: [] }], [{ kind: 'node', node: 'builder', state: 'fixing', session: 's' }]); assert.equal(plain(fix).now, 'The Builder is fixing what was found.')
  const rev = g([{ id: 'tester', kind: 'tester', label: 'Tester', paths: ['t'], after: [] }], [{ kind: 'node', node: 'tester', state: 'reviewing', session: 's' }]); assert.match(plain(rev).now, /reviewing the Tester's work/)
  const ended = g([{ id: 'builder', kind: 'builder', label: 'Builder', paths: ['src'], after: [] }], [{ kind: 'node', node: 'builder', state: 'working', session: 's', utc: '2026-11-30T10:00:00Z' }, { kind: 'helper', node: 'builder', helper: 'h', state: 'started' }, { kind: 'end', status: 'STOP', text: 'Stopped.', utc: '2026-11-30T10:05:00Z' }])
  assert.equal(ended.scouts.builder[0].status, 'stopped'); assert.deepEqual(ended.intervals.map(x => [x.until, x.open]), [['2026-11-30T10:05:00Z', false]])
  assert.match(plain(model(fixture('s-standard-session'))).plan.team.join(' '), /Builder: 1 helper, and its work gets a second review/)
  // Backlog 21: the plan shows its time budget and the last similar run's time.
  assert.match(plain(model(fixture('s-standard-session').map(e => e.kind === 'proposal' ? { ...e, budget: { minutes: 30, source: 'computed', lastRun: { minutes: 60 } } } : e))).plan.team.join(' '), /Time budget: 30 minutes; the last similar run took 60 minutes/)
})
test('Session graph: a real session-mode run from the controller suite draws its graph, sessions and helpers', () => {
  const ev = fixture('s-real-run1'), M = model(ev), spec = ev.filter(e => e.kind === 'proposal').pop().graphSpec
  assert.deepEqual(M.roles.filter(r => spec.nodes.some(n => n.id === r)), spec.nodes.map(n => n.id))
  for (const r of M.roles) { const s = ev.filter(e => e.kind === 'node' && e.node === r && e.session).pop(); assert.equal(SA.sessionOf(M, r), s ? s.session : '', r) }
  const L = layoutGraph(M, 1005, false)
  for (const r of M.roles) { const o = orbitOf(L, r); assert.deepEqual(o ? o.sc.map(x => x.id) : [], [...new Set(ev.filter(e => e.kind === 'helper' && e.node === r && e.state !== 'none').map(e => e.helper))], r) }
  assert.equal(nodeWord(M, 'planner'), 'Done', 'the orchestrator planned it; no planner events in session mode')
  // opened at Approve but not sent its go: drawn as not started (no word), its session name already known
  const early = model(ev.slice(0, ev.findIndex(e => e.kind === 'node' && e.node === 'builder' && e.go === true)))
  assert.deepEqual([early.status.builder, nodeWord(early, 'builder'), SA.sessionOf(early, 'builder'), SA.sessionOf(early, 'reviewer')], ['idle', '', 'VL builder', 'VL reviewer'])
  assert.equal(early.edgeState['designer>builder'], undefined, 'no line crossed before the go')
  assert.deepEqual(apart(M, 1005, false), []); assert.deepEqual(apart(M, 390, true), [])
})
test('Held (F1, F3): a held run never reads as passed on the card, the end mark or the line to You; it says what is held', () => {
  const ev = fixture('s-held-session'), M = model(ev), P = plain(M), passedWords = /\b(Everything passed|Everything that ran passed|It passed|tests and reviews passed)\b/
  assert.equal(P.heading, 'Held for you to check'); assert.equal(P.now, '1 review point left open: Tester (1).'); assert.deepEqual(P.extra, ["The second review didn't run: it ran out of time."])
  assert.ok(!atRest(P).some(t => passedWords.test(t)), atRest(P).join(' | '))
  assert.ok(!P.happened.some(x => passedWords.test(x.t) || /^Passed\./.test(x.t)), P.happened.map(x => x.t).join(' | '))
  assert.ok(!atRest(P).concat(P.happened.map(x => x.t)).some(offending), atRest(P).concat(P.happened.map(x => x.t)).filter(offending).join(' | '))
  const checking = plain(model(ev.slice(0, ev.findIndex(e => e.kind === 'owner')))); assert.equal(checking.heading, 'Checking it against your request'); assert.ok(!passedWords.test(checking.now))
  // a node's latest review held is enough, even with a plain PASS end
  const review = plain(model(fixture('s-standard-session').map(e => e.kind === 'review' && e.node === 'tester' ? { ...e, state: 'held', findings: ['x'] } : e))); assert.equal(review.heading, 'Held for you to check'); assert.equal(review.now, '1 review point left open: Tester (1).')
  assert.ok(appSrc.includes("M.held && /^(PASS|HELD)$/.test(M.outcome.status) ? 'Held'") && appSrc.includes("M.held ? 'Held for you to check.'"), 'the end mark and the line to You say Held')
  assert.equal(plain(model(fixture('s-standard-session'))).heading, 'Ready for you to check', 'a clean run is unchanged')
})
test('Held, real run 2 from the controller suite: held card in plain words; a reviewer stall reads the session way', () => {
  const ev = fixture('s-real-run2-held'), M = model(ev), P = plain(M)
  assert.equal(P.heading, 'Held for you to check'); assert.equal(P.now, '1 review point left open: Tester (1).')
  // fix round 2: a gap the request check could not close is held too; a stale review does not count
  const gap = 'Held for the owner: the orchestrator found a gap it could not close in 2 fixes: no total for a missing cart. Also: the final Codex review did not run (x).'
  const G = plain(model(fixture('s-standard-session').map(e => e.kind === 'owner' ? { ...e, held: gap, text: gap } : e)))
  assert.equal(G.now, "The final review didn't run. Your request isn't fully met after 2 tries.")
  const st = model([...fixture('s-standard-session').slice(0, 8), { kind: 'review', node: 'builder', state: 'stale', findings: [] }])
  assert.deepEqual([st.peer.builder.status, st.peer.builder.fixes], ['findings', 1]); assert.equal(plain(st).happened.pop().t, "The review of the Builder's work didn't count: files changed while it was reading them.")
  assert.ok(!atRest(P).some(t => /\b(Everything passed|It passed)\b|VIBE_|Codex/.test(t)), atRest(P).join(' | '))
  assert.ok(!P.happened.some(x => /the run stopped/.test(x.t)), 'a session stall never claims the run stopped')
  assert.ok(!P.happened.some(x => /VIBE_|Codex|intent check/.test(x.t)), 'the held log entry is said plainly: ' + P.happened.map(x => x.t).filter(t => /VIBE_|Codex|intent check/.test(t)).join(' | '))
  // the You panel (Your reviews) on a held run: Codex check on F1/F3, viewer/app.js "It passed and waited for you."
  assert.ok(appSrc.includes("o.state === 'waiting' ? (o.held ? 'It waited for you, with something left for you to judge. ' + heldPlain(o.held) : 'It passed and waited for you.')"))
  assert.deepEqual([SA.sessionOf(M, 'tester'), nodeWord(M, 'codex-review')], ['VL tester 2', 'Skipped'])
  assert.deepEqual(apart(M, 1005, false), []); assert.deepEqual(apart(M, 390, true), [])
})
test('Defect K: review notes reach the owner\'s panel as "Noticed, not acted on", closed, never as findings', () => {
  const ev = fixture('s-real-run1'), M = model(ev)
  assert.deepEqual(M.noticed, ['inputs above 1e308 are not covered'])
  assert.ok(appSrc.includes("const x = el('details', { class: 'noticed' }, d); el('summary', {}, x, `Noticed, not acted on (${M.noticed.length})`)"), 'a closed <details> in the You panel')
  assert.ok(!plain(M).happened.some(x => /1e308/.test(x.t)) && !Object.values(M.peer).some(v => v.status === 'findings' && /1e308/.test(v.text)), 'a note is not a finding')
  assert.deepEqual(model(fixture('s-standard-session')).noticed, [], 'no notes, no section')
})
test('Real trial 1 (owner-started run): three agents, two held findings in plain words, notes kept apart', () => {
  const ev = fixture('s-real-trial1'), M = model(ev), P = plain(M)
  assert.deepEqual(M.roles, ['planner', 'builder', 'tester', 'docs-writer', 'checks', 'reviewer', 'codex-review', 'you'])
  for (const r of ['builder', 'tester', 'docs-writer', 'reviewer']) assert.equal(SA.sessionOf(M, r), ev.filter(e => e.kind === 'node' && e.node === r && e.session).pop().session)
  const L = layoutGraph(M, 1005, false); for (const r of ['builder', 'tester', 'docs-writer']) assert.deepEqual(orbitOf(L, r).sc.map(x => x.id), ['h1'])
  assert.equal(P.heading, 'Held for you to check')
  // R20: at rest only how many review points were left open and for whom, inside the 45-word budget; the finding text is behind a click
  assert.equal(P.now, '2 review points left open: Tester (1), Docs writer (review unreadable).')
  const FX = new Set(['Vibe Loop', 'Say this in your chat', 'Type it in the chat where you asked for this. This window only shows progress.']), words = atRest(P).filter(x => !FX.has(x)).join(' ').split(/\s+/).filter(Boolean).length
  assert.ok(words <= 45, words + ' words at rest')
  assert.ok(appSrc.includes("'It waited for you, with something left for you to judge. ' + heldPlain(o.held)") && M.peer.tester.findings.some(x => /convert\.test\.js:\d+/.test(x)), 'the full text is in the You panel; file and line in the agent panel')
  assert.ok(!atRest(P).some(t => /\b(Everything passed|It passed)\b|Codex|REVISE|FINDING|\.md\b/.test(t)), atRest(P).join(' | '))
  assert.equal(M.noticed.length, 4); assert.deepEqual(apart(M, 1005, false), []); assert.deepEqual(apart(M, 390, true), [])
})

console.log(`${passed} viewer UI checks passed`)

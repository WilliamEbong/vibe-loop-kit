'use strict'
// Vibe Loop viewer. Every mark on screen comes from one record in events.jsonl
// (see docs/EVENT-CONTRACT.md); nothing is drawn for decoration.

const LABEL = { you: 'You', planner: 'Planner', investigator: 'Investigator', specialist: 'Specialist', builder: 'Builder', tester: 'Tester', checks: 'Project tests', reviewer: 'Reviewer', 'codex-review': 'Second review' }
const ALIAS = { plan: 'planner', investigate: 'investigator', build: 'builder', test: 'tester', check: 'checks', review: 'reviewer', runner: 'checks' }
const role = v => { const id = String(v || '').toLowerCase().replace(/^vibe-/, ''); return Object.prototype.hasOwnProperty.call(ALIAS, id) ? ALIAS[id] : id }
const name = r => LABEL[r] || r
// Role identity by purpose (linework v3). Hue marks the group, symbol and size the member; state never
// changes these. Planner: largest, blue hexagon. Builder (rounded square, makes) and tester (circle,
// verifies): green peers. Investigator (diamond) and specialist (triangle): small cyan consultants.
// Checks: a slate bar, a gate the work passes through. Reviewer and Codex review: violet octagons,
// independent judges after the gate. Lines use white-grey, a colour no role has.
const TYPE = {
  planner: { hue: '#4a64ff', sym: 'hex', r: 8 }, investigator: { hue: '#22d3ee', sym: 'diamond', r: 5.5 }, specialist: { hue: '#22d3ee', sym: 'tri', r: 5.5 },
  builder: { hue: '#4ade80', sym: 'square', r: 6.5 }, tester: { hue: '#4ade80', sym: 'circle', r: 6.5 }, checks: { hue: '#6b7a90', sym: 'gate', r: 7 },
  reviewer: { hue: '#14b8a6', sym: 'oct', r: 8 }, 'codex-review': { hue: '#14b8a6', sym: 'oct', r: 6.5 },
  // the owner is not an agent: a warm capsule, the one mark outside the blue-green agent palette
  you: { hue: '#f5b544', sym: 'capsule', r: 7 } }
// a graph node of a kind the viewer has no symbol for is drawn as a maker (the Builder's symbol); its own label names it
const own = (o, k) => Object.prototype.hasOwnProperty.call(o, k)
const ty = (r, M) => M && M.kinds && own(M.kinds, r) ? (own(TYPE, M.kinds[r]) ? TYPE[M.kinds[r]] : TYPE.builder) : own(TYPE, r) ? TYPE[r] : { hue: '#2ec4e6', sym: 'circle', r: 12 }
const STATUS = { working: 'Working', done: 'Finished', idle: 'Not started', planned: 'Planned', failed: 'Failed', waiting: 'Waiting', stopped: 'Stopped while working' }
// the final Codex review is the overall review (contract A15)
const roleName = (M, r) => agentName(M, r)
const roleWord = (M, r) => nodeWord(M, r)
const poly = (k, rad, rot) => Array.from({ length: k }, (_, i) => { const a = rot + i * 2 * Math.PI / k; return (i ? 'L' : 'M') + (rad * Math.cos(a)).toFixed(2) + ',' + (rad * Math.sin(a)).toFixed(2) }).join('') + 'Z'
// One decision for the whole page: wide only when each route column gets at least 140 px beside a 340 px rail.
const layoutMode = (width, columns) => (width - 420 - 140) / Math.max(1, columns - 1) >= 130 ? 'wide' : 'stack'
const FIELDS = { task: 'task', graph: 'graph', workOrder: 'work order', allowSpecialist: 'specialist consultation', reason: 'rationale', builder: 'builder brief', tester: 'tester brief', reviewer: 'reviewer brief', text: 'acceptance criteria', graphSpec: 'agents' }

// Edges the runner can perform for an approved route (codex/run.ps1). kind: plan | optional | revise.
function topology(p, handoffs) {
  const inv = p.graph === 'investigate-first', src = inv ? 'investigator' : 'planner', order = p.workOrder || 'parallel'
  const spec = inv && p.allowSpecialist === true
  const consulted = handoffs.some(h => h.to === 'specialist'), skipped = spec && handoffs.some(h => h.from === src && h.to === 'builder')
  const E = []
  const add = (a, b, kind) => { if (!E.some(e => e[0] === a && e[1] === b)) E.push([a, b, kind]) }
  if (inv) add('planner', 'investigator', 'plan')
  if (spec && !skipped) { add(src, 'specialist', consulted ? 'plan' : 'optional'); add('specialist', 'builder', consulted ? 'plan' : 'optional') }
  if (!spec || !consulted) add(src, 'builder', spec && !skipped ? 'optional' : 'plan')
  if (order === 'test-first') { add(src, 'tester', 'plan'); add('tester', 'builder', 'plan') }
  else if (order === 'build-first') { add('builder', 'tester', 'plan'); add(src, 'tester', 'plan') }
  else add(src, 'tester', 'plan')
  add('builder', 'checks', 'plan'); add('tester', 'checks', 'plan'); add('checks', 'reviewer', 'plan'); add('checks', 'builder', 'revise')
  // contract A9: an independent reviewer process after the reviewer
  add('reviewer', 'codex-review', 'plan')
  // a handoff the runner actually made is always drawn, even if the plan did not name it (review revisions)
  // 'extra': a real handoff outside the planned route (review returns); drawn, but never used for layout depth
  for (const h of handoffs) if (LABEL[h.from] && LABEL[h.to]) add(h.from, h.to, 'extra')
  return E
}
// Session mode (contract section 2): the graph file's nodes in its own order. A node with no `after` starts
// from the Planner; a node nothing follows feeds the checks; then the fixed gates. A failed check goes back
// to the first node that owns files (the built-in shapes: the Builder).
function graphEdges(G) {
  const ids = G.nodes.map(n => n.id), E = [], add = (a, b, kind) => E.push([a, b, kind])
  for (const n of G.nodes) { const up = (Array.isArray(n.after) ? n.after : []).filter(a => ids.includes(a)); if (up.length) up.forEach(a => add(a, n.id, 'plan')); else add('planner', n.id, 'plan') }
  for (const id of ids) if (!G.nodes.some(n => Array.isArray(n.after) && n.after.includes(id))) add(id, 'checks', 'plan')
  const fixer = (G.nodes.find(n => n.kind === 'builder') || G.nodes.find(n => Array.isArray(n.paths) && n.paths.length) || G.nodes[0]).id
  add('checks', 'reviewer', 'plan'); add('checks', fixer, 'revise'); add('reviewer', 'codex-review', 'plan')
  return E
}
const GATE = { checks: 'checks', reviewer: 'reviewer', 'final-review': 'codex-review' }
// the session behind a node (contract section 10), '' until the agent registers it
const sessionOf = (M, r) => (M.node && M.node[r] && M.node[r].session) || ''
const SESSION_LINE = 'You can open this session in the Claude app sidebar to read it or talk to it.'
const BACKGROUND_LINE = 'Background mode: these agents cannot be opened.'

function model(events) {
  const M = { noticed: [], intent: null, beat: null, stall: null, demo: '', scouts: {}, peer: {}, phaseText: {}, finalReview: false, log: [], notes: [], learned: [], owners: [], owner: null, endReview: '', models: {}, stopText: {}, proposals: [], transfers: [], status: {}, waitText: {}, waitAt: {}, doneAt: {}, briefs: {}, records: [], timed: [], outcome: null, started: false, failed: {}, spec: null, kinds: {}, labels: {}, jobs: {}, node: {}, helperNone: {} }
  const acts = []   // session mode: when a node or gate started and stopped working (timeline bars)
  const trans = (r, on, e, i) => acts.push({ r, on, utc: e.utc || '', i })
  let latest = null, approved = null, route = null
  events.forEach((e, i) => {
    if (!e || typeof e !== 'object') return
    const r = role(e.role), text = typeof e.text === 'string' ? e.text : ''
    const rec = (who, kind, label, output) => M.records.push({ role: who, kind, label, utc: e.utc || '', i, output })
    // contract A15: a lead's scouts (read-only helpers) and the independent review of its work, both under the lead
    const lead = role(e.lead)
    if ((e.kind === 'working' || e.kind === 'done') && LABEL[lead] && (e.process === 'subagent' || e.process === 'review')) {
      if (e.kind === 'done' && M.stall && M.stall.id === r) M.stall = null
      if (e.process === 'subagent') {
        const S = M.scouts[lead] = M.scouts[lead] || []; let sc = S.find(x => x.id === r)
        if (!sc) S.push(sc = { id: r, n: S.length + 1, model: '', text: '', result: '' })
        sc.status = e.kind === 'working' ? 'working' : /^(failed|error|stop)$/i.test(e.status || '') ? 'failed' : 'done'; if (e.model) sc.model = String(e.model)
        if (text && e.kind === 'working') sc.text = text
        if (e.kind === 'done') { const t = /^Completed in (\d+(?:\.\d+)?)\s*s\.?$/i.exec(text); sc.took = t ? +t[1] : 0; sc.result = t ? '' : text }
        rec(lead, 'scout', `Scout ${sc.n} ${e.kind === 'working' ? 'started' : 'finished'}. ${text}`, e.kind === 'done')
      } else {
        const v = M.peer[lead] = M.peer[lead] || { fixes: 0, status: '', text: '' }
        v.status = e.kind === 'working' ? 'working' : e.status === 'findings' || e.status === 'skipped' ? e.status : 'pass'; if (e.kind === 'done') v.text = text
        rec(lead, 'review', e.kind === 'working' ? 'Review of its work started.' : v.status === 'skipped' ? 'Review of its work skipped: ' + text : v.status === 'findings' ? 'Review of its work found problems. ' + text : 'Review of its work passed.', e.kind === 'done')
      }
      return
    }
    // the review's findings go back to the lead: one fix round each
    if (e.kind === 'handoff' && /-review$/.test(role(e.from)) && role(e.from) !== 'codex-review' && LABEL[role(e.to)]) { const v = M.peer[role(e.to)] = M.peer[role(e.to)] || { fixes: 0, status: '', text: '' }; v.fixes++; return }
    if (r === 'codex-review' && e.final) M.finalReview = true
    switch (e.kind) {
      case 'proposal':
        // a proposal after an ended run (the owner sent it back) starts a new planning round
        if (M.outcome) { M.outcome = null; M.intent = null; M.started = false; M.status = {}; M.waitText = {}; M.stopText = {}; M.failed = {}; M.endReview = ''; M.scouts = {}; M.peer = {}; M.node = {}; M.helperNone = {} }
        // node ids the viewer already uses for itself or a gate are left out rather than drawn twice
        const gn = e.run === 'session' && e.graphSpec && Array.isArray(e.graphSpec.nodes) ? e.graphSpec.nodes.filter(n => n && typeof n.id === 'string' && n.id && !['planner', 'you', 'codex-review', 'checks', 'reviewer'].includes(n.id) && !(n.id in Object.prototype)) : []
        M.spec = e.run === 'session' ? { ...(e.graphSpec || {}), nodes: gn } : null; M.kinds = {}; M.labels = {}; M.jobs = {}
        if (M.spec) for (const n of M.spec.nodes) if (n && typeof n.id === 'string') { M.kinds[n.id] = String(n.kind || 'builder'); M.labels[n.id] = String(n.label || name(n.id)).slice(0, 40); if (n.job) M.jobs[n.id] = String(n.job) }
        if (M.spec && M.spec.reviewer && M.spec.reviewer.job) M.jobs.reviewer = String(M.spec.reviewer.job)
        // session mode: the orchestrator chat is the Planner; a proposal is its finished plan (no planner events are written)
        if (M.spec && M.status.planner !== 'working') M.status.planner = 'done'
        latest = e; M.proposals.push(e); rec('planner', 'revision', 'Revision ' + e.revision + ' proposed', true)
        break
      case 'approved': approved = e; if (e.run === 'session') { if (M.outcome) { M.outcome = null; M.status = {}; M.waitText = {}; M.stopText = {}; M.failed = {} } M.started = true } rec('planner', 'approval', 'Revision ' + e.revision + ' approved', false); break
      case 'start': if (M.outcome) { M.outcome = null; M.status = {}; M.waitText = {}; M.stopText = {}; M.failed = {} } M.started = true; break
      case 'route': route = e; if (M.status.planner !== 'working') M.status.planner = 'done'; break
      case 'working':
        if (!LABEL[r]) return
        M.status[r] = 'working'; delete M.waitText[r]; delete M.failed[r]; delete M.stopText[r]
        M.phaseText[r] = e.phase === 'plan' ? 'Planning its work' : e.phase === 'fix' ? 'Fixing what its review found' : ''
        if (typeof e.model === 'string' && e.model) M.models[r] = e.model
        if (text) M.briefs[r] = text
        rec(r, 'start', name(r) + ' started. ' + text, false)
        break
      case 'waiting':
        if (!LABEL[r]) return
        M.status[r] = 'waiting'; M.waitText[r] = text; M.waitAt[r] = i; rec(r, 'wait', name(r) + ' waiting. ' + text, false)
        break
      case 'done': {
        if (M.stall && M.stall.r === r && !M.stall.part) M.stall = null
        if (!LABEL[r]) return
        delete M.waitText[r]
        // a lead's plan step (phase plan) is not its work: it stays at work while its helpers look things up,
        // until its main call or fix call finishes (live Claude run, attempt 2)
        if (e.phase === 'plan' && e.status !== 'STOP') { M.status[r] = 'working'; M.phaseText[r] = 'Helpers working'; rec(r, 'start', name(r) + ' planned its work. ' + text, false); break }
        // the runner closes unfinished roles with status STOP before `end`: stopped, not finished
        if (e.status === 'STOP') { M.status[r] = 'stopped'; M.stopText[r] = text; rec(r, 'stop', name(r) + '. ' + text, false); break }
        // contract A9: a skipped independent review never counts as having run
        if (e.status === 'skipped') { M.status[r] = 'skipped'; M.stopText[r] = 'Skipped: ' + (text || 'no reason given'); rec(r, 'skip', name(r) + ' skipped. ' + text, false); break }
        if (e.status === 'findings') { const n = /\d+/.exec(text); M.stopText[r] = 'Findings: ' + (n ? n[0] : 'see text') }
        if (e.status === 'pass') M.stopText[r] = 'Passed'
        const bad = r === 'checks' && /exited\s+(?!0\b)-?\d+/.test(text)
        M.status[r] = 'done'; M.doneAt[r] = i; if (bad) M.failed[r] = text; else if (r === 'checks') delete M.failed[r]
        rec(r, bad ? 'fail' : 'result', name(r) + (bad ? ' failed. ' : ' finished. ') + text, true)
        break
      }
      case 'handoff': {
        const from = role(e.from), to = role(e.to)
        if (!LABEL[from] || !LABEL[to]) return
        M.transfers.push({ from, to, text, utc: e.utc || '', i })
        rec(from, 'sent', 'Handed to ' + name(to) + '. ' + text, true)
        break
      }
      case 'note': {
        // contract A8: where a note was filed, or that it was not
        const scope = e.scope === 'global' ? 'global notes' : 'project notes'
        const title = e.state === 'refused' ? 'Note not filed' : `Note filed: ${e.id || 'no id'} (${scope}, ${e.state || 'observed'})`
        M.notes.push({ title, text, utc: e.utc || '', i })
        // contract A11: what the run learned, in plain words; an id only when the owner has to act on it
        const where = e.scope === 'global' ? 'global notes' : 'project lessons', from = { agent: 'an agent', reviewer: 'the reviewer', codex: 'Codex review', check: 'a check', owner: 'you' }[e.source] || ''
        const ask = e.needsOwner || e.state === 'proposed'
        M.learned.push(e.state === 'refused' ? { b: 'Not filed', t: text, utc: e.utc || '' } : { b: (ask ? 'Proposed for ' : 'Filed in ') + where + (from ? ', from ' + from : ''), t: text + (ask && e.id ? ` To keep it, say "approve ${e.id}".` : ''), ask, utc: e.utc || '' })
        break
      }
      case 'demo':
        // contract A16: a replay of a recorded run; a header label, never an activity line
        M.demo = text.slice(0, 200) || 'Demo: a replay of a recorded run. No AI is running.'
        break
      case 'log':
        // contract A14: one line of the session log (plan, decision, done, failed, tried, blocker, held, resume)
        M.log.push({ entry: String(e.entry || ''), text: text.slice(0, 300), utc: e.utc || '' })
        break
      case 'learned': {
        // contract A15: a test or ban the run learned; adopted ones are enforced from now on and can be undone
        const what = e.type === 'ban' ? 'ban' : 'test', st = e.state
        const proof = e.proof && e.proof.before && e.proof.after ? ` Proved: ${e.proof.before} before the fix, ${e.proof.after} after.` : ''
        const item = st === 'adopted' ? { b: 'Now enforced by a ' + what, t: text + proof + (e.id ? ` To undo: Undo -Item ${e.id}` : '') }
          : st === 'proposed' ? { b: 'Proposed ' + what, t: text + ' It needs your OK before it is enforced' + (e.id ? ` (${e.id}).` : '.'), ask: true }
          : st === 'note-only' ? { b: 'Kept as a note only', t: text }
          : st === 'quarantined' ? { b: 'Set aside, ' + what + ' gave different results on a rerun', t: text }
          : st === 'removed' ? { b: 'Removed ' + what, t: text } : null
        if (item) M.learned.push({ ...item, utc: e.utc || '' })
        break
      }
      case 'proposed-check':
        M.learned.push(e.state === 'not-possible' ? { b: 'No check possible', t: text, utc: e.utc || '' } : { b: 'Proposed check', t: text + '. It runs only after you confirm it in checks.json.', ask: true, utc: e.utc || '' })
        break
      case 'gap': {
        const passed = (Array.isArray(e.passed) ? e.passed : String(e.passed || '').split(/[,\s]+/)).filter(Boolean).map(g => ({ checks: 'the checks', reviewer: 'the reviewer', 'codex-review': 'Codex review' })[g] || g)
        const gate = g => ({ checks: 'the checks', bans: 'a ban', reviewer: 'the reviewer', 'codex-review': 'the overall review', 'final-review': 'the overall review', 'builder-review': "the review of Builder's work", 'tester-review': "the review of Tester's work", owner: 'you' })[g] || g
        const caught = e.caughtBy ? 'Caught by ' + gate(e.caughtBy) + (passed.length ? '; ' : '') : ''
        M.learned.push({ b: caught + (passed.length ? (caught ? 'missed by ' : 'Missed by ') + passed.map(x => x.startsWith('the ') || x === 'Codex review' ? x : gate(x)).join(', ') : caught ? '' : 'Missed by the gates') + (e.category ? ' (' + e.category + ')' : ''), t: text ? '"' + text + '"' : '', utc: e.utc || '' })
        break
      }
      case 'owner': {
        // contract A11: the owner's review after a pass: waiting, accepted, or sent back with their words
        const o = { state: e.state, revision: e.revision, text, held: typeof e.held === 'string' ? e.held.slice(0, 600) : '', passed: e.passed, proof: e.proof && typeof e.proof === 'object' ? e.proof : null, utc: e.utc || '', i }
        M.owners.push(o); M.owner = o
        if (e.proof && Array.isArray(e.proof.notes)) M.noticed = e.proof.notes.filter(x => typeof x === 'string' && x.trim()).slice(0, 20)
        rec('you', o.state === 'sent-back' ? 'fail' : o.state === 'accepted' ? 'result' : 'wait', o.state === 'sent-back' ? 'You sent revision ' + o.revision + ' back. ' + text : o.state === 'accepted' ? 'You accepted revision ' + o.revision + '.' : 'Revision ' + o.revision + ' passed and waits for your review.', o.state !== 'waiting')
        break
      }
      // contract A20: the server's heartbeat while live (last one wins); a stall stays until that agent finishes
      case 'heartbeat': M.beat = { agent: role(e.agent), age: Math.max(0, +e.ageSeconds || 0), beatAge: Number.isFinite(+e.beatAgeSeconds) ? +e.beatAgeSeconds : null }; return
      case 'stalled': {
        const w = typeof e.node === 'string' && (own(M.kinds, e.node) || (M.spec && e.node === 'reviewer')) ? { r: e.node, part: '', id: e.node, name: agentName(M, e.node) } : stallWho(e); if (!w) return
        M.stall = { ...w, attempt: +e.attempt === 2 ? 2 : 1, text }; rec(w.r, 'fail', stallLine(M.stall), false)
        break
      }
      // contract A21: after a pass, the result is checked against the request before you see it
      case 'intent': if (e.proof && Array.isArray(e.proof.notes)) M.noticed = e.proof.notes.filter(x => typeof x === 'string' && x.trim()).slice(0, 20)
        M.intent = { state: String(e.state || ''), text, held: typeof e.held === 'string' ? e.held.slice(0, 600) : '' }; break
      // contract section 10: a graph node's real session and state (the reviewer gate is a session too)
      case 'node': {
        const r = String(e.node || ''); if (!own(M.kinds, r) && r !== 'reviewer') return
        const s = String(e.state || ''), was = M.status[r] === 'working'
        M.node[r] = { state: s, session: String(e.session || '').slice(0, 120), hostId: String(e.hostId || ''), text, round: +e.round || 0 }
        M.status[r] = /^(working|reviewing|fixing)$/.test(s) ? 'working' : s === 'done' ? 'done' : s === 'opening' || s === 'stalled' ? 'waiting' : M.started ? 'idle' : 'planned'
        M.phaseText[r] = s === 'fixing' ? 'Fixing what was found' : ''
        if (M.stall && M.stall.r === r && s !== 'stalled') M.stall = null
        if (s === 'done') M.doneAt[r] = i
        if (was !== (M.status[r] === 'working')) trans(r, !was, e, i)
        rec(r, s === 'done' ? 'result' : 'start', agentName(M, r) + ': ' + s + '. ' + text, s === 'done')
        break
      }
      // helpers are drawn only from these records; "self-reported" is not drawn differently (the contract asks no difference)
      case 'helper': {
        const r = String(e.node || ''); if (!own(M.kinds, r) && r !== 'reviewer') return
        if (e.state === 'none') { M.helperNone[r] = text || 'No reason given.'; break }
        if (e.state !== 'started' && e.state !== 'finished') return
        const S = M.scouts[r] = M.scouts[r] || [], id = String(e.helper || ''); let sc = S.find(x => x.id === id)
        if (!sc) S.push(sc = { id, n: S.length + 1, model: '', text: '', result: '' })
        sc.status = e.state === 'started' ? 'working' : 'done'; if (e.model) sc.model = String(e.model)
        if (e.job && (e.state === 'started' || !sc.text)) sc.text = String(e.job); if (e.state === 'finished' && text) sc.result = text
        rec(r, 'scout', `Helper ${sc.n} ${e.state}. ${sc.text}`, e.state === 'finished')
        break
      }
      // a node's own Codex review, or the final review of the whole job
      case 'review': {
        const st = { running: 'working', pass: 'pass', revise: 'findings', stale: 'findings', held: 'findings', unavailable: 'skipped' }[e.state]; if (!st) return
        const n = Array.isArray(e.findings) ? e.findings.length : 0
        if (e.node === 'final-review') {
          const r = 'codex-review', was = M.status[r] === 'working'; M.finalReview = true
          M.status[r] = st === 'working' ? 'working' : st === 'skipped' ? 'skipped' : 'done'
          M.stopText[r] = st === 'pass' ? 'Passed' : st === 'findings' ? 'Findings: ' + n : st === 'skipped' ? 'Skipped: ' + (text || 'no reason given') : ''
          if (st !== 'working') M.doneAt[r] = i
          if (was !== (st === 'working')) trans(r, !was, e, i)
          rec(r, st === 'findings' ? 'fail' : 'result', 'Final review: ' + e.state + '. ' + text, st !== 'working')
          break
        }
        const r = String(e.node || ''); if (!own(M.kinds, r)) return
        const v = M.peer[r] = M.peer[r] || { fixes: 0, status: '', text: '' }
        if (e.state === 'revise' || e.state === 'stale') v.fixes++
        v.status = st; v.held = e.state === 'held'; if (st !== 'working') { v.text = text; v.findings = Array.isArray(e.findings) ? e.findings.slice(0, 20).map(x => String(x)) : [] }
        rec(r, 'review', st === 'working' ? 'Review of its work started.' : st === 'skipped' ? 'Review of its work did not run: ' + text : st === 'findings' ? 'Review of its work found problems. ' + text : 'Review of its work passed.', st !== 'working')
        break
      }
      // the fixed gates: checks, reviewer, final review (bans run inside the checks)
      case 'gate': {
        if (!/^(running|pass|fail|unavailable)$/.test(e.state)) return
        if (e.gate === 'bans') { if (e.state === 'fail') { M.bansFail = text || 'A project rule was broken'; rec('checks', 'fail', 'Project rules: fail. ' + text, true) } else if (e.state === 'pass') M.bansFail = ''; break }
        if (e.gate === 'checks' && e.state === 'running') M.bansFail = ''
        const r = GATE[e.gate]; if (!r) return
        const s = String(e.state || ''), was = M.status[r] === 'working', n = Array.isArray(e.findings) ? e.findings.length : 0
        if (r === 'codex-review') M.finalReview = true
        M.status[r] = s === 'running' ? 'working' : s === 'unavailable' ? 'skipped' : 'done'
        delete M.failed[r]
        if (s === 'fail' && r === 'checks') M.failed[r] = text || 'Tests failed'
        M.stopText[r] = s === 'pass' ? 'Passed' : s === 'fail' ? 'Findings: ' + n : s === 'unavailable' ? 'Skipped: ' + (text || 'no reason given') : ''
        if (s !== 'running') M.doneAt[r] = i
        if (was !== (s === 'running')) trans(r, !was, e, i)
        rec(r, s === 'fail' ? 'fail' : 'result', agentName(M, r) + ': ' + s + '. ' + text, s !== 'running')
        break
      }
      case 'end':
        for (const k in M.status) if (M.status[k] === 'working') trans(k, false, e, i)
        if (M.spec) for (const k in M.scouts) for (const x of M.scouts[k]) if (x.status === 'working') x.status = 'stopped'
        M.outcome = { status: e.status || 'STOP', text, utc: e.utc || '', calls: +e.calls || 0, held: typeof e.held === 'string' ? e.held.slice(0, 600) : '' }; M.endReview = e.ownerReview || ''; M.endIntent = e.intent || ''
        for (const k in M.status) { if (M.status[k] === 'working') M.status[k] = 'stopped'; else if (M.status[k] === 'waiting') { M.status[k] = 'idle'; delete M.waitText[k] } }
        break
      default: return
    }
  })
  M.latest = latest; M.approved = approved; M.route = route; M.events = events
  M.dead = !M.outcome && !!M.beat && M.beat.beatAge != null && M.beat.beatAge > 120
  if (M.dead) for (const k in M.status) if (M.status[k] === 'working') M.status[k] = 'stopped'
  const plan = route || latest
  M.task = (latest && latest.task) || (M.briefs.planner || '')
  M.edges = plan ? (M.spec ? (M.spec.nodes.length ? graphEdges(M.spec) : []) : topology(plan, M.transfers)) : []
  // contract A11: the owner reviews after the last agent; a send-back is a return to the planner
  if (plan && (M.owners.length || M.endReview === 'waiting')) {   // owner review off: no You
    const lastAgent = M.edges.some(e => e[1] === 'codex-review') ? 'codex-review' : 'reviewer'
    M.edges.push([lastAgent, 'you', 'plan'])
    if (M.owners.some(o => o.state === 'sent-back')) M.edges.push(['you', 'planner', 'sendback'])
  }
  M.roles = [...new Set(['planner', ...M.edges.flat().filter(x => LABEL[x] || M.kinds[x])])]
  if (plan && !M.spec && plan.graph === 'investigate-first' && !M.roles.includes('investigator')) M.roles.push('investigator')
  // before a run starts nothing is a process yet: roles are only planned (proposed versus running)
  for (const r of M.roles) if (!M.status[r]) M.status[r] = M.started ? 'idle' : 'planned'
  // A recorded wait ends once every role it can be waiting on has finished since (Codex final 7).
  for (const r of Object.keys(M.waitAt)) {
    if (M.status[r] !== 'waiting') continue
    const ups = M.edges.filter(([a, b, k]) => b === r && k === 'plan').map(([a]) => a)
    if (ups.some(a => M.doneAt[a] > M.waitAt[r]) && !ups.some(a => M.status[a] === 'working')) { M.status[r] = 'idle'; delete M.waitText[r] }
  }
  // Older runs never write `waiting`: a role whose planned inputs include a working role is waiting, not idle.
  if (M.started && !M.outcome) for (const r of M.roles) {
    if (M.status[r] !== 'idle') continue
    const on = M.edges.filter(([a, b, k]) => b === r && k === 'plan' && M.status[a] === 'working').map(([a]) => agentName(M, a))
    if (on.length) { M.status[r] = 'waiting'; M.waitText[r] = 'Waiting on ' + on.join(' and ') }
  }
  if (M.bansFail && M.status.checks === 'done') M.failed.checks = M.bansFail
  for (const r in M.failed) M.status[r] = 'failed'
  if (M.roles.includes('you')) {
    const o = M.owner && (!M.latest || M.owner.revision >= M.latest.revision) ? M.owner : null
    const waiting = (o && o.state === 'waiting') || (!o && M.endReview === 'waiting' && M.outcome && !M.endIntent)   // A21: an end still waiting on the intent check has not reached you
    if (waiting) { M.status.you = 'waiting'; M.waitText.you = 'Waiting for your review' }
    else if (o && o.state === 'accepted') { M.status.you = 'done'; M.stopText.you = 'Accepted' }
    else if (o && o.state === 'sent-back') { M.status.you = 'failed'; M.stopText.you = 'Sent back: ' + (o.text.length > 70 ? o.text.slice(0, o.text.lastIndexOf(' ', 70)) + ' …' : o.text) }
    else { M.status.you = M.status.you === 'idle' ? 'idle' : 'planned'; M.stopText.you = 'Reviews after a pass' }
  }
  // Edge state from real handoffs: moved once made; live while its recipient is still working on it.
  M.edgeState = {}
  for (const [a, b] of M.edges) {
    const hs = M.transfers.filter(t => t.from === a && t.to === b); if (!hs.length) continue
    const last = hs[hs.length - 1]
    const after = events.slice(last.i + 1)
    const answered = after.some(e => (role(e.role) === b && e.kind === 'done') || (e.kind === 'handoff' && role(e.from) === b))
    M.edgeState[a + '>' + b] = { state: !M.outcome && !answered && M.status[b] === 'working' ? 'live' : 'moved', hand: last, count: hs.length }
  }
  // session mode has no handoff records: a line counts as crossed once its start finished and its end began
  if (M.spec) for (const [a, b, k] of M.edges) {
    const nb = M.node[b], begun = ['working', 'done', 'failed', 'stopped'].includes(M.status[b]) || (nb && nb.state === 'opening') || (b === 'checks' && M.status[b] === 'failed')
    if (k !== 'plan' || M.edgeState[a + '>' + b] || M.status[a] !== 'done' || !begun) continue
    M.edgeState[a + '>' + b] = { state: !M.outcome && M.status[b] === 'working' && M.doneAt[b] == null ? 'live' : 'moved', hand: { text: `The ${agentName(M, a)} finished. The ${agentName(M, b)} took it from there.`, utc: '' }, count: 1 }
  }
  // the owner's lines: reached when the run waited for review; a send-back is a recorded return
  if (M.roles.includes('you')) {
    const last = M.edges.find(e => e[1] === 'you')[0], w = M.owners.filter(o => o.state === 'waiting'), sb = M.owners.filter(o => o.state === 'sent-back')
    if (w.length || (M.endReview === 'waiting' && !M.endIntent)) M.edgeState[last + '>you'] = { state: 'moved', count: Math.max(1, w.length), hand: { text: M.held ? 'Held for your review' : 'Passed, waiting for your review', utc: (w[w.length - 1] || {}).utc || '' } }
    if (sb.length) M.edgeState['you>planner'] = { state: 'moved', count: sb.length, hand: { text: sb[sb.length - 1].text, utc: sb[sb.length - 1].utc } }
  }
  // Codex finding 14: compare every field the owner sees, including the task.
  const prev = M.proposals[M.proposals.length - 2]
  M.revisionChanges = latest && prev ? Object.keys(FIELDS).filter(k => JSON.stringify(prev[k]) !== JSON.stringify(latest[k])).map(k => FIELDS[k]) : null
  // ambition (A10) is part of what the owner approves: name which parts of it changed
  // contract A17: the team is part of what the owner approves; name each setting that changed
  if (M.revisionChanges) M.revisionChanges.push(...teamChanges(prev, latest))
  if (M.revisionChanges) { const a0 = ambitionOf(prev.ambition) || {}, a1 = ambitionOf(latest.ambition) || {}, parts = ['lenses', 'why', 'expert', 'source', 'target', 'check', 'ladder'].filter(k => JSON.stringify(a0[k]) !== JSON.stringify(a1[k])).map(k => ({ why: 'reason', expert: 'expert', source: 'starting point' })[k] || k); if (parts.length) M.revisionChanges.push('ambition (' + parts.join(', ') + ')') }
  // Plan origin (contract A1), with the reason-prefix fallback for older proposals.
  if (latest) {
    const m = /^Starting default:\s*([\w-]+)/.exec(latest.reason || '')
    M.origin = latest.origin ? { kind: latest.origin, id: latest.defaultId || '', changes: Array.isArray(latest.changes) ? latest.changes : [] } : m ? { kind: 'default', id: m[1], changes: [], guessed: true } : { kind: 'scratch', id: '', changes: [] }
    M.duties = Array.isArray(latest.responsibilities) ? latest.responsibilities.filter(d => d && d.duty) : []
    M.criteria = String(latest.text || '').split(String.fromCharCode(10)).map(l => l.trim()).filter(Boolean)
    M.reason = String(latest.reason || '')
    M.proposedTools = Array.isArray(latest.proposedTools) ? latest.proposedTools.filter(t => t && t.name) : []
    M.followUps = Array.isArray(latest.followUps) ? latest.followUps.filter(f => f && f.next) : []
    // contract A11: the lessons the planner applied (id and one line), and the fix for a send-back
    // every lesson a plan in this session used, once each (a fix revision often lists none of its own)
    M.lessonsUsed = []; for (const pr of M.proposals) for (const l of Array.isArray(pr.lessonsUsed) ? pr.lessonsUsed : []) if (l && l.id && !M.lessonsUsed.some(x => x.id === String(l.id))) M.lessonsUsed.push({ id: String(l.id), store: l.store === 'global' ? 'global' : 'project', text: String(l.text || '').slice(0, 300) })
    M.ownerFix = latest.ownerFix && typeof latest.ownerFix === 'object' ? latest.ownerFix : null
    M.ambition = ambitionOf(latest.ambition)
    // contract A17: the plan's team. Each helper it plans sits on its lead's orbit before it runs; the run's own
    // <lead>-scout-N events take its place. A lead with its own review shows its gate, planned until that review runs.
    M.team = latest.team && typeof latest.team === 'object' ? latest.team : null
    if (M.spec) { for (const n of M.spec.nodes) if (n && n.review !== false && M.kinds[n.id] && !M.peer[n.id]) M.peer[n.id] = { fixes: 0, status: 'planned', text: '' } }
    else if (M.team) for (const lead of ['builder', 'tester', 'reviewer']) {
      const t = M.team[lead] && typeof M.team[lead] === 'object' ? M.team[lead] : {}, n = Math.min(5, Math.max(0, Math.floor(+t.scouts) || 0)), S = M.scouts[lead] || []
      for (let k = 1; k <= n; k++) if (!S.some(x => x.id === lead + '-scout-' + k)) S.push({ id: lead + '-scout-' + k, n: k, status: 'planned', model: '', text: '', result: '' })
      S.forEach(x => { const m = /-scout-(\d+)$/.exec(x.id); if (m) x.n = +m[1] }); S.sort((a, b) => a.n - b.n)
      if (S.length) M.scouts[lead] = S
      if (t.review === true && lead !== 'reviewer' && !M.peer[lead]) M.peer[lead] = { fixes: 0, status: 'planned', text: '' }
    }
  }
  const heldBy = Object.keys(M.peer).filter(r => M.peer[r].held).map(r => agentName(M, r))
  M.held = (M.outcome && (M.outcome.held || (M.outcome.status === 'HELD' ? 'Something is left for you to judge.' : ''))) || (M.owner && M.owner.held) || (heldBy.length ? `The review of the ${heldBy.join(' and the ')}'s work found problems that were not fixed.` : '')
  M.revision = (route && route.revision) || (approved && approved.revision) || (latest && latest.revision) || 0
  const cur = M.status.you
  M.state = cur === 'waiting' ? 'Waiting for your review' : cur === 'done' && M.outcome ? 'Accepted' : cur === 'failed' && M.outcome ? 'Sent back' : M.outcome && /^(PASS|HELD)$/.test(M.outcome.status) && M.intent && M.intent.state === 'waiting' ? 'Checking the result' : M.outcome && /^(PASS|HELD)$/.test(M.outcome.status) && M.intent && M.intent.state === 'not-met' ? 'Not what you asked' : M.outcome ? M.outcome.status : M.dead ? 'Not responding' : M.started ? 'Running' : latest && (!approved || approved.revision < latest.revision) ? (latest.mode === 'autonomous' ? 'Ready to start' : 'Awaiting approval') : approved ? 'Approved' : M.status.planner === 'working' ? 'Planning' : 'Waiting for a run'
  // Timeline bars: one per `working` event, ending at that role's next done, waiting or working, or the run's end.
  M.intervals = []
  events.forEach((e, i) => {
    if (!e || e.kind !== 'working' || !LABEL[role(e.role)]) return
    const r = role(e.role), j = events.findIndex((x, k) => k > i && x && ((LABEL[role(x.role)] && role(x.role) === r && /^(done|waiting|working)$/.test(x.kind)) || x.kind === 'end'))
    const stop = j >= 0 ? events[j] : null
    const until = stop && stop.utc ? stop.utc : (j >= 0 || M.outcome) ? (events.slice(i + 1, j >= 0 ? j : undefined).reverse().find(x => x && x.utc) || e).utc : ''
    M.intervals.push({ role: r, from: e.utc || '', until, open: j < 0 && !M.outcome, i })
  })
  const on = {}
  for (const a of acts) { if (a.on) on[a.r] = on[a.r] || a; else if (on[a.r]) { M.intervals.push({ role: a.r, from: on[a.r].utc, until: a.utc, open: false, i: on[a.r].i }); delete on[a.r] } }
  for (const r in on) M.intervals.push({ role: r, from: on[r].utc, until: M.outcome ? M.outcome.utc : '', open: !M.outcome, i: on[r].i })
  M.timed = events.map((e, i) => ({ e, i })).filter(({ e }) => e && e.utc && (e.kind === 'handoff' || /^(node|gate)$/.test(e.kind) || (e.kind === 'end' && M.spec) || (e.kind === 'review' && e.node === 'final-review') || e.kind === 'owner' || ((e.kind === 'working' || e.kind === 'done' || e.kind === 'waiting') && LABEL[role(e.role)])))
  return M
}

// ---------- ambition (contract A10): read only the agreed keys, strings at most 300 characters ----------
const LENS = { altitude: 'Altitude', depth: 'Depth', range: 'Range' }
function ambitionOf(a) {
  if (!a || typeof a !== 'object' || Array.isArray(a)) return null
  // invisible characters (zero-width, byte-order mark) do not count as text
  const str = v => typeof v === 'string' ? v.replace(/[\u200b-\u200d\u2060\ufeff]/g, '').trim().slice(0, 300) : ''
  const A = { lenses: Array.isArray(a.lenses) ? [...new Set(a.lenses.filter(l => LENS[l]))].slice(0, 3) : [], ladder: Array.isArray(a.ladder) ? a.ladder.slice(0, 3).map(str) : [] }   // positions kept: rung 1 is ladder[0] whatever its text
  for (const k of ['why', 'expert', 'source', 'target', 'check']) A[k] = str(a[k])
  return A.lenses.length || A.ladder.some(Boolean) || ['why', 'expert', 'source', 'target', 'check'].some(k => A[k]) ? A : null
}
// what the approval rail says about ambition: sections of { b (lead), t (text), muted }; none when absent.
// Rung 1 is what this revision does and what approval covers; rungs 2 and 3 are never approved by it.
function ambitionRail(A) {
  if (!A) return []
  const out = [], lens = []
  if (A.lenses.length) lens.push({ b: A.lenses.map(l => LENS[l]).join(', '), t: A.why })
  else if (A.why) lens.push({ b: 'No ambition lens', t: A.why })
  for (const [k, label] of [['expert', 'What an expert would do'], ['source', 'Starting from'], ['target', 'Hard target'], ['check', 'Judged by']]) if (A[k]) lens.push({ b: label, t: A[k] })
  if (lens.length) out.push({ h: 'Ambition', items: lens })
  // a blank rung keeps its place: a blank first rung is said so, never filled by promoting rung 2
  if (A.ladder.some(Boolean)) out.push({ h: 'Ambition ladder', items: A.ladder.map((t, i) => i === 0 ? { b: 'This revision, what approval covers', t: t || 'No first rung stated' } : t ? { b: 'Not approved: a possible next proposal', t, muted: true } : null).filter(Boolean) })
  return out
}

// which team settings differ between two proposals, in plain words (contract A17)
const TEAMKEYS = [['builder', 'scouts', 'builder helpers'], ['builder', 'review', "builder's review"], ['tester', 'scouts', 'tester helpers'], ['tester', 'review', "tester's review"], ['reviewer', 'scouts', 'reviewer helpers'], [null, 'fixRounds', 'fix rounds'], [null, 'ownerReview', 'your review'], [null, 'size', 'size'], [null, 'teamReason', 'team reason']]
function teamChanges(a, b) {
  const T = p => (p && p.team && typeof p.team === 'object' ? p.team : {}), v = (p, l, k) => { const t = T(p); return l ? (t[l] || {})[k] : k === 'teamReason' ? t.teamReason || p.teamReason || '' : t[k] }
  const parts = TEAMKEYS.filter(([l, k]) => JSON.stringify(v(a, l, k)) !== JSON.stringify(v(b, l, k))).map(x => x[2])
  return parts.length ? ['team (' + parts.join(', ') + ')'] : []
}
// what the approval rail says about the team (contract A17): the size in plain words, then one line per lead
const SIZE = { small: 'Small: one file or one mechanical change', medium: 'Medium: a few files or steps', large: 'Large: many files or artifacts', research: 'Research: evidence to retrieve or many sources to read' }
function teamRail(T, reason) {
  if (!T || typeof T !== 'object') return null
  const helpers = n => n ? n + (n === 1 ? ' helper' : ' helpers') : 'no helpers'
  const leads = ['builder', 'tester', 'reviewer'].map(r => { const t = T[r] || {}, n = Math.max(0, Math.floor(+t.scouts) || 0); return { b: name(r), t: helpers(n) + (r === 'reviewer' ? ', then the overall review' : t.review === true ? ', and its own review' : ', no review of its own') } })
  const f = Math.floor(+T.fixRounds) || 0
  const lines = [...leads, { b: 'Fixes', t: f ? `up to ${f} ${f === 1 ? 'round' : 'rounds'} after a lead's review finds problems` : 'none after a lead\'s review' }]
  if (typeof T.ownerReview === 'boolean') lines.push({ b: 'You', t: T.ownerReview ? 'review the result at the end' : 'not asked to review the result' })
  const why = String(T.teamReason || reason || '').trim().slice(0, 200).replace(/[.\s]+$/, '')
  return { size: SIZE[T.size] || '', from: T.source === 'proposal' ? 'Team set by this plan' : T.source === 'default' ? 'Team from the size default' : '', why, lines }
}

// ---------- a lead's helpers on an orbit (contract A15) ----------
// Each real subagent call is a tiny point (4 to 5 px) on a circle round the lead. Several
// share the circle evenly spaced, turned to sit as far as they can from the lead's own lines. A working
// helper moves slowly round it (one turn in 30 s); a finished one rests in its slot; with reduced motion all
// rest. The layout keeps labels and every other line outside the circle.
const ORBIT_TURN = 30
function orbitOf(L, r) {
  const sc = L.M.scouts[r] || []; if (!sc.length) return null
  const n = sc.length, R = L.orbitR(r), s = L.satS(r), p = L.pos[r]
  const pts = L.M.edges.filter(e => e[0] === r || e[1] === r).flatMap(e => { const S = routeEdge(L, e), m = Math.ceil(pathLength(S) / 2); return Array.from({ length: m + 1 }, (_, i) => pathAt(S, i / m)) }).filter(q => Math.abs(Math.hypot(q.x - p.x, q.y - p.y) - R) < 12)
  let phase = 0, best = -1
  for (let i = 0; i < 72; i++) {
    const ph = i / 72 * 2 * Math.PI / n
    const score = Math.min(99, ...Array.from({ length: n }, (_, k) => { const a = ph + 2 * Math.PI * k / n, x = p.x + R * Math.sin(a), y = p.y - R * Math.cos(a); return Math.min(99, ...pts.map(q => Math.hypot(q.x - x, q.y - y))) }))
    if (score > best + .01) { best = score; phase = ph }
  }
  return { lead: r, R, s, n, phase, sc, clear: best }
}
const satAngle = (o, k, sec, still) => o.phase + 2 * Math.PI * k / o.n + (o.sc[k].status === 'working' && !still ? sec * 2 * Math.PI / ORBIT_TURN : 0)
const satAt = (o, k, sec, still) => { const a = satAngle(o, k, sec, still); return { x: o.R * Math.sin(a), y: -o.R * Math.cos(a) } }

// ---------- the session in plain words (contracts A13 and A14) ----------
const LOGKIND = { plan: 'Plan', decision: 'Decision', done: 'Done', failed: 'Failed', tried: 'Tried', blocker: 'Blocked', held: 'Waits for you', resume: 'Resumed' }
function sessionView(M) {
  const p = M.latest || {}, a = M.approved
  const mode = p.mode === 'autonomous' ? 'Runs by itself' : p.mode === 'review-first' ? 'Waits for your go-ahead' : ''
  // never show a start by the assistant as the owner's approval
  const startedBy = a ? (a.by === 'orchestrator' ? 'Started by the assistant under your standing instruction' : a.by === 'owner' ? 'Approved by you' : '') : ''
  const decisions = M.log.filter(l => l.entry === 'decision').map(l => ({ t: l.text, utc: l.utc }))
  // blocked: the last blocker with no resume after it, and what was finished before it
  let blocked = null
  const bi = M.log.map(l => l.entry).lastIndexOf('blocker'), ri = M.log.map(l => l.entry).lastIndexOf('resume')
  if (bi >= 0 && bi > ri) blocked = { t: M.log[bi].text, utc: M.log[bi].utc, finished: M.log.slice(ri + 1, bi).filter(l => l.entry === 'done').map(l => l.text) }
  // needs you, at the end: what only the owner can do now
  const needs = []
  if (M.outcome || M.status.you === 'waiting' || blocked) {
    if (M.status.you === 'waiting') { const pf = M.owner && M.owner.proof; needs.push({ b: 'Your review', t: 'It passed and is waiting for you: accept it, or say what is wrong.' + (pf && pf.checks && pf.checks.length ? ' Proof: ' + pf.checks.map(c => (c.id || c.command) + (c.exit === 0 || c.exit === '0' ? ' passed' : ' exited ' + c.exit)).join(', ') + '.' : '') }) }
    for (const l of M.log.filter(l => l.entry === 'held')) needs.push({ b: 'Held for you', t: l.text })
    for (const n of M.learned.filter(n => n.ask)) needs.push({ b: n.b, t: n.t })
  }
  const log = M.log.map(l => ({ utc: l.utc, kind: LOGKIND[l.entry] || l.entry, t: l.text }))
  const run = !M.latest ? '' : M.latest.run === 'session' ? 'Session mode: each agent is its own session in the Claude app' : BACKGROUND_LINE.replace(/\.$/, '')
  return { run, mode, startedBy, decisions, needs, blocked, log }
}

// ---------- plain words: what a person who has never coded reads (opus3 plain-window spec) ----------
// model() stays as it is; everything below turns it into short sentences. Raw runner text is kept for
// Technical details only.
const ROLE_LINE = { planner: 'Turns your request into a plan and picks the team.', investigator: 'Looks into the problem first, so the Builder knows what to fix.', specialist: 'An expert asked one hard question.', builder: 'Makes the changes.', tester: 'Writes tests that show whether the change works.', checks: "Runs the project's tests, including the ones the Tester wrote.", reviewer: 'Reads the work and checks it against your request.', 'codex-review': 'A different AI reads the work on its own, as a second opinion.', final: 'A different AI reads all the work again, as a second opinion.', you: "You look at the result, then accept it or say what's wrong.", helper: "Looks things up for its agent. It can't change anything." }
const DOING = { planner: ['The Planner', 'is making the plan'], investigator: ['The Investigator', 'is looking into the problem'], specialist: ['The Specialist', 'is answering one hard question'], builder: ['The Builder', 'is making the changes'], tester: ['The Tester', 'is writing tests'], checks: ["Your project's tests", 'are running'], reviewer: ['The Reviewer', 'is reading the work'], 'codex-review': ['A second AI', 'is reviewing the work'], final: ['A second AI', 'is checking all the work'] }
const agentName = (M, r) => (M && M.labels && M.labels[r]) || name(r)   // a graph node's own label; one name for the Codex review, final or not
const cap = s => s ? s[0].toUpperCase() + s.slice(1) : s
const low = s => /^(The|A|Your) /.test(s) ? s[0].toLowerCase() + s.slice(1) : s
// local time, hours and minutes only (never seconds, never UTC)
const hm = u => { const t = Date.parse(u || ''); return isNaN(t) ? '' : new Date(t).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) }
// no file paths and no runner ids on the surface; cut at a word
const clean = (s, n = 200) => { let t = String(s || '').replace(/[A-Za-z]:\\\S*/g, '').replace(/\S*[\\/]\S*/g, '').replace(/\S+\.(jsonl?|ps1|cjs|js|md)\b/g, '').replace(/\s+([.,;:])/g, '$1').replace(/\s{2,}/g, ' ').trim(); if (t.length > n) t = t.slice(0, t.lastIndexOf(' ', n)) + ' …'; return t }
const plural = (n, one, many) => n + ' ' + (n === 1 ? one : many)
// the header headline: the plan's own title, else the task's first clause (up to the first ; or .) when it is
// 20 to 90 characters, with "…" when more follows; only without such a clause is the task cut at a word
const cutAt = (s, n) => s.length > n ? s.slice(0, s.lastIndexOf(' ', n - 2)).replace(/[.!?:;,\s-]+$/, '') + '…' : s
function shortTitle(M) {
  const own = M.latest && typeof M.latest.title === 'string' ? M.latest.title.trim() : ''
  if (own) return cutAt(own.replace(/[.!?:;,\s]+$/, ''), 90)
  // no code in the headline: a file name goes with the word that points at it ("in src/cart.js"), name() reads
  // as name, and any other token holding a bracket is dropped
  const t = String(M.task || '').replace(/\s+/g, ' ').trim()
    .replace(/(\b(in|from|to|at|of|inside)\s+)?(\S*[\\/]\S*|\S+\.(jsonl?|ps1|cjs|js|ts|md|py|css|html)\b)/gi, '')
    .replace(/(\w)\(\)/g, '$1').replace(/\S*[()]\S*/g, '').replace(/\s+([,;.])/g, '$1').replace(/\s{2,}/g, ' ').trim()
  const m = /^(.*?)[;.](\s|$)/.exec(t), clause = m ? m[1].trim() : ''
  if (clause.length >= 20 && clause.length <= 90) return clause + (t.length > m[0].length ? '…' : '')
  return cutAt(t.replace(/[.!?:;,\s]+$/, ''), 90)
}
// who a runner message is about: {the, poss} ("the Tester", "the Tester's")
function agentIn(text) {
  const m = /\b(planner|investigator|specialist|builder|tester|reviewer|codex-review|(builder|tester)-review)\b/i.exec(text || '')
  if (!m) return { the: 'the AI', poss: "the AI's" }
  const r = m[1].toLowerCase()
  if (m[2]) { const w = `the review of the ${name(m[2].toLowerCase())}'s work`; return { the: w, poss: w + "'s", r: m[2].toLowerCase() } }
  const n = r === 'codex-review' ? 'second review' : name(r)
  return { the: 'the ' + n, poss: 'the ' + n + "'s", r }
}
// 5.7: failure codes in plain words, at most two families, then "and more"
function failureSummary(list) {
  const fam = []
  for (const x of String(list || '').split(/,\s+(?=\S)/).map(s => s.trim()).filter(Boolean)) {
    const k = /^check[ /]|exited\s+-?[1-9]/.test(x) ? 'your tests failed' : /\bban\b/.test(x) ? 'a project rule was broken' : /^review[ /]/.test(x) ? 'the review was incomplete' : /^target[ /]missed/.test(x) ? "it didn't reach the goal it set" : /^missing-evidence/.test(x) ? "the review didn't cite test results" : /:\d+\s+-\s/.test(x) ? 'finding' : ''
    if (k) fam.push(k)
  }
  const n = fam.filter(k => k === 'finding').length, out = [...new Set(fam.map(k => k === 'finding' ? plural(n, 'problem the Reviewer found', 'problems the Reviewer found') : k))]
  return out.length ? out.slice(0, 2).join(' and ') + (out.length > 2 ? ', and more' : '') : ''
}
// contract A20: who went quiet. A helper (builder-scout-1) or the review of an agent's work (builder-review) belongs to its lead.
function stallWho(e) {
  const id = role(e.role), lab = id.replace(/-[0-9a-f]{6}$/, '')
  if (LABEL[lab] && lab !== 'you') return { r: lab, part: lab === 'codex-review' ? 'review' : '', id }
  const m = /^(\w+)-(scout-\d+|review)$/.exec(lab), lead = m && role(m[1])
  return m && LABEL[lead] ? { r: lead, part: m[2] === 'review' ? 'review' : 'helper', id } : null
}
function stallLine(x) {
  if (x.name) { const who = `The ${x.name}`; return x.attempt === 2 ? `${who} is still quiet after a nudge. You have been told.` : `${who} has gone quiet. Trying once more.` }
  const who = x.part === 'helper' ? `A helper for the ${name(x.r)}` : x.part === 'review' && x.r !== 'codex-review' ? `The review of the ${name(x.r)}'s work` : `The ${name(x.r)}`
  return x.attempt === 2 ? `${who} went quiet again, so ${x.part === 'review' ? 'it was skipped' : 'the run stopped'}.` : `${who} has gone quiet. Trying once more.`
}
// 5.4: [pattern, what, why, say]; {A} is the agent in the message
const STOPS = [
  [/needs a decision/, 'needs', A => `${cap(A.the)} needs a decision from you.`, (A, t) => { const q = clean(t.split(/needs a decision\.?/)[1], 200) || 'none was given'; return 'Its question: ' + q + (/[.?!…]$/.test(q) ? '' : '.') }, '"Answer its question in the chat."'],
  [/went quiet twice/, 'stall', (A, t) => `${/scout/i.test(t) ? 'A helper for ' + A.the : cap(A.the)} went quiet again, so the run stopped.`, 'It showed no activity for several minutes, twice. It isn\'t something you did.', '"Run it again."'],
  [/Runner exited before recording/, 'dead', 'The run stopped responding.', 'The program running it quit without saying how the run ended.', '"Why did it stop?"'],
  [/Worker .* exited/, 'crash', 'The run stopped before it finished.', A => `${cap(A.the)} quit with an error.`, '"Run it again." If it happens twice, ask "Why did it fail?"'],
  [/Unexpected project change during|Concurrent edit|File disappeared/, 'moved', 'The run stopped to keep your project safe.', 'A file changed while the run was working (another program, or an agent that should only read).', 'Close anything else editing the project, then say "Run it again."'],
  [/returned no usable plan|'s plan is empty|must return an edits array|printed no Claude JSON result|reported an error|stopped reading its prompt|its answer was not used|Investigator returned no finding|Invalid investigation response|Investigator must pair|must include a ROUTE line|more than one ROUTE line|Unknown planner graph|Invalid route|Missing routing text|must explain its route|more than one .* line/, 'unusable', 'The run stopped before it finished.', A => `${cap(A.poss)} reply came back in a form the run couldn't read. It isn't something you did.`, '"Run it again."'],
  [/Total time limit reached|Time limit reached in/, 'time', 'The run ran out of time.', 'It hit the time limit set for this project.', '"Give it more time and run it again", or ask for a smaller change.'],
  [/Call budget reached/, 'budget', 'The run used all the AI work this plan allowed.', 'The plan set a limit on how many times it could ask an AI.', '"Allow more and run it again."'],
  [/Invalid or protected edit|Path outside project|Linked path|Invalid project path|Binary edit requires owner/, 'outside', 'The run stopped to keep your project safe.', A => `${cap(A.the)} tried to change a file it isn't allowed to touch.`, '"Show me what it tried to change."'],
  [/Test changed or disappeared|Test files appeared after TEST|Checks reported skipped tests|Reviewer identified a skipped test/, 'tests', 'The run stopped because a test was changed or skipped.', 'A result only counts when the tests stay as they were written.', '"Show me the test that changed." Then say which version is right.'],
  [/Repeated failure|Round limit reached|own review still finds problems after|Revision changed nothing/, 'nofix', "The run stopped because it couldn't fix the problem.", (A, t) => { const base = /Repeated failure/.test(t) ? 'The same problem came back after a fix.' : /Round limit/.test(t) ? 'It ran out of tries.' : /own review/.test(t) ? `${cap(A.poss)} work still had problems after its fixes.` : "Its last fix didn't change anything."; const s = failureSummary((/:\s(.*)$/.exec(t.replace(/^.*?(failure|reached|round\(s\)):/, ':')) || [])[1]); return base + (s ? ' What still failed: ' + s + '.' : '') }, 'Describe the problem in your own words and say "Try again."'],
  [/did not follow the review protocol/, 'protocol', 'The run stopped because the review was incomplete.', "The Reviewer's report was missing parts the run needs to trust it.", '"Run it again for a fresh review."'],
  [/Missing npm entry point|Check needs a native executable|Check configuration changed during this run|Ban .* invalid pattern|Ban .* timed out/, 'check', "The run stopped because one of your project's tests couldn't run.", (A, t) => /Missing npm|native executable/.test(t) ? "A program the tests need isn't installed or can't be found." : /configuration changed/.test(t) ? 'The list of tests changed while the run was working.' : "One of your project's rules is broken.", '"Fix the test setup."'],
  [/Could not put the fix back|could not put back/, 'restore', 'The run stopped after a safety test, and some files may not be as the fix left them.', "It tested the fix by undoing it briefly and couldn't restore every file.", '"Show me what changed."'],
  [/Cannot find the native Claude Code CLI|Cannot find Codex CLI|Could not create Windows process job|Could not contain child process|Launcher input closed/, 'tools', "The run couldn't start its AI helpers on this computer.", "Claude Code (or Codex) wasn't found, or Windows refused to start it.", '"Check my Vibe Loop setup."'],
  [/Another run is using this project/, 'busy', 'Another run is already working on this project.', 'Only one run at a time can change a project.', 'Wait for it to finish, then say "Run it again."'],
  [/only the owner can start it/, 'owner', 'This plan waits for you to start it.', 'You asked to approve plans yourself.', '"Go."'],
  [/Publish a fresh proposal|Approval does not match|belongs to another project|already used by a run|has not been approved|task differs|Approved plan changed|Approved plan is empty|runs only from its live session/, 'stale', "The run didn't start because the plan changed or wasn't approved.", "The plan you approved isn't the one it was about to run.", '"Show me the plan." Then say "Go."'],
  [/Choose an existing project directory|Choose a project folder/, 'folder', "The run didn't start.", "It wasn't told which project folder to work in.", '"Use this folder."']]
const SETUPS = [
  [/Confirm a command in|Confirm at least one project path/, 'Setup needed before the first run.', "The loop doesn't know yet which tests prove your project works, or which folders it may change.", '"Set up the tests for this project."'],
  [/minutesPerCall|maxRounds|minutesTotal|minute limits|maxSpecialistCalls|stallMinutes/, 'Setup needed before the run.', "One of the run's limits (time or tries) isn't a valid number.", '"Fix the run limits."'],
  [/Invalid check|Non-string argument/, 'Setup needed before the run.', "One of the project's tests isn't set up correctly.", '"Fix the test setup."'],
  [/Approved checks changed/, "The run didn't start.", 'The tests changed after you approved the plan.', '"Show me the plan." Then say "Go."']]
const firstLine = t => String(t || '').replace(/^(STOP|PASS|SETUP NEEDED)\.\s*/, '').split(/\r?\n/)[0]
// a stopped run: what happened, why, what to say. `generic` marks the fallback row.
function plainStop(text) {
  const t = firstLine(text), A = agentIn(t)
  for (const [re, family, what, why, say] of STOPS) if (re.test(t)) {
    const f = v => typeof v === 'function' ? v(A, t) : v
    return { family, what: f(what), why: f(why), say: f(say), chip: family === 'needs' ? 'Needs you' : family === 'dead' ? 'Not responding' : 'Stopped', heading: family === 'needs' ? 'Needs your answer' : family === 'dead' ? 'Stopped responding' : 'Stopped', generic: false }
  }
  return { family: 'other', what: 'The run stopped before it finished.', why: '', say: '"Why did it stop?"', chip: 'Stopped', heading: 'Stopped', generic: true }
}
function plainSetup(text) {
  const t = firstLine(text), row = SETUPS.find(([re]) => re.test(t))
  return row ? { what: row[1], why: row[2], say: row[3], chip: 'Setup needed', heading: 'Setup needed', generic: false } : { what: 'Setup needed before the run.', why: "The project's loop settings couldn't be read.", say: '"Set up Vibe Loop for this project."', chip: 'Setup needed', heading: 'Setup needed', generic: true }
}
// 5.6: a skipped review, always said at rest
const SKIPS = [[/turned off by/, "the second review didn't run: it's turned off."], [/codex CLI not found/, "the second review didn't run: Codex isn't installed on this computer."], [/could not finish: Time limit/, "the second review didn't run: it ran out of time."], [/could not finish|codex exited/, "the second review didn't run: it quit with an error."], [/no single VERDICT line|REVISE without a FINDING or CLAIM/, "the second review didn't count: its answer couldn't be read."]]
function skippedLines(M) {
  const out = []
  if (M.status['codex-review'] === 'skipped') { const raw = String(M.stopText['codex-review'] || '').replace(/^Skipped:\s*/, ''), row = SKIPS.find(([re]) => re.test(raw)); out.push(cap(row ? row[1] : raw && M.spec && /did not finish in \d+ minutes/.test(raw) ? "the second review didn't run: it ran out of time." : raw && M.spec ? "the second review didn't run: " + clean(raw, 120).replace(/[.\s]+$/, '') + '.' : "the second review didn't run (no reason was recorded).")) }
  // a review the route has but that never ran (older runs) is not a pass either
  else if (M.outcome && M.outcome.status === 'PASS' && M.roles.includes('codex-review') && !['done', 'working'].includes(M.status['codex-review'])) out.push("The second review didn't run (no reason was recorded).")
  for (const lead of Object.keys(M.peer)) { const v = M.peer[lead]; if (v.status !== 'skipped') continue; out.push(/Output too large/i.test(v.text) ? `The review of the ${name(lead)}'s work was skipped: there was too much to review at once. The tests and the second review still ran.` : `The review of the ${name(lead)}'s work was skipped.`) }
  if (M.outcome && /raised claims the run could not settle/.test(M.outcome.text)) out.push("The second review raised doubts the run couldn't settle. They're listed under Details.")
  return out
}
// 5.3: the one status word under each name; the agent a stop names gets its family's word
// the agent the stop reason names (the one the card's why sentence is about): drawn as failed, never as finished
const blamed = (M, r) => !!(M.outcome && M.outcome.status === 'STOP' && r !== 'you' && agentIn(firstLine(M.outcome.text)).r === r)
const BLAME = { stall: 'Went quiet', unusable: 'Unreadable reply', crash: 'Quit with an error', outside: 'Blocked', needs: 'Needs you', nofix: "Couldn't fix" }
function nodeWord(M, r) {
  const s = M.status[r], st = (M.stopText || {})[r] || ''
  // the agent a stop reason names is where it went wrong: never "Done" (a decision it needs: "Needs you")
  if (blamed(M, r)) return BLAME[plainStop(M.outcome.text).family] || 'Problem'
  if (M.stall && M.stall.r === r && !M.stall.part && !M.outcome && !M.dead) return 'Gone quiet'
  const ns = M.node && M.node[r] && !M.outcome ? { opening: 'Opening', reviewing: 'Being reviewed', stalled: 'Gone quiet' }[M.node[r].state] : ''
  if (ns) return ns
  if (r === 'you' && M.intent && !['waiting', 'done', 'failed'].includes(s)) { if (M.intent.state === 'waiting') return 'After the check'; if (M.intent.state === 'not-met') return 'After the fix' }
  if (r === 'you') return s === 'waiting' ? 'Your turn' : s === 'done' ? 'Accepted' : s === 'failed' ? 'Sent back' : 'After it passes'
  if (s === 'working') return M.phaseText[r] === 'Helpers working' ? 'Helpers working' : M.phaseText[r] === 'Planning its work' ? 'Planning' : M.phaseText[r] ? 'Fixing' : 'Working'
  // the run passes only if the tests and the Reviewer did
  if (s === 'done' && ((M.outcome && M.outcome.status === 'PASS') || ['waiting', 'done'].includes(M.status.you)) && (r === 'checks' || r === 'reviewer')) return 'Passed'
  if (s === 'done') return st === 'Passed' ? 'Passed' : /^Findings/.test(st) ? 'Found problems' : 'Done'
  if (s === 'stopped') return /^Did not start/.test(st) ? "Didn't run" : 'Stopped'
  // before a start, or not reached yet in a run: no word (the dashed outline says it); after the end: "Didn't run"
  return { planned: '', waiting: 'Waiting', failed: r === 'checks' ? 'Tests failed' : 'Problem', skipped: 'Skipped', idle: M.outcome ? "Didn't run" : '' }[s] || ''
}
// 5.2: what is happening now, at most two agents
function nowWorking(M) {
  const on = M.roles.filter(r => M.status[r] === 'working' && (DOING[r] || M.kinds[r])).map(r => {
    const [who, does] = own(M.kinds, r) ? ['The ' + agentName(M, r), own(DOING, M.kinds[r]) ? DOING[M.kinds[r]][1] : 'is working'] : DOING[r === 'codex-review' && M.finalReview ? 'final' : r]
    const b = M.briefs[r] || ''
    if (M.phaseText[r] === 'Helpers working') return [`Helpers are looking things up for the ${agentName(M, r)}`, '', true]
    if (M.node && M.node[r] && M.node[r].state === 'reviewing') return [`A second AI is reviewing the ${agentName(M, r)}'s work`, '', true]
    if (M.phaseText[r] === 'Fixing what was found') return [`The ${agentName(M, r)}`, 'is fixing what was found']
    if (M.phaseText[r] && M.phaseText[r] !== 'Planning its work') return [`A separate AI checked the ${agentName(M, r)}'s work as it went and found problems. The ${agentName(M, r)}`, 'is fixing them']
    return [who, M.phaseText[r] === 'Planning its work' ? 'is planning its part' : /^(Revise the cited|Fix what the review found)/.test(b) ? 'is fixing the problems that were found' : does]
  }).slice(0, 2)
  if (!on.length) { const lead = Object.keys(M.scouts).find(l => M.scouts[l].some(x => x.status === 'working')); return lead ? `Helpers are looking things up for the ${agentName(M, lead)}.` : 'Your AI team is working.' }
  if (on.some(([w, , own]) => own || /^A separate AI/.test(w))) return on.map(([w, d]) => (d ? w + ' ' + d : w) + '.').join(' ')
  return on.map(([w, d], i) => (i ? low(w) : w) + ' ' + d).join(', and ') + '.'
}
const brief = t => { const m = /Objective:\s*(.*?)(?=\s+(Output|Paths|Do not cover):|$)/s.exec(t || ''); const x = m ? m[1] : String(t || '').split(/(?<=[.!?])\s/)[0]; return x ? 'Asked to: ' + clean(x, 160).replace(/[.\s]+$/, '') + '.' : '' }
// 5.8: one plain line for one event (What happened, timeline and edge tips)
function handoffLine(M, from, to, text) {
  const F = agentName(M, from), T = agentName(M, to)
  if (/^Independent tests are ready/.test(text)) return 'The tests are ready.'
  if (/^Production changes ready/.test(text)) return 'The changes are ready to test.'
  if (/^(Inspect production changes|Run independent tests)/.test(text)) return 'Sent for testing.'
  if (/^Review changes and passing check/.test(text)) return 'The tests passed. Sent for review.'
  if (/^Independent review of the passing change/.test(text)) return 'Sent for a second review.'
  const lr = /^Independent review of the (\w+)'s output/.exec(text); if (lr) return `Checking the ${name(lr[1])}'s work.`
  if (/^Check (production revisions|revised tests)/.test(text)) return 'Fixes sent for testing.'
  if (/-review$/.test(from) && from !== 'codex-review') return `The review found problems. Sent back to the ${T} to fix.`
  if (/^Write a regression test/.test(text)) return 'Writing a test for the problem the review found.'
  if (from === 'planner' || from === 'investigator') return `The ${F} gave the ${T} its task.`
  if (from === 'specialist') return `The Specialist answered. Sent to the ${T}.`
  const s = failureSummary(text); if (s && (to === 'builder' || to === 'tester')) return 'Sent back to fix: ' + s + '.'
  return `The ${F} handed the work to the ${T}.`
}
function eventLine(M, e) {
  const r = role(e.role), N = agentName(M, r), text = typeof e.text === 'string' ? e.text : ''
  switch (e.kind) {
    case 'proposal': return 'The plan was ready.'
    case 'approved': return 'The plan was approved.'
    case 'handoff': return handoffLine(M, role(e.from), role(e.to), text)
    case 'working':
      if (e.process === 'subagent') return `A helper started looking things up for the ${name(role(e.lead))}.`
      if (e.process === 'review' && e.lead) return `Checking the ${name(role(e.lead))}'s work.`
      if (/^Running bans/.test(text)) return "Checking your project's rules."
      if (r === 'checks') return 'Running your tests.'
      return LABEL[r] ? `The ${N} started.` : ''
    case 'waiting': { const w = /independent tests/.test(text) ? 'the tests' : /production changes/.test(text) ? 'the changes' : /specialist/i.test(text) ? "the Specialist's answer" : ''; return LABEL[r] ? `The ${N} is waiting${w ? ' for ' + w : ''}.` : '' }
    case 'done': {
      const who = e.process === 'subagent' ? 'A helper' : e.process === 'review' && e.lead ? `The review of the ${name(role(e.lead))}'s work` : `The ${N}`
      if (e.status === 'STOP') return /^Did not start/.test(text) ? `The ${N} didn't run.` : `The ${N} stopped.`
      if (e.status === 'skipped') return `${who} was skipped.`
      const ex = /exited\s+(-?\d+)/.exec(text); if (r === 'checks' && ex) return ex[1] === '0' ? 'Your tests passed.' : 'Your tests failed.'
      const bans = /^Bans:\s*(\d+)/.exec(text); if (bans) return +bans[1] ? plural(+bans[1], 'rule', 'rules') + ' broken.' : 'No rules broken.'
      if (/^No findings/.test(text)) return `${who}: no problems found.`
      const f = /^(\d+) finding/.exec(text); if (f) return `${who}: found ${plural(+f[1], 'problem', 'problems')}.`
      const c = /^Completed in (\d+(?:\.\d+)?)\s*s/.exec(text); if (c) { const s = Math.round(+c[1]); return `${who}: done in ${s > 90 ? plural(Math.round(s / 60), 'minute', 'minutes') : plural(s, 'second', 'seconds')}.` }
      return LABEL[r] || e.process ? `${who} finished.` : ''
    }
    case 'owner': return e.state === 'accepted' ? 'You accepted it.' : e.state === 'sent-back' ? `You sent it back: "${clean(text, 140)}".` : e.held ? 'It is waiting for you, with something left for you to judge.' : 'It passed and is waiting for you.'
    case 'log': {
      const en = e.entry
      if (en === 'plan') return /^Route:/.test(text) ? 'The plan was set.' : ''
      if (en === 'decision') { const m = /The (\w+) (asked for|sent)/.exec(text); return m ? `The ${name(m[1])} used fewer helpers than planned.` : clean(text, 160) }
      if (en === 'tried') { const m = /Round (\d+): revising after (\d+)/.exec(text); return m ? `Try ${m[1]}: fixing ${plural(+m[2], 'problem', 'problems')}.` : clean(text, 160) }
      if (en === 'done') { const m = /^Passed in (\d+) round/.exec(text); return m ? `Passed after ${plural(+m[1], 'try', 'tries')}.` : '' }
      if (en === 'failed') { const m = /^Stopped:\s*(.*)/.exec(text); return m ? 'Stopped. ' + (plainStop(m[1]).why || plainStop(m[1]).what) : '' }
      if (en === 'blocker') return 'Paused: ' + clean(text, 160)
      if (en === 'resume') return 'Picked up again.'
      if (en === 'held') return /Held for the owner:/.test(text) ? 'Held for you. ' + heldPlain(text.replace(/^.*?(?=Held for the owner:)/, '')) : 'Waiting for you: ' + clean(text, 160)
      return ''
    }
    case 'stalled': { const w = typeof e.node === 'string' && M.kinds && (own(M.kinds, e.node) || (M.spec && e.node === 'reviewer')) ? { r: e.node, part: '', id: e.node, name: agentName(M, e.node) } : stallWho(e); return w ? stallLine({ ...w, attempt: +e.attempt === 2 ? 2 : 1 }) : '' }
    case 'intent': return e.state === 'waiting' ? (e.held ? 'Held for you. Checking it against your request.' : 'Passed. Checking it against your request.') : e.state === 'met' ? 'It does what you asked.' : e.state === 'not-met' ? "It doesn't do everything you asked yet: " + clean(text, 140) : e.state === 'held' ? 'A gap is left for you to judge: ' + clean(text, 140) : ''
    case 'node': {
      const W = agentName(M, String(e.node || ''))
      return { opening: `The ${W} is being opened.`, working: `The ${W} started working.`, reviewing: `The ${W}'s work is being reviewed.`, fixing: `The ${W} is fixing what was found.`, done: `The ${W} finished.`, stalled: `The ${W} has gone quiet.` }[e.state] || ''
    }
    case 'helper': { const W = agentName(M, String(e.node || '')); return e.state === 'started' ? `A helper started looking things up for the ${W}.` : e.state === 'finished' ? `A helper finished looking things up for the ${W}.` : e.state === 'none' ? `The ${W} used no helpers: ${clean(text, 140)}` : '' }
    case 'review': case 'gate': {
      const g = e.kind === 'gate' ? e.gate : e.node === 'final-review' ? 'final-review' : 'node', st = e.state, n = Array.isArray(e.findings) ? e.findings.length : 0, bad = st === 'fail' || st === 'revise' || st === 'held'
      const who = g === 'checks' ? 'Your tests' : g === 'bans' ? "Your project's rules" : g === 'reviewer' ? 'The Reviewer' : g === 'final-review' ? 'The final review' : `The review of the ${agentName(M, String(e.node || ''))}'s work`
      if (st === 'running') return g === 'checks' ? 'Running your tests.' : g === 'bans' ? "Checking your project's rules." : g === 'reviewer' ? 'The Reviewer is reading the work.' : g === 'final-review' ? 'A second AI is checking all the work.' : who.replace(/^The review of/, 'Checking') + '.'
      if (st === 'unavailable') return `${who} didn't run.`
      if (st === 'stale') return `${who} didn't count: files changed while it was reading them.`
      if (g === 'checks') return bad ? 'Your tests failed.' : st === 'pass' ? 'Your tests passed.' : ''
      if (g === 'bans') return bad ? 'A project rule was broken.' : st === 'pass' ? 'No rules broken.' : ''
      return bad ? `${who} found ${n ? plural(n, 'problem', 'problems') : 'problems'}.` : st === 'pass' ? `${who} passed.` : ''
    }
    case 'end': return e.status === 'PASS' ? 'Everything passed.' : e.status === 'HELD' ? 'Held for you: not everything passed.' : e.status === 'SETUP NEEDED' ? plainSetup(text).what : plainStop(text).what
    default: return ''
  }
}
// 5.10: what the run learned; `say` only when it needs you
function learnedPlain(M) {
  const out = [], what = e => e.type === 'ban' ? 'rule' : 'test', who = g => ({ checks: 'the tests', reviewer: 'the Reviewer', 'codex-review': 'the second review', 'final-review': 'the final review', bans: 'a project rule', owner: 'you', orchestrator: 'the check against your request', 'builder-review': "the review of the Builder's work", 'tester-review': "the review of the Tester's work" })[g] || 'a later step'
  for (const e of M.events || []) {
    if (!e || typeof e !== 'object') continue
    const t = typeof e.text === 'string' ? e.text : '', u = e.utc || ''
    if (e.kind === 'note') {
      if (e.state === 'refused') out.push({ t: "Couldn't save a lesson: " + (/Memory full/i.test(t) ? 'the lesson list is full.' : clean(t, 160)), utc: u })
      else if (e.needsOwner || e.state === 'proposed') out.push({ t: (e.source === 'agent' ? 'An agent ran into an obstacle: ' : 'Suggested lesson: ') + clean(t, 200), say: e.id ? `Optional: say "approve ${e.id}" to keep the note.` : '', utc: u })
      else out.push({ t: (e.scope === 'global' ? 'Remembered for all your projects: ' : 'Remembered for this project: ') + clean(t, 200), utc: u })
    } else if (e.kind === 'learned') {
      const st = e.state
      if (/^Optional rule/.test(t)) out.push({ t: 'An optional rule is available: "Don\'t justify the workaround. Fix the real problem instead." It\'s off.', tech: 'To use it, say "Turn on the workaround rule".', utc: u })
      else if (st === 'adopted') out.push({ t: e.type === 'ban' ? "Added a rule so this mistake can't come back: " + clean(t.replace(/^Ban:\s*/, ''), 160) : "Added a test so this problem can't come back.", tech: e.id ? `To remove it, say "Undo ${e.id}".` : '', utc: u })
      else if (st === 'proposed') out.push({ t: `Suggested a new ${what(e)}. It needs your OK.`, say: e.id ? `Optional: say "Turn on ${e.id}" to use it.` : '', utc: u })
      else if (st === 'note-only') out.push({ t: 'Kept the new test as an ordinary test.', utc: u })
      else if (st === 'quarantined') out.push({ t: 'Set aside a test that gave different results each time. It still runs.', utc: u })
      else if (st === 'removed') out.push({ t: `Removed ${what(e)} at your request.`, utc: u })
    } else if (e.kind === 'proposed-check') {
      out.push(e.state === 'not-possible' ? { t: 'No automatic test could catch this: ' + clean(t, 160), utc: u } : { t: 'It suggested a new automatic test for this project.', say: 'Optional: say "Add the suggested test."', utc: u })
    } else if (e.kind === 'gap') {
      const passed = (Array.isArray(e.passed) ? e.passed : String(e.passed || '').split(/[,\s]+/)).filter(Boolean).map(who)
      out.push({ t: (passed.length ? 'Missed by ' + passed.join(', ') + '; caught' : 'Caught') + ' by ' + who(e.caughtBy || 'owner') + '. Later reviews will look for it.', utc: u })
    }
  }
  return out
}
// 5.11: the plan, plain
const TEAMSIZE = { small: 'Small team: one simple change.', medium: 'Medium team: a few files or steps.', large: 'Large team: many files.', research: 'Research team: lots of reading.' }
function planPlain(M) {
  if (!M.latest) return null
  const T = M.team, team = []
  if (M.spec) for (const n of M.spec.nodes) { const h = Math.max(0, Math.floor(+n.helpers) || 0); team.push(`${agentName(M, n.id)}: ${h ? plural(h, 'helper', 'helpers') : 'no helpers'}${n.review === false ? ', no second review of its work' : ', and its work gets a second review'}.`) }
  else if (T) {
    if (TEAMSIZE[T.size]) team.push(TEAMSIZE[T.size])
    for (const r of ['builder', 'tester', 'reviewer']) { const t = T[r] || {}, n = Math.max(0, Math.floor(+t.scouts) || 0); team.push(`${name(r)}: ${n ? plural(n, 'helper', 'helpers') : 'no helpers'}${r === 'reviewer' ? '' : t.review === true ? ', and its work gets a second review' : ', no second review of its work'}.`) }
    const f = Math.floor(+T.fixRounds) || 0; if (f) team.push(`Up to ${plural(f, 'extra try', 'extra tries')} to fix problems.`)
    if (typeof T.ownerReview === 'boolean') team.push(T.ownerReview ? 'You check the result at the end.' : "You won't be asked to check the result.")
  }
  // backlog 21: the plan's time budget and the last similar run's time
  const B = M.latest.budget
  if (B && +B.minutes > 0) team.push(`Time budget: ${+B.minutes} minutes${B.lastRun && +B.lastRun.minutes > 0 ? `; the last similar run took ${+B.lastRun.minutes} minutes` : ''}.`)
  const A = M.ambition, later = [...(A ? A.ladder.slice(1).filter(Boolean) : []), ...M.followUps.map(f => f.next)]
  return { done: M.criteria, why: clean(M.reason, 400), team, jobs: M.roles.map(r => ({ b: agentName(M, r), t: M.jobs[r] || ROLE_LINE[r === 'codex-review' && M.finalReview ? 'final' : r] || '' })), goal: A && A.ladder[0] ? A.ladder[0] : '', later, tools: M.proposedTools.map(t => t.name + ' (for the ' + name(t.owner) + ')') }
}
// what is held for you, plain: no file names, no tool names
const heldPlain = t => 'Not everything passed: ' + clean(String(t).replace(/^Held for the owner:\s*/, '').replace(/\s*Waiting for [^.]*\.?$/, '').replace(/\bfinal Codex review\b/g, 'final review').replace(/\bthe orchestrator\b/gi, 'the check against your request').replace(/Codex said REVISE without a FINDING line; its answer is in [^\s)]+/g, "its review's answer couldn't be read").replace(/\.;/g, ';').replace(/\b(the )?Codex review of (\w+)/g, "the review of the $2's work").replace(/turned off by [A-Z_]+=\w+/g, "it's turned off").replace(/\bcodex\b/gi, 'the second AI'), 400).replace(/:\s*-\s*/g, ': ').replace(/[.\s]*$/, '').replace(/([^…])$/, '$1.')
// R20: at rest only what is held, counted per agent; the findings themselves are behind a click (the You panel,
// and each agent's panel with file and line)
function heldCard(M) {
  // a review that did not run is already said by its own truth line (skippedLines); it is not repeated here
  const t = String(M.held || ''), parts = [], said = skippedLines(M).length > 0
  if (!said && /final (Codex )?review did not run/.test(t)) parts.push("The final review didn't run.")
  if (!said) for (const m of t.matchAll(/Codex review of ([A-Z][\w -]{0,40}?) did not run/g)) parts.push(`The review of the ${m[1]}'s work didn't run.`)
  const g = /found a gap it could not close in (\d+) fix/.exec(t); if (g) parts.push(`Your request isn't fully met after ${plural(+g[1], 'try', 'tries')}.`)
  const u = /unresolved findings \((.*)\)/s.exec(t), by = {}
  if (u) for (const seg of u[1].split(/;\s+(?=[A-Z][\w -]{0,40}: )/)) { const m = /^([A-Z][\w -]{0,40}): (.*)$/s.exec(seg.trim()); if (!m) continue; const v = by[m[1]] = by[m[1]] || { n: 0, unread: false }; if (/without a FINDING|could(n't| not) be read/.test(m[2])) v.unread = true; else v.n++ }
  else for (const r of Object.keys(M.peer)) if (M.peer[r].held) { const n = (M.peer[r].findings || []).length; by[agentName(M, r)] = { n, unread: !n } }
  const open = Object.entries(by)
  if (open.length) { const n = open.reduce((x, [, v]) => x + v.n + (v.unread ? 1 : 0), 0); parts.push(`${plural(n, 'review point', 'review points')} left open: ${open.map(([k, v]) => k + (v.unread ? (v.n ? ` (${v.n}, review unreadable)` : ' (review unreadable)') : ` (${v.n})`)).join(', ')}.`) }
  return parts.length ? parts.join(' ') : heldPlain(t)
}
// Everything a person reads at rest, plus the closed Details. Pure: the page only lays it out.
function plain(M) {
  const P = { title: shortTitle(M), task: M.task || '', banner: M.demo ? 'This is a replay of an earlier run. No AI is working right now.' : '', chip: 'Waiting', heading: 'Nothing running yet', now: 'This window shows your AI team at work once you ask for something in the chat.', why: '', say: [], extra: [], nodes: {} }
  const sv = sessionView(M), st = M.state, ended = !!M.outcome
  if (st === 'Planning') Object.assign(P, { chip: 'Planning', heading: 'Making a plan', now: 'The Planner is turning your request into a plan.' })
  else if (st === 'Awaiting approval') Object.assign(P, { chip: 'Waiting for your OK', heading: 'Plan ready', now: 'The plan is ready. Nothing has started yet.', say: ['"Go" to start, or say what to change.'] })
  else if (st === 'Ready to start') Object.assign(P, { chip: 'Starts by itself', heading: 'Plan ready', now: 'The plan is ready and will start by itself.' })
  else if (st === 'Approved') Object.assign(P, { chip: 'Starting', heading: 'Starting', now: 'The plan is approved and about to start.' })
  else if (st === 'Running') Object.assign(P, { chip: 'Working', heading: 'Working', now: M.stall ? stallLine(M.stall) : nowWorking(M) })
  else if (st === 'Checking the result' && M.held) Object.assign(P, { chip: 'Checking', heading: 'Checking it against your request', now: heldCard(M) + ' Now checking that it does what you asked.' })
  else if (st === 'Checking the result') Object.assign(P, { chip: 'Checking', heading: 'Checking it against your request', now: 'The tests and reviews passed. Now checking that it does what you asked.' })
  else if (st === 'Not what you asked') Object.assign(P, { chip: 'Fixing', heading: 'Not what you asked yet', now: "It passed the tests, but it doesn't do everything you asked yet. Next, the Planner plans a fix.", why: 'Missing: ' + clean(M.intent.text, 160) })
  else if (st === 'Not responding') Object.assign(P, { chip: 'Not responding', heading: 'Stopped responding', now: 'The run stopped responding.', why: `Nothing has come from it for ${Math.max(2, Math.floor(M.beat.beatAge / 60))} min.`, say: ['"Why did it stop?"'] })
  else if ((st === 'Waiting for your review' || st === 'HELD') && M.held) Object.assign(P, { chip: 'Needs you', heading: 'Held for you to check', now: heldCard(M), say: ['"Show me what changed."', '"Accept" if it\'s right, or say what\'s wrong in your own words.'] })
  else if (st === 'Waiting for your review') Object.assign(P, { chip: 'Needs you', heading: 'Ready for you to check', now: 'Everything passed. Look at the changes first, then decide.', say: ['"Show me what changed."', '"Accept" if it\'s right, or say what\'s wrong in your own words.'] })
  else if (st === 'Sent back') Object.assign(P, M.status.planner === 'working' ? { chip: 'Planning', heading: 'Making a plan', now: 'The Planner is making the plan.' } : { chip: 'Sent back', heading: 'You sent it back', now: 'Next, the Planner plans a fix.' })
  else if (st === 'Accepted') { const n = M.owners.filter(o => o.state === 'sent-back').length; Object.assign(P, { chip: 'Done', heading: 'Done', now: n ? `You accepted it after ${n === 1 ? 'one fix' : n + ' fixes'}.` : 'You accepted the result.', say: ['"Show me the result."'] }) }
  else if (st === 'PASS') Object.assign(P, { chip: 'Done', heading: 'Done', now: 'Everything passed.' + (M.roles.includes('you') ? '' : " This run didn't wait for your review."), say: ['"Show me the result."'] })
  else if (st === 'SETUP NEEDED') { const s = plainSetup(M.outcome.text); Object.assign(P, { chip: s.chip, heading: s.heading, now: s.what, why: s.why, say: [s.say] }) }
  else if (ended) { const s = plainStop(M.outcome.text); Object.assign(P, { chip: s.chip, heading: s.heading, now: s.what, why: s.why, say: [s.say] }) }
  // a blocker the orchestrator logged, with no resume after it, pauses a live run
  if (sv.blocked && !ended) Object.assign(P, { chip: 'Needs you', heading: 'Paused for you', now: 'The work is paused until you answer.', why: 'Why: ' + clean(sv.blocked.t, 160), say: ['"Answer in the chat."'] })
  // truth beats calm: a skipped review is said whenever the run ended or waits for you
  if (ended || st === 'Waiting for your review') P.extra = skippedLines(M)
  // a pass with a review that did not run never reads "Everything passed"
  if (P.extra.length) P.now = P.now.replace(/^(Everything passed|The tests and reviews passed)\./, 'Everything that ran passed.')
  if (M.intent && M.intent.state === 'met') P.now = P.now.replace(/^Everything passed\./, 'Everything passed, and it does what you asked.')
  if (M.intent && M.intent.state === 'held' && st === 'Waiting for your review') P.why = "It passed the tests, but it still doesn't fully do what you asked: " + clean(M.intent.text, 160)
  // a fix round after the check found a gap says what it fixes
  const fix = !ended && M.latest && M.latest.intentFix
  if (fix && !P.why && fix.gap) P.why = 'This round fixes what was missing: ' + clean(String(fix.gap), 160)
  P.learned = learnedPlain(M)
  if (ended && !['Waiting for your review', 'Checking the result', 'Not what you asked'].includes(st)) { for (const l of P.learned) if (l.say) P.say.push(clean(l.t, 90) + ' ' + l.say); for (const l of M.log.filter(l => l.entry === 'held')) P.say.push('Answer in the chat: ' + clean(l.text, 120)) }
  // a replay: the banner says what this is; nobody is waiting for an answer (truth lines stay)
  // a heading always leads the card, never repeating the chip
  if (P.heading === P.chip) P.heading = { Working: 'Right now', Stopped: 'What happened', Done: 'Finished' }[P.chip] || ''
  // contract A20: how long ago the live run last did anything
  P.activity = st === 'Running' && M.beat && !M.demo ? (M.beat.age < 60 ? 'Last activity just now.' : `Last activity ${Math.floor(M.beat.age / 60)} min ago.`) : ''
  if (M.demo) Object.assign(P, { chip: 'Demo', heading: '', now: '', why: '', say: [] })
  for (const r of M.roles) P.nodes[r] = nodeWord(M, r)
  P.plan = planPlain(M)
  P.happened = (M.events || []).filter(e => e && typeof e === 'object').map(e => ({ utc: e.utc || '', t: eventLine(M, e) })).filter(x => x.t)
  return P
}
// what is read at rest: header, banner and status card (node labels are counted on their own)
const WHERE = 'Type it in the chat where you asked for this. This window only shows progress.'
const atRest = P => [P.banner, 'Vibe Loop', P.title, P.chip, P.heading, P.now, P.why, P.activity, ...P.extra, ...(P.say.length ? ['Say this in your chat', ...P.say, WHERE] : [])].filter(Boolean)

// ---------- layout and routing (pure) ----------
// Route depth is the column; parallel work shares a column, ordered by the mean row of its inputs.
// Forward edges leave the right side and enter the left (bottom and top when stacked); returns arc above
// (on the left when stacked). Labels sit below the node on desktop, beside it when stacked. The board
// takes the graph's own height. Nothing here reads the page.
const isBack = (L, a, b) => L.depth[a] >= L.depth[b]
function layoutGraph(M, W, stacked, room) {
  const depth = { planner: 0 }
  for (let k = 0; k < M.roles.length; k++) for (const [a, b, kind] of M.edges) if (kind !== 'revise' && kind !== 'extra' && kind !== 'sendback' && depth[a] != null && (depth[b] == null || depth[b] < depth[a] + 1)) depth[b] = depth[a] + 1
  for (const r of M.roles) if (depth[r] == null) depth[r] = 0
  const cols = {}; for (const r of M.roles) (cols[depth[r]] = cols[depth[r]] || []).push(r)
  const n = Math.max(...Object.keys(cols).map(Number)) + 1, row = {}
  for (let d = 0; d < n; d++) {
    const list = cols[d] || []
    const bary = r => { const ins = M.edges.filter(e => e[1] === r && e[2] !== 'revise' && e[2] !== 'extra' && e[2] !== 'sendback' && row[e[0]] != null).map(e => row[e[0]]); return ins.length ? ins.reduce((s, v) => s + v, 0) / ins.length : 0 }
    list.map((r, i) => ({ r, b: bary(r), i })).sort((x, y) => x.b - y.b || x.i - y.i).forEach((o, j) => { row[o.r] = j - (list.length - 1) / 2 })
  }
  // desktop rows share the height the title and timeline leave (room); 250 when the page is not known
  const rowSpan = Math.max(...Object.values(row)) - Math.min(...Object.values(row))
  const R = stacked ? 11 : 12, PITCH = stacked ? (rowSpan > 1 ? Math.min(2 * W * .26, (W - 60) / rowSpan) : 2 * W * .26) : rowSpan && room ? Math.max(200, Math.min(320, (room - 170) / rowSpan)) : 250
  const rad = r => ty(r, M).r * (stacked ? 1.3 : 1.8) * (M.status[r] === 'working' ? 1.2 : 1)   // the working role is the largest mark
  // how far the symbol reaches from its centre along the edge direction (x wide, y stacked) and below it
  const reach = r => { const t = ty(r, M).sym, q = rad(r); return t === 'capsule' ? q * 1.3 : t === 'gate' ? (stacked ? q + 2 : 3.5) : t === 'diamond' ? q * 1.2 : t === 'tri' ? q * 1.1 : q }
  const below = r => { const t = ty(r, M).sym, q = rad(r); return t === 'capsule' ? q * .75 : t === 'gate' ? q + 2 : t === 'diamond' ? q * 1.2 : t === 'tri' ? q * .65 : q }
  // a lead with helpers keeps a clear ring for their orbit: just outside its working arc and focus ring
  const orbitR = r => (M.scouts[r] || []).length ? Math.max(rad(r), below(r)) + 21 : 0
  const satS = r => 2.3   // a 4 to 5 px point: tiny, but seen in a still
  const keep = r => Math.max(Math.max(rad(r), below(r)) + 12, orbitR(r) ? orbitR(r) + satS(r) + 6 : 0)
  const labOff = r => Math.max(below(r) + 8, orbitR(r) ? orbitR(r) + satS(r) + 6 : 0)
  const symbol = r => { const t = ty(r, M).sym, q = rad(r); return t === 'hex' ? poly(6, q, Math.PI / 6) : t === 'diamond' ? poly(4, q * 1.2, 0) : t === 'tri' ? poly(3, q * 1.25, -Math.PI / 2) : t === 'oct' ? poly(8, q * 1.05, Math.PI / 8) : t === 'square' ? `M${-q * .88 + 1.2},${-q * .88}h${q * 1.76 - 2.4}a1.2,1.2 0 0 1 1.2,1.2v${q * 1.76 - 2.4}a1.2,1.2 0 0 1 -1.2,1.2h${-q * 1.76 + 2.4}a1.2,1.2 0 0 1 -1.2,-1.2v${-q * 1.76 + 2.4}a1.2,1.2 0 0 1 1.2,-1.2z` : t === 'gate' ? `M-3.5,${-q - 2}h7v${2 * q + 4}h-7z` : t === 'capsule' ? `M${-q * 1.3 + q * .75},${-q * .75}h${2 * q * 1.3 - q * 1.5}a${q * .75},${q * .75} 0 0 1 0,${q * 1.5}h${-(2 * q * 1.3 - q * 1.5)}a${q * .75},${q * .75} 0 0 1 0,${-q * 1.5}z` : `M${q},0A${q},${q} 0 1 1 ${-q},0A${q},${q} 0 1 1 ${q},0z` }
  const STEP = stacked ? 140 : Math.min(240, (W - 200) / Math.max(1, n - 1))
  const hasUpper = Object.values(row).some(v => v < 0), col = r => depth[r]
  const pos = {}
  for (const r of M.roles) pos[r] = stacked ? { x: W / 2 + row[r] * PITCH, y: 64 + depth[r] * STEP } : { x: 92 + depth[r] * STEP, y: 70 + (hasUpper ? PITCH / 2 : 0) + row[r] * PITCH }
  // A skip (a forward line along one row that passes other roles there) is one shallow bow on the side away
  // from the returns: below the row, right of it when stacked.
  const overRow = ([a, b]) => col(a) < col(b) && row[a] === row[b] && M.roles.some(r => row[r] === row[a] && col(r) > col(a) && col(r) < col(b))
  // a return whose ends sit on the main row and the lower row (right of the spine when stacked) bows on that
  // side, so it never drops through the roles above it; every other return arcs above (left of the spine)
  const lowBack = {}
  for (const [a, b] of M.edges) if (col(a) >= col(b) && Math.min(row[a], row[b]) >= 0 && Math.max(row[a], row[b]) > 0) lowBack[a + '>' + b] = true
  // Two lines on one side whose spans interleave would have to cross, so a skip that would cut one already
  // below takes the other side when nothing there cuts it; skips that share an end nest instead.
  const span = ([a, b]) => [Math.min(col(a), col(b)), Math.max(col(a), col(b))]
  const cuts = (x, y) => { const [a, b] = span(x), [c, d] = span(y); return (a < c && c < b && b < d) || (c < a && a < d && d < b) }
  const lower = M.edges.filter(([a, b]) => lowBack[a + '>' + b]), upper = M.edges.filter(([a, b]) => col(a) >= col(b) && !lowBack[a + '>' + b])
  const skipSide = {}
  M.edges.filter(overRow).forEach((e, k) => { skipSide[e[0] + '>' + e[1]] = { k, side: 1 } })
  // returns arc over their ends: move everything down until the highest arc and its word fit
  if (!stacked) {
    const arcH = ([a, b]) => 48 + 16 * (Math.max(1, col(a) - col(b)) - 1)
    const apex = Math.min(Infinity, ...M.edges.filter(([a, b]) => col(a) >= col(b) && !lowBack[a + '>' + b]).map(e => Math.min(pos[e[0]].y, pos[e[1]].y) - Math.max(rad(e[0]), rad(e[1])) - 9 - .75 * arcH(e)))
    if (apex < 34) for (const r of M.roles) pos[r].y += 34 - apex
  }
  const last = M.roles.filter(r => depth[r] === n - 1 && row[r] === 0)[0] || M.roles.find(r => depth[r] === n - 1)
  // start: the task that started the run; end: its outcome. Both sit on the spine.
  let T = { start: stacked ? { x: W / 2, y: pos.planner.y - 50 } : { x: pos.planner.x - 52, y: pos.planner.y }, end: stacked ? { x: W / 2, y: pos[last].y + (last === 'you' ? 100 : 70) } : { x: pos[last].x + 82, y: pos[last].y } }
  // clear room under the graph so the hover reveal always has a free spot (v2 asked 74 on desktop; 170 measured)
  let height = Math.max(T.end.y, ...M.roles.map(r => pos[r].y)) + Math.max(R, ...M.roles.map(below)) + (stacked ? 160 : 170)
  const passing = r => M.edges.filter(([a, b]) => col(a) < col(r) && col(r) < col(b) && row[a] !== 0).map(([a]) => Math.sign(row[a]))
  // stacked: spine returns run on the left, so a spine role that ends one keeps its label on the right
  const spineReturnEnd = r => M.edges.some(([a, b]) => (col(a) >= col(b) || overRow([a, b])) && row[a] === 0 && row[b] === 0 && (a === r || b === r))
  const labSide = {}, forced = {}
  const crowd = r => stacked && cols[depth[r]].length > 2
  const side = r => !stacked ? labSide[r] || 'below' : crowd(r) ? 'below' : labSide[r] ? labSide[r] : row[r] < 0 ? 'left' : row[r] > 0 ? 'right' : !spineReturnEnd(r) && passing(r).includes(1) && !passing(r).includes(-1) ? 'left' : 'right'
  const labelWidth = r => !stacked ? Math.min(150, STEP - 16) : crowd(r) ? PITCH - 12 : row[r] !== 0 ? W * .24 - rad(r) - 16 : cols[depth[r]].length > 1 || passing(r).includes(side(r) === 'right' ? 1 : -1) ? PITCH / 2 - rad(r) - 12 : W / 2 - rad(r) - 16
  // a side-branch label sits 4 px further out, clear of the return arrowheads that enter that branch from below
  const gap = r => Math.max(rad(r) + (stacked && row[r] !== 0 ? 14 : 10), orbitR(r) ? orbitR(r) + satS(r) + 6 : 0)
  // a label's text block, estimated from its words (Node has no layout engine; the page checks the real boxes)
  const labBox = (r, at = pos) => {
    const lw = labelWidth(r), wd = roleWord(M, r) || '', wW = 6.7 * wd.length, nW = 8 * roleName(M, r).length
    const sn = sessionOf(M, r), lines = Math.max(1, Math.ceil(wW / lw)) + (r === 'planner' && M.lessonsUsed && M.lessonsUsed.length ? 1 : 0) + (sn ? Math.ceil(6.2 * sn.length / lw) : 0)
    const w = Math.min(lw, Math.max(nW, wW)), h = 19 + 17 * lines, p = at[r], sd = side(r)
    if (sd === 'below') return { x0: p.x - w / 2, x1: p.x + w / 2, y0: p.y + labOff(r), y1: p.y + labOff(r) + h }
    if (sd === 'above') return { x0: p.x - w / 2, x1: p.x + w / 2, y0: p.y - labOff(r) - h, y1: p.y - labOff(r) }
    return sd === 'right' ? { x0: p.x + gap(r), x1: p.x + gap(r) + w, y0: p.y - 10, y1: p.y - 10 + h } : { x0: p.x - gap(r) - w, x1: p.x - gap(r), y0: p.y - 10, y1: p.y - 10 + h }
  }
  const L = { crowd, M, W, stacked, depth, row, cols, pos, R, PITCH, STEP, height, last, T, side, labelWidth, gap, rad, reach, below, symbol, skipSide, lowBack, labBox, forced, orbitR, satS, keep, labOff, above: () => false }
  // fit the bows once, shortest first so a longer one goes round the shorter ones; then make room for them
  const bows = M.edges.filter(([a, b]) => skipSide[a + '>' + b] || lowBack[a + '>' + b]).sort((x, y) => (span(x)[1] - span(x)[0]) - (span(y)[1] - span(y)[0]))
  // A label goes on the side of its role where no line runs through it: below (right when stacked) when that
  // is clear, else the other side when that is clear. With lines through both, it stays where it was and
  // relies on its knock-out. Skips and lower returns are fitted round the labels afterwards.
  const lines = M.edges.filter(([a, b]) => !skipSide[a + '>' + b] && !lowBack[a + '>' + b]).map(e => { const S = routeEdge(L, e); return { ends: [e[0], e[1]], Q: Array.from({ length: Math.ceil(pathLength(S) / 3) + 1 }, (_, j, n = Math.ceil(pathLength(S) / 3)) => pathAt(S, j / n)) } })
  const through = r => { const x = labBox(r); return lines.reduce((n, l) => n + l.Q.filter(q => !l.ends.some(o => Math.hypot(q.x - pos[o].x, q.y - pos[o].y) < rad(o) + 4) && q.x > x.x0 - 3 && q.x < x.x1 + 3 && q.y > x.y0 - 3 && q.y < x.y1 + 3).length, 0) }
  const onDisc = r => { const x = labBox(r); return M.roles.some(o => o !== r && pos[o].x + keep(o) - 12 > x.x0 && pos[o].x - keep(o) + 12 < x.x1 && pos[o].y + keep(o) - 12 > x.y0 && pos[o].y - keep(o) + 12 < x.y1) }
  for (const r of M.roles) {
    if (crowd(r)) { forced[r] = true; continue }
    const first = side(r), other = stacked ? (first === 'right' ? 'left' : 'right') : first === 'below' ? 'above' : 'below'
    const n1 = through(r)
    if (!n1) continue
    labSide[r] = other; const n2 = onDisc(r) || (stacked && row[r] === 0 && labelWidth(r) < 40) ? Infinity : through(r)
    if (n2) { labSide[r] = first; forced[r] = true }
  }
  // room for labels above the top row
  if (!stacked) {
    const top = Math.min(...M.roles.map(r => labBox(r).y0)), sh = Math.max(0, 8 - top)
    if (sh) { for (const r of M.roles) pos[r].y += sh; T = L.T = { start: { ...T.start, y: T.start.y + sh }, end: { ...T.end, y: T.end.y + sh } }; L.height = height += sh }
  }
  if (bows.length) {
    // a skip takes a side where it cuts no line already there; with both free, the side where it fits more
    // cleanly (on a narrow screen that is usually the side without the labels)
    L.arcK = {}
    for (const e of bows) {
      const key = e[0] + '>' + e[1], sk = skipSide[key]
      if (!sk) { L.arcK[key] = bowFit(L, e); continue }
      const sides = [1, -1].filter(v => !(v > 0 ? lower : upper).some(x => cuts(x, e)))
      const fits = (sides.length ? sides : [1]).map(v => { sk.side = v; return { v, f: bowFit(L, e) } }).sort((x, y) => x.f.n - y.f.n || x.f.depth - y.f.depth || y.v - x.v)
      sk.side = fits[0].v; L.arcK[key] = fits[0].f; (sk.side > 0 ? lower : upper).push(e)
    }
    const pts = bows.flatMap(e => { const S = routeEdge(L, e); return Array.from({ length: 25 }, (_, i) => cubicAt(S[0], i / 24)) })
    if (!stacked) {
      const sh = Math.max(0, 34 - (Math.min(...pts.map(q => q.y)) - 14))
      if (sh) { for (const r of M.roles) pos[r].y += sh; T = L.T = { start: { ...T.start, y: T.start.y + sh }, end: { ...T.end, y: T.end.y + sh } }; L.height = height += sh }
      L.height = Math.max(L.height, Math.max(...pts.map(q => q.y)) + sh + 120)
    }
  }
  return L
}
// A skip, and a return between the main and the lower row, is one shallow bow on its own side. It leaves
// each end at a slant, close to the flow, so it passes beside the end roles' labels rather than through them,
// and goes just deep enough to clear every role and label it passes and every bow already fitted (shorter
// ones first, so bows nest). The fit is worked out once per layout and kept while roles move.
const bowAt = (A, B, f, st, sd) => {
  // in the frame of the line from end to end: along it (u) and across it, towards the bow's side (n)
  const cx = B.x - A.x, cy = B.y - A.y, l = Math.hypot(cx, cy) || 1, u = { x: cx / l, y: cy / l }
  let n = { x: -u.y, y: u.x }; if ((st ? n.x : n.y) * sd < 0) n = { x: -n.x, y: -n.y }
  const p = Math.cos(f.th) * f.t, q = Math.sin(f.th) * f.t
  return [[A, { x: A.x + p * u.x + q * n.x, y: A.y + p * u.y + q * n.y }, { x: B.x - p * u.x + q * n.x, y: B.y - p * u.y + q * n.y }, B]]
}
const bowSide = (L, a, b) => L.depth[a] >= L.depth[b] ? 1 : L.skipSide[a + '>' + b].side
function bowFit(L, e) {
  const [a, b] = e, P = L.pos, st = L.stacked, sd = bowSide(L, a, b), len = Math.hypot(P[b].x - P[a].x, P[b].y - P[a].y)
  const others = L.M.roles.filter(r => r !== a && r !== b), boxes = L.M.roles.map(r => { const q = L.labBox(r), m = r === a || r === b ? 2 : 5; return { x0: q.x0 - m, x1: q.x1 + m, y0: q.y0 - m, y1: q.y1 + m } })
  // every other line: the bows already fitted, the returns and the forward lines
  const isBow = ([x, y]) => L.skipSide[x + '>' + y] || (L.depth[x] >= L.depth[y] && L.lowBack[x + '>' + y])
  // (each sampled every few px; the stretch next to a role both lines touch is free)
  const fitted = L.M.edges.filter(x => x !== e && (!isBow(x) || (L.arcK && L.arcK[x[0] + '>' + x[1]]))).map(([x, y, k]) => { const S = routeEdge(L, [x, y, k]); return { ends: [x, y].filter(r => r === a || r === b).map(r => P[r]), Q: Array.from({ length: Math.ceil(pathLength(S) / 4) + 1 }, (_, j, n = Math.ceil(pathLength(S) / 4)) => pathAt(S, j / n)) } })
  const near = (q, c, d) => Math.hypot(q.x - c.x, q.y - c.y) < d
  // the other lines' points in an 8 px grid, so each test looks only at its own cell and the eight around it
  const grid = new Map(), cell = (x, y) => Math.floor(x / 8) + ',' + Math.floor(y / 8)
  for (const f of fitted) for (const o of f.Q) { if (f.ends.some(c => near(o, c, L.R + 40))) continue; const k = cell(o.x, o.y); (grid.get(k) || grid.set(k, []).get(k)).push(o) }
  const crowd = q => { const cx = Math.floor(q.x / 8), cy = Math.floor(q.y / 8); for (let i = -1; i <= 1; i++) for (let j = -1; j <= 1; j++) { const g = grid.get((cx + i) + ',' + (cy + j)); if (g && g.some(o => near(q, o, 8))) return true } return false }
  const faults = (S, stop = Infinity) => {
    let n = 0, m = Math.ceil(segLen(S) / 4)
    for (let i = 1; i < m; i++) {
      const q = cubicAt(S, i / m)
      if (near(q, P[a], L.rad(a) + 4) || near(q, P[b], L.rad(b) + 4)) continue
      if (others.some(r => near(q, P[r], L.keep(r)))) n += 3
      if (boxes.some(x => q.x > x.x0 && q.x < x.x1 && q.y > x.y0 && q.y < x.y1)) n++
      if (crowd(q)) n += 2
      if (st && (q.x < 8 || q.x > L.W - 8)) n += 3
      if (n > stop) return n
    }
    return n
  }
  // the controls go at most halfway (further would bend the line the other way); at halfway the bow is a rounded
  // V, shallow by the ends and deep in the middle. The shallowest clear bow wins, else the one with the fewest faults
  const C = []
  for (let d = 10; d <= 70; d += 4) for (let t = 24; Math.cos(d * Math.PI / 180) * t <= len / 2 + .5; t += 4) C.push({ t, th: d * Math.PI / 180, depth: .75 * t * Math.sin(d * Math.PI / 180) })
  C.sort((x, y) => x.depth - y.depth || x.th - y.th)
  const shape = f => bowAt(P[a], P[b], f, st, sd)[0]
  let best = C.find(f => faults(shape(f), 0) === 0)
  if (best) return { t: best.t, th: best.th, bow: true, clear: true, n: 0, depth: best.depth }
  best = null
  for (const f of C) { const n = faults(shape(f), best ? best.n : Infinity); if (!best || n < best.n) best = { ...f, n } }
  return { t: best.t, th: best.th, bow: true, clear: false, n: best.n, depth: best.depth }
}
// The line grammar (shape carries meaning: straight = main path, S = branch or join, arc = going back).
// Every line runs centre to centre under the roles, whose black bodies hide its ends, so it meets each
// rim on the role's centre axis. One flow axis: left to right, top to bottom when stacked.
//   same row: straight;
//   changing row (skips too): one S, controls at half a step's gap, so fork and merge legs mirror;
//   going back: one plain arc above the spine (left when stacked), perpendicular at both ends, height
//   48 + 16 per extra step, so longer returns nest outside shorter ones;
//   a forward line along a row past other roles: the same arc on the other side (below; right when stacked).
// Optional lines use the forward shape; only the dash differs. One curvature scale, no per-edge tuning.
function routeEdge(L, e, at = L.pos) {
  const [a, b] = e, { stacked, depth: col } = L, A = { x: at[a].x, y: at[a].y }, B = { x: at[b].x, y: at[b].y }
  const back = col[a] >= col[b], away = !back && L.skipSide[a + '>' + b]
  if (away || (back && L.lowBack[a + '>' + b])) { const memo = L.arcK || (L.arcK = {}), key = a + '>' + b; if (memo[key] == null) memo[key] = bowFit(L, e); return bowAt(A, B, memo[key], stacked, bowSide(L, a, b)) }
  if (!back && !away) {
    // half a step's gap: a skip turns within one step at each end, so it never hugs a role's axis line on the way
    const n = Math.max(1, col[b] - col[a]), k = (stacked ? B.y - A.y : B.x - A.x) / (2 * n)
    return stacked ? [[A, { x: A.x, y: A.y + k }, { x: B.x, y: B.y - k }, B]] : [[A, { x: A.x + k, y: A.y }, { x: B.x - k, y: B.y }, B]]
  }
  const h = 48 + 16 * (Math.max(1, Math.abs(col[a] - col[b])) - 1) + (away ? 48 * away.k : 0), sd = back && !L.lowBack[a + '>' + b] ? -1 : 1
  // an arc that spans other columns grows, one curvature scale at a time, until it clears every role it
  // passes by 14 px on its side; it stays one plain arc, so longer returns still nest outside shorter ones
  const lo = Math.min(col[a], col[b]), hi = Math.max(col[a], col[b]), passed = L.M.roles.filter(r => col[r] > lo && col[r] < hi && at[r])
  // a passed role that ends a shorter return inside this span keeps that arc's reach too, so the two nest
  const inner = r => Math.max(0, ...L.M.edges.filter(x => x !== e && col[x[0]] >= col[x[1]] && (x[0] === r || x[1] === r) && Math.min(col[x[0]], col[x[1]]) >= lo && Math.max(col[x[0]], col[x[1]]) <= hi).map(x => .75 * (48 + 16 * (Math.max(1, col[x[0]] - col[x[1]]) - 1)) + 10))
  const g = r => Math.max(Math.max(L.rad(r), L.below(r)) + 14 + inner(r), L.keep(r) + 2)
  const arc = k => stacked ? (x => [[A, { x, y: A.y }, { x, y: B.y }, B]])(sd < 0 ? Math.min(A.x, B.x) - k : Math.max(A.x, B.x) + k) : (y => [[A, { x: A.x, y }, { x: B.x, y }, B]])(sd < 0 ? Math.min(A.y, B.y) - k : Math.max(A.y, B.y) + k)
  // ... and every forward line inside its span (an arc encloses a fork rather than cutting through it).
  // The size is worked out once on the layout and kept while roles move, so a drag stays cheap.
  const key = a + '>' + b, memo = L.arcK || (L.arcK = {})
  if (memo[key] == null) {
    const P = L.pos, ends = [P[a], P[b]], fw = L.M.edges.filter(x => col[x[0]] < col[x[1]] && !L.skipSide[x[0] + '>' + x[1]] && col[x[0]] >= lo && col[x[1]] <= hi).map(x => { const S = routeEdge(L, x); return Array.from({ length: 25 }, (_, i) => cubicAt(S[0], i / 24)) })
    const arcAt = k => stacked ? [[P[a], { x: sd < 0 ? Math.min(P[a].x, P[b].x) - k : Math.max(P[a].x, P[b].x) + k, y: P[a].y }, { x: sd < 0 ? Math.min(P[a].x, P[b].x) - k : Math.max(P[a].x, P[b].x) + k, y: P[b].y }, P[b]]] : [[P[a], { x: P[a].x, y: sd < 0 ? Math.min(P[a].y, P[b].y) - k : Math.max(P[a].y, P[b].y) + k }, { x: P[b].x, y: sd < 0 ? Math.min(P[a].y, P[b].y) - k : Math.max(P[a].y, P[b].y) + k }, P[b]]]
    const clear = S => { for (let i = 1; i < 48; i++) { const p = cubicAt(S[0], i / 48); if (ends.some(c => Math.hypot(p.x - c.x, p.y - c.y) < 44)) continue; if (passed.some(r => Math.hypot(p.x - P[r].x, p.y - P[r].y) < g(r))) return false; if (fw.some(Q => Q.some(q => Math.hypot(p.x - q.x, p.y - q.y) < 12))) return false } return true }
    let k = h; for (let n = 0; n < 30 && (passed.length || fw.length) && !clear(arcAt(k)); n++) k += 16
    memo[key] = k
  }
  return arc(memo[key])
}
// the start line into the planner and the end line out of the last role, centre to centre, straight
function termEdge(L, which, at = L.pos) {
  const { T, last } = L, seg = (p, q) => [p, { x: p.x + (q.x - p.x) / 3, y: p.y + (q.y - p.y) / 3 }, { x: p.x + 2 * (q.x - p.x) / 3, y: p.y + 2 * (q.y - p.y) / 3 }, q]
  return which === 'start' ? [seg({ ...T.start }, { x: at.planner.x, y: at.planner.y })] : [seg({ x: at[last].x, y: at[last].y }, { ...T.end })]
}
const cubicAt = (P, u) => { const v = 1 - u; return { x: v ** 3 * P[0].x + 3 * v * v * u * P[1].x + 3 * v * u * u * P[2].x + u ** 3 * P[3].x, y: v ** 3 * P[0].y + 3 * v * v * u * P[1].y + 3 * v * u * u * P[2].y + u ** 3 * P[3].y } }
const segLen = P => { let l = 0, p = P[0]; for (let i = 1; i <= 12; i++) { const q = cubicAt(P, i / 12); l += Math.hypot(q.x - p.x, q.y - p.y); p = q } return l }
function pathAt(S, u) { const Ls = S.map(segLen), T = Ls.reduce((x, y) => x + y, 0); let d = u * T; for (let i = 0; i < S.length; i++) { if (d <= Ls[i] || i === S.length - 1) return cubicAt(S[i], Math.min(1, d / (Ls[i] || 1))); d -= Ls[i] } }
const pathLength = S => S.map(segLen).reduce((x, y) => x + y, 0)
const pathD = S => `M${S[0][0].x},${S[0][0].y}` + S.map(P => ` C${P[1].x},${P[1].y} ${P[2].x},${P[2].y} ${P[3].x},${P[3].y}`).join('')
// a moved or live edge tapers from sender (w0) to recipient (w1): direction reads along its length
function taper(S, w0, w1) {
  const N = 32, Lf = [], Rb = []
  for (let i = 0; i <= N; i++) {
    const u = i / N, p = pathAt(S, u), q = pathAt(S, Math.min(1, u + .01)), o = pathAt(S, Math.max(0, u - .01)), dx = q.x - o.x, dy = q.y - o.y, l = Math.hypot(dx, dy) || 1, w = (w0 + (w1 - w0) * u) / 2
    Lf.push(`${p.x - dy / l * w},${p.y + dx / l * w}`); Rb.unshift(`${p.x + dy / l * w},${p.y - dx / l * w}`)
  }
  return 'M' + Lf.join(' L') + ' L' + Rb.join(' L') + 'Z'
}

// reduced motion, read live; Node (tests) has no matchMedia
const RM = typeof matchMedia === 'function' ? matchMedia('(prefers-reduced-motion: reduce)') : { matches: false }
// ---------- node-and-string physics ----------
// Kept: grab, critically damped hold, elliptical ceiling, hop-by-hop ripple that tows but never pushes,
// under-damped slosh, settle home, the string bow. Left out: idle sway and twinkle (motion with no run data).
const PH = { k: 40, R: 36, capX: 76, capY: 52, loss: 1.5, slow: 1, cord: .35, reach: 400, hold: 22, spread: .35, zeta: 1.08, slosh: .5 }
const hash = (i, s) => { const v = Math.sin(i * 127.1 + s * 311.7) * 43758.5453; return v - Math.floor(v) }
function createSim(homes, links) {
  const nb = homes.map(() => [])
  for (const [a, b] of links) if (a !== b && !nb[a].includes(b)) { nb[a].push(b); nb[b].push(a) }
  return { nb, held: -1, src: -1, gx: 0, gy: 0, N: homes.map((h, i) => ({ hx: h.x, hy: h.y, x: h.x, y: h.y, vx: 0, vy: 0, ax: h.x, ay: h.y, beat: .9 + .2 * hash(i, 3), hop: -1, up: [], keep: 0 })) }
}
const soft = (d, cap) => { const a = cap / 2, m = Math.abs(d); return m <= a ? d : Math.sign(d) * (a + (cap - a) * Math.tanh((m - a) / (cap - a))) }
const eased = r => r <= 1 / 3 ? r : 1 / 3 + 2 / 3 * (1 - Math.exp(-(r - 1 / 3) / (2 / 3)))
function hopsFrom(s, i) {
  s.N.forEach(d => { d.hop = -1 }); s.N[i].hop = 0; const q = [i]
  for (let k = 0; k < q.length; k++) for (const j of s.nb[q[k]]) if (s.N[j].hop < 0) { s.N[j].hop = s.N[q[k]].hop + 1; q.push(j) }
  const H = s.N[q[q.length - 1]].hop
  s.N.forEach((d, j) => {
    d.up = d.hop > 0 ? s.nb[j].filter(m => s.N[m].hop === d.hop - 1).map(m => { const ex = s.N[m].hx - d.hx, ey = s.N[m].hy - d.hy, l = Math.hypot(ex, ey) || 1; return { m, ex: ex / l, ey: ey / l, f: Math.exp(-((l / PH.reach) ** 4)) } }) : []
    d.keep = d.hop > 0 ? ((H - d.hop) / (H - d.hop + 1)) ** PH.loss : 0
  })
}
function grab(s, i) { if (s.src !== i) { s.src = i; hopsFrom(s, i) } s.held = i; s.gx = s.N[i].x; s.gy = s.N[i].y }
// free drag (the owner drags to get a better view); the caller keeps the point inside the board
function dragTo(s, px, py) {
  const d = s.N[s.held]; s.gx = px; s.gy = py
  if (RM.matches) { d.x = px; d.y = py }
}
// the role stays where it is dropped: the drop point becomes its home
function letGo(s) { const d = s.N[s.held]; s.held = -1; if (d) { d.hx = s.gx; d.hy = s.gy; if (RM.matches) { d.x = d.hx; d.y = d.hy } } }
// send a role back to a home (its layout position); reduced motion moves it at once
function sendHome(s, i, x, y) { const d = s.N[i]; d.hx = x; d.hy = y; if (RM.matches) { d.x = x; d.y = y; d.vx = d.vy = 0 } }
function step(s, dt) {
  dt = Math.min(dt, .1); const subs = Math.max(1, Math.ceil(dt * 240)), h = dt / subs, Rm = RM.matches
  for (let k = 0; k < subs; k++) {
    if (s.held >= 0 && !Rm) { const d = s.N[s.held]; d.vx += (PH.hold ** 2 * (s.gx - d.x) - 2 * PH.hold * d.vx) * h; d.vy += (PH.hold ** 2 * (s.gy - d.y) - 2 * PH.hold * d.vy) * h; d.x += d.vx * h; d.y += d.vy * h; d.ax = s.gx; d.ay = s.gy }
    const u = s.N.map(d => [d.x - d.hx, d.y - d.hy])
    s.N.forEach((d, i) => {
      if (i === s.held) return
      if (Rm) { d.x = d.hx; d.y = d.hy; d.vx = d.vy = 0; return }
      let tx = 0, ty = 0; const hop = s.src >= 0 && i !== s.src ? d.hop : -1
      if (hop > 0 && d.keep > 0) {
        let mx = 0, my = 0
        for (const c of d.up) {
          const [ux, uy] = u[c.m], m = Math.hypot(ux, uy); if (m < 1e-9) continue
          const taut = ((1 + (ux * c.ex + uy * c.ey) / m) / 2) ** PH.cord * c.f
          const bx = ux + PH.spread * m * c.ex, by = uy + PH.spread * m * c.ey, g = taut * m / (Math.hypot(bx, by) || 1)
          mx += g * bx; my += g * by
        }
        tx = soft(d.keep * mx / d.up.length, .8 * PH.capX); ty = soft(d.keep * my / d.up.length, .8 * PH.capY)
      }
      d.ax = d.hx + tx; d.ay = d.hy + ty
      const dx = d.x - d.ax, dy = d.y - d.ay, q = (dx * dx + dy * dy) / PH.R ** 2
      const ki = hop > 0 ? PH.k * .5 * d.beat ** 2 / (1 + PH.slow * (hop - 1)) : PH.k
      const c = 2 * (hop > 0 ? PH.slosh : PH.zeta) * Math.sqrt(ki * (1 + 3 * q))
      d.vx += (-ki * (1 + q) * dx - c * d.vx) * h; d.vy += (-ki * (1 + q) * dy - c * d.vy) * h
      d.x += d.vx * h; d.y += d.vy * h
      if (Math.abs(d.x - d.hx) > PH.capX) { d.x = d.hx + Math.sign(d.x - d.hx) * PH.capX; d.vx = 0 }
      if (Math.abs(d.y - d.hy) > PH.capY) { d.y = d.hy + Math.sign(d.y - d.hy) * PH.capY; d.vy = 0 }
    })
  }
}
// the string is straight at rest; while towing it leads toward where the towed node is heading
function ctrl(s, a, b) {
  const A = s.N[a], B = s.N[b], live = s.src >= 0 && !RM.matches
  const [p, q] = !live ? [] : B.hop === A.hop + 1 && A.hop >= 0 ? [A, B] : A.hop === B.hop + 1 && B.hop >= 0 ? [B, A] : []
  const mx = p ? (p.x + q.ax) / 2 : (A.x + B.x) / 2, my = p ? (p.y + q.ay) / 2 : (A.y + B.y) / 2
  const dx = B.x - A.x, dy = B.y - A.y, len = Math.hypot(dx, dy) || 1
  const lag = ((mx - (A.x + B.x) / 2) * -dy + (my - (A.y + B.y) / 2) * dx) / len, bow = Math.max(-len / 3, Math.min(len / 3, 2 * lag))
  return [(A.x + B.x) / 2 - dy / len * bow, (A.y + B.y) / 2 + dx / len * bow]
}
const settled = s => s.held < 0 && s.N.every(d => Math.abs(d.x - d.hx) < .2 && Math.abs(d.y - d.hy) < .2 && Math.abs(d.vx) < .3 && Math.abs(d.vy) < .3)

if (typeof module !== 'undefined') module.exports = { graphEdges, sessionOf, SESSION_LINE, BACKGROUND_LINE, blamed, plain, plainStop, plainSetup, nodeWord, agentName, eventLine, shortTitle, atRest, hm, STOPS, SETUPS, SKIPS, ROLE_LINE, model, topology, layoutMode, ambitionRail, teamRail, teamChanges, sessionView, orbitOf, satAt, satAngle, ORBIT_TURN, TYPE, layoutGraph, routeEdge, termEdge, pathAt, pathLength, createSim, grab, dragTo, letGo, sendHome, step, settled }
else (function () {
  const $ = id => document.getElementById(id), NS = 'http://www.w3.org/2000/svg'
  const reduce = matchMedia('(prefers-reduced-motion: reduce)')
  const el = (tag, attrs, parent, text) => {
    const n = tag in { div: 1, p: 1, li: 1, span: 1, b: 1, h2: 1, h3: 1, ul: 1, button: 1, time: 1, details: 1, summary: 1, section: 1, pre: 1 } ? document.createElement(tag) : document.createElementNS(NS, tag)
    for (const k in attrs || {}) n.setAttribute(k, attrs[k])
    if (text != null) n.textContent = text
    if (parent) parent.append(n)
    return n
  }
  const hhmm = hm   // local h:mm everywhere a person reads a time
  const stacked = () => layoutMode(innerWidth, Math.max(...Object.values(layoutDepth())) + 1) === 'stack'
  const nm = r => roleName(M, r), word = r => roleWord(M, r)
  let M = null, seen = 0, previous = '', pos = {}, raf = 0, pinned = null, hovered = null, touchReveal = null

  const outputs = r => M.records.filter(x => x.role === r && x.output)

  // ---------- graph ----------
  // Colour has one rule: blue = planned or still to come, green = has happened, glowing white = now;
  // failed and stopped are plain white. Every state is also a different shape.
  let pins = {}, breathers = [], orbiters = [], satNow = {}, sim = null, ups = [], words = [], liveEdge = false, last = 0, t0 = 0, idx = {}, L = null, wordsPlaced = false, moving = false
  const begun = () => M.records.some(x => x.role === 'planner') || M.status.planner === 'done'
  function drawGraph() {
    const svg = $('graph'), box = $('board'), narrow = stacked(), W = box.clientWidth
    // desktop: the graph fills the height the title and timeline leave
    const room = innerHeight - (box.getBoundingClientRect().top + scrollY) - (12 + M.roles.length * 22 + 44) - 40
    L = layoutGraph(M, W, narrow, room); pos = L.pos
    box.style.height = L.height + 'px'
    cancelAnimationFrame(raf); raf = 0; svg.replaceChildren(); $('labels').replaceChildren(); ups = []; words = []; liveEdge = false; wordsPlaced = false; hideTip()
    idx = Object.fromEntries(M.roles.map((r, i) => [r, i]))
    sim = createSim(M.roles.map(r => pos[r]), M.edges.filter(e => e[2] !== 'revise' && e[2] !== 'sendback' && idx[e[0]] != null && idx[e[1]] != null).map(([a, b]) => [idx[a], idx[b]]))
    // a role the user dropped somewhere stays there
    for (const r of M.roles) if (pins[r]) { const d = sim.N[idx[r]], q = clampIn(pos[r].x + pins[r].dx, pos[r].y + pins[r].dy, W, L.height); d.hx = d.x = d.ax = q[0]; d.hy = d.y = d.ay = q[1] }
    showReset()
    const R = L.R, defs = el('defs', {}, svg)
    // light sprites (1 / .42 at .22 / .1 at .55 / 0), white plus one per type hue; no blur filters
    const sprite = (id, c) => { const g = el('radialGradient', { id }, defs); [[0, 1], [.22, .42], [.55, .1], [1, 0]].forEach(([o, a]) => el('stop', { offset: o, 'stop-color': c, 'stop-opacity': a }, g)) }
    sprite('light-white', '#ffffff'); for (const t of new Set(Object.values(TYPE).map(t => t.hue))) sprite('light-' + t.slice(1), t)
    const head = (id, cls, open) => { const m = el('marker', { id, viewBox: '0 0 10 10', refX: 9, refY: 5, markerWidth: 6, markerHeight: 6, markerUnits: 'userSpaceOnUse', orient: 'auto' }, defs); el('path', open ? { d: 'M2 1.8 L9 5 L2 8.2', class: 'head open ' + cls } : { d: 'M1 1.5 L10 5 L1 8.5z', class: 'head ' + cls }, m) }
    head('h-plan', 'plan', true)   // only planned returns carry a head; flow runs left to right
    const gEdge = el('g', { class: 'edges' }, svg), gHalo = el('g', { class: 'halos' }, svg), gHub = el('g', {}, svg), gWord = el('g', { class: 'words' }, svg); breathers = []; orbiters = []
    const drawEdge = (key, roles, state, geo, text, title, back, inner) => {
      // each edge carries its own casing, drawn just before its line: a later (more important) edge cuts a gap
      const g = el('g', { class: 'edge ' + state, 'data-edge': key, 'data-roles': roles }, gEdge), casing = el('path', { class: 'casing' }, g)
      const solid = state === 'moved' || state === 'live'
      const line = el('path', back && !solid ? { class: 'line', 'marker-end': 'url(#h-plan)' } : { class: 'line' }, g)
      const body = solid ? el('path', { class: 'body' }, g) : null
      el('title', {}, g, title)
      const tag = text ? el('text', { class: 'edge-word ' + state + (/^×/.test(text) ? ' count' : ''), 'text-anchor': 'middle', 'data-edge': key, 'data-roles': roles }, gWord, text) : null
      // a return shows its direction in a still: a fine open chevron at mid-arc (forward lines flow left to right)
      const chev = back ? el('path', { class: 'chev ' + state }, g) : null
      const ea = key.split('>')[0], pv = !back && M.peer[ea] && peerEdge[ea] === key ? M.peer[ea] : null
      const gate = pv ? el('path', { class: 'peer-gate ' + pv.status }, g) : null
      if (gate) el('title', {}, g, `Review of the ${nm(ea)}'s work: ${pv.status === 'planned' ? 'planned' : pv.status === 'working' ? 'happening now' : pv.status === 'skipped' ? 'skipped' : pv.status === 'findings' ? 'found problems' : 'passed'}${pv.fixes ? `, ${plural(pv.fixes, 'fix', 'fixes')}` : ''}.`)
      const bead = state === 'live' ? el('circle', { class: 'bead', r: 10, fill: 'url(#light-white)' }, g) : null
      if (bead) liveEdge = true
      if (tag) words.push({ tag, geo, back, key })
      ups.push((u, C) => {
        const S = geo(C), d = pathD(S); line.setAttribute('d', d); casing.setAttribute('d', d)
        if (body) body.setAttribute('d', taper(S, state === 'live' ? 1 : 1.3, state === 'live' ? .4 : .45))
        if (gate) { const n = pathLength(S), u = Math.min(.45, (Math.max(L.rad(ea), L.below(ea)) + 16) / (n || 1)), m = pathAt(S, u), c = pathAt(S, u + .01), a = Math.atan2(c.y - m.y, c.x - m.x), nx = -Math.sin(a) * 5, ny = Math.cos(a) * 5; gate.setAttribute('d', `M${m.x - nx},${m.y - ny}L${m.x + nx},${m.y + ny}`) }
        if (chev) { const m = pathAt(S, .5), c = pathAt(S, .51), a = Math.atan2(c.y - m.y, c.x - m.x), z = 4.2; chev.setAttribute('d', `M${m.x - Math.cos(a - .6) * z},${m.y - Math.sin(a - .6) * z} L${m.x},${m.y} L${m.x - Math.cos(a + .6) * z},${m.y - Math.sin(a + .6) * z}`) }
        // a count rides on its own line at mid-length, always (it is part of the line)
        if (tag && /^×/.test(text) && !back) { const m = pathAt(S, .5); tag.setAttribute('x', m.x); tag.setAttribute('y', m.y + 4); tag.setAttribute('text-anchor', 'middle') }
        else if (tag && !(wordsPlaced && !moving)) {
          // while moving: beside the stroke; at rest placeWords() finds the first free spot
          const uw = narrow ? (inner ? .8 : back ? .42 : .3) : .5, m = pathAt(S, uw), c = pathAt(S, uw + .02), dx = c.x - m.x, dy = c.y - m.y, l = Math.hypot(dx, dy) || 1
          let nx = -dy / l, ny = dx / l; const away = Math.abs(m.x - W / 2) > 3 ? (m.x - W / 2) * nx < 0 : nx < 0
          if (narrow ? away : ny > 0) { nx = -nx; ny = -ny }
          const off = state === 'live' ? 14 : back ? 9 : 11
          tag.setAttribute('x', m.x + nx * off); tag.setAttribute('y', m.y + ny * off + (ny > .3 ? 9 : ny < -.3 ? -2 : 4))
          tag.setAttribute('text-anchor', nx < -.3 ? 'end' : nx > .3 ? 'start' : 'middle')
        }
        if (bead) { const p = pathAt(S, u); bead.setAttribute('cx', p.x); bead.setAttribute('cy', p.y) }
      })
    }
    // bridges: optional, return and extra first, then planned, moved, live
    const prio = e => { const st = M.edgeState[e[0] + '>' + e[1]]; return st ? (st.state === 'live' ? 3 : 2) : e[2] === 'plan' ? 1 : 0 }
    // the lead's outgoing line that carries its review gate: the one to Checks, else its first forward line
    const peerEdge = {}; for (const r in M.peer) { const out = M.edges.filter(e => e[0] === r && L.depth[e[1]] > L.depth[r]); const pick = out.find(e => e[1] === 'checks') || out[0]; if (pick) peerEdge[r] = pick[0] + '>' + pick[1] }
    for (const e of [...M.edges].sort((x, y) => prio(x) - prio(y))) {
      const [a, b, kind] = e; if (idx[a] == null || idx[b] == null) continue
      const st = M.edgeState[a + '>' + b], state = st ? st.state : kind === 'extra' ? 'plan' : kind, back = isBack(L, a, b)
      // at rest a line's word says only what happened; counts and planned conditions are in its tip
      const text = kind === 'sendback' ? 'you sent it back' : state === 'live' ? 'in transit' : kind === 'revise' && !st ? 'if tests fail' : ''
      const title = kind === 'sendback' ? `${hhmm(st.hand.utc)} You sent it back${st.count > 1 ? ' (' + st.count + ' times)' : ''}: "${st.hand.text}"` : b === 'you' ? (M.held ? 'Held for you to check.' : 'It passed and is waiting for you.') : state === 'live' || state === 'moved' ? `${hhmm(st.hand.utc)} ${handoffLine(M, a, b, st.hand.text)}${st.count > 1 ? ' (' + st.count + ' times)' : ''}` : kind === 'optional' ? `Optional, only if the plan needs it: ${nm(a)} to ${nm(b)}.` : kind === 'revise' ? `If tests fail, the work goes back to the ${nm(b)}.` : `${nm(a)} hands the work to the ${nm(b)}.`
      const into = M.edges.filter(x => x[1] === b && L.depth[x[0]] >= L.depth[b]).sort((x, y) => L.depth[x[0]] - L.depth[y[0]])
      drawEdge(a + '>' + b, a + ' ' + b, state, C => routeEdge(L, e, C), text, title, back, L.row[b] !== 0 && into.length > 1 && into.indexOf(e) < into.length - 1)
    }
    // start and end of the run, on the spine
    drawEdge('start>planner', 'planner', begun() ? 'moved' : 'plan', C => termEdge(L, 'start', C), '', 'Your request: ' + M.task, false, false)
    if (!M.outcome || M.status[L.last] === 'done') drawEdge(L.last + '>end', L.last, M.outcome ? 'moved' : 'plan', C => termEdge(L, 'end', C), '', M.outcome ? 'The run ended here.' : 'The run ends here.', false, false)
    const term = el('g', { class: 'terminals' }, gHub)
    const sg = el('g', { class: 'term start' + (begun() ? ' begun' : ''), transform: `translate(${L.T.start.x} ${L.T.start.y})` }, term); el('circle', { r: 2.6 }, sg); el('title', {}, sg, 'Your request: ' + M.task)
    const oc = M.outcome ? (M.outcome.status === 'PASS' && !M.held ? 'pass' : M.outcome.status === 'HELD' || M.held ? 'pending' : 'stop') : 'pending'
    const eg = el('g', { class: 'term end ' + oc, transform: `translate(${L.T.end.x} ${L.T.end.y})` }, term)
    el('rect', { x: -3.5, y: -3.5, width: 7, height: 7, rx: 1 }, eg)
    if (oc === 'stop') el('path', { d: 'M-2,-2 L2,2 M2,-2 L-2,2' }, eg)
    el('title', {}, eg, M.outcome ? plain(M).now : 'Not finished yet.')
    if (M.outcome) {
      const l = el('div', { class: 'lab term-lab ' + oc, 'data-owner': 'end' }, $('labels')); el('b', {}, l, M.held && /^(PASS|HELD)$/.test(M.outcome.status) ? 'Held' : M.outcome.status === 'PASS' ? (['waiting', 'failed'].includes(M.status.you) || (M.intent && M.intent.state !== 'met') ? 'Passed' : 'Done') : M.outcome.status === 'SETUP NEEDED' ? 'Setup needed' : 'Stopped')
      l.style.width = '90px'; if (narrow) { l.style.left = (L.T.end.x + 14) + 'px'; l.style.top = (L.T.end.y - 10) + 'px'; l.classList.add('side') } else { l.style.left = (L.T.end.x - 45) + 'px'; l.style.top = (L.T.end.y + 12) + 'px' }
    }
    for (const r of M.roles) {
      const s = blamed(M, r) ? 'failed' : M.status[r], side = L.side(r), lw = L.labelWidth(r)
      const g = el('g', { class: 'hub ' + s + (s === 'idle' && M.outcome ? ' notrun' : ''), tabindex: 0, role: 'button', 'data-role': r, 'data-roles': r, 'aria-label': `${nm(r)}${word(r) ? ', ' + word(r).toLowerCase() : ''}. Press Enter for details.` }, gHub)
      // identity: the type's symbol as a 1 px rim in its hue (never changes); state lives inside the rim
      const R = L.rad(r), Ey = L.below(r), E = Math.max(R, Ey)
      g.style.setProperty('--c', ty(r, M).hue); g.classList.add('t-' + ty(r, M).sym)
      el('circle', { r: R + 12, class: 'hit' }, g)
      // the halo: light under the role in its type hue, in a screen-blended layer; how bright depends on state
      const glow = s === 'working' ? .34 : s === 'done' ? .09 : s === 'waiting' ? .14 : 0   // working breathes; finished keeps a residue; waiting is steady
      const halo = glow ? el('circle', { r: 5 * Math.max(R, 4.5), class: 'halo', fill: 'url(#light-' + ty(r, M).hue.slice(1) + ')', opacity: glow }, gHalo) : null
      const mark = el('g', {}, g)
      el('path', { d: L.symbol(r), class: 'disc' }, mark)
      // the core of a role that has run (type hue) or is running (white), 48 % of the radius
      if (s === 'done' || s === 'working') el('circle', { r: Math.max(1.8, R * .48), class: 'core' }, mark)
      const arc = s === 'working' ? el('path', { d: `M0,${-(E + 4)} A${E + 4},${E + 4} 0 1 1 ${-(E + 4)},0`, class: 'arc' }, g) : null
      if (s === 'waiting') el('circle', { r: 1.4, class: 'pip' }, g)
      if (s === 'stopped') el('rect', { x: -2.2, y: -2.2, width: 4.4, height: 4.4, class: 'stopmark' }, g)
      if (s === 'failed') el('path', { d: 'M-3,-3 L3,3 M3,-3 L-3,3', class: 'cross' }, g)
      // focus and selection: a loupe, a fine circle and four ticks
      const lr = E + 9, loupe = el('g', { class: 'ring' }, g)
      el('circle', { r: lr }, loupe); el('path', { d: `M${-lr - 3},0h-6M${lr + 3},0h6M0,${-lr - 3}v-6M0,${lr + 3}v6`, class: 'ticks' }, loupe)
      if (halo && s === 'working') breathers.push({ halo, arc })
      const o = orbitOf(L, r)
      if (o) {
        el('circle', { r: o.R, class: 'orbit' }, g)
        o.sc.forEach((x, k) => {
          const q = satAt(o, k, 0, true), key = 'scout:' + r + ':' + k, st = scoutWord(x).toLowerCase()
          const c = el('g', { class: 'scout ' + x.status, tabindex: 0, role: 'button', 'data-scout': key, 'aria-label': `Helper ${x.n} of ${nm(r)}, ${st}. Press Enter for details.`, transform: `translate(${q.x} ${q.y})` }, g)
          el('circle', { r: o.s + 5, class: 'hit' }, c); if (x.status === 'working') el('circle', { r: o.s * 2.6, class: 'glow' }, c); el('circle', { r: o.s, class: 'sat' }, c)
          if (x.status === 'failed') el('path', { d: `M${-o.s},${-o.s} L${o.s},${o.s} M${o.s},${-o.s} L${-o.s},${o.s}`, class: 'cross' }, c)
          orbiters.push({ c, o, k, key, lead: r })
        })
      }
      // outputs and the model are in the reveal's meta line, not on the board
      const lab = el('div', { class: 'lab ' + s + (L.crowd(r) ? ' tight' : '') + (side === 'right' ? ' side' : side === 'left' ? ' side-left' : side === 'above' ? ' above' : ''), 'data-roles': r, 'data-owner': r }, $('labels'))
      el('b', {}, lab, nm(r)); if (word(r)) el('span', {}, lab, word(r)); if (sessionOf(M, r)) el('span', { class: 'sess' }, lab, sessionOf(M, r))
      lab.style.width = lw + 'px'
      // words wrap only at spaces: a word wider than the label's room beside the node (or past the board's edge)
      // moves the label under the node, centred and kept inside the board, so the word stays whole
      let place = side, pw = lw
      // the widest single word (min-content) and the room it really has beside the node, inside the board
      const widest = Math.max(...[...lab.children].map(c => { const w0 = c.style.width, m0 = c.style.maxWidth; c.style.width = 'min-content'; c.style.maxWidth = 'none'; const w = c.getBoundingClientRect().width; c.style.width = w0; c.style.maxWidth = m0; return w }))
      // the board sits inside the page's 16 px side padding: a label may use 12 px of it and stay on screen
      const room = side === 'right' ? Math.min(lw, W + 12 - (pos[r].x + L.gap(r))) : side === 'left' ? Math.min(lw, pos[r].x - L.gap(r) + 12) : lw
      // a few px short: nudge the label inward (the gap keeps 6 px spare beside the helpers' ring); more: under the node
      let nudge = 0
      if ((side === 'right' || side === 'left') && widest > room + 1) {
        if (widest <= lw && widest - room <= 6) nudge = widest - room
        else { place = 'below'; pw = Math.min(W - 8, Math.max(widest, Math.min(lw, 120))); lab.classList.add('moved-below'); lab.style.width = pw + 'px' }
      }
      ups.push((u, C) => {
        const p = C[r]; g.setAttribute('transform', `translate(${p.x} ${p.y})`); if (halo) { halo.setAttribute('cx', p.x); halo.setAttribute('cy', p.y) }
        if (place === 'below') { const want = side === 'right' ? p.x - L.rad(r) : side === 'left' ? p.x + L.rad(r) - pw : p.x - pw / 2; lab.style.left = Math.max(4, Math.min(W - 4 - pw, want)) + 'px'; lab.style.top = (p.y + L.labOff(r)) + 'px' }
        else if (place === 'above') { lab.style.left = (p.x - pw / 2) + 'px'; lab.style.top = (p.y - L.labOff(r)) + 'px' }
        else {
          // stacked: the label beside the node (outer side for branches)
          lab.style.left = (place === 'right' ? p.x + L.gap(r) - nudge : p.x - L.gap(r) - pw + nudge) + 'px'; lab.style.top = (p.y - 10) + 'px'
        }
      })
    }
    update(.62); placeWords(); applyFocus(); t0 = performance.now(); wake()
  }
  // Edge words: the first free spot along the edge (middle outwards, both sides, three distances) that
  // touches no line, role, label, output or other word. Runs at rest; while dragging the default stands.
  function placeWords() {
    const box = $('board'), b = box.getBoundingClientRect(), W = box.clientWidth, C = current()
    const samples = []
    document.querySelectorAll('#graph .edge .line').forEach(p => { const n = p.getTotalLength(); for (let i = 0; i <= 60; i++) { const q = p.getPointAtLength(n * i / 60); samples.push(q) } })
    const boxes = []
    document.querySelectorAll('#labels .lab b, #labels .lab span').forEach(t => { const rg = document.createRange(); rg.selectNodeContents(t); const r = rg.getBoundingClientRect(); boxes.push({ x0: r.left - b.left, y0: r.top - b.top, x1: r.right - b.left, y1: r.bottom - b.top }) })
    document.querySelectorAll('#graph .out, #graph .term').forEach(o => { const r = o.getBoundingClientRect(); boxes.push({ x0: r.left - b.left, y0: r.top - b.top, x1: r.right - b.left, y1: r.bottom - b.top }) })
    // a lead's helpers count as part of it: a word keeps off the whole orbit
    for (const r of M.roles) { const q = Math.max(L.rad(r), L.below(r), L.orbitR(r) ? L.orbitR(r) + L.satS(r) : 0) + 4; boxes.push({ x0: C[r].x - q, y0: C[r].y - q, x1: C[r].x + q, y1: C[r].y + q }) }
    const placed = []
    // try the outside of the curve first (the side farther from the chord's midpoint), upward on a straight line
    const order = (S, u) => { const a = S[0][0], z = S[S.length - 1][3], mx = (a.x + z.x) / 2, my = (a.y + z.y) / 2, m = pathAt(S, u), c = pathAt(S, u + .01), dx = c.x - m.x, dy = c.y - m.y, l = Math.hypot(dx, dy) || 1, d1 = Math.hypot(m.x - dy / l * 9 - mx, m.y + dx / l * 9 - my), d2 = Math.hypot(m.x + dy / l * 9 - mx, m.y - dx / l * 9 - my); return Math.abs(d1 - d2) < 1 ? (dx / l > 0 ? [-1, 1] : [1, -1]) : d1 > d2 ? [1, -1] : [-1, 1] }
    for (const w of words) {
      const S = w.geo(C), ww = w.tag.getComputedTextLength() + 6, hh = 14
      let done = false
      if (/^×/.test(w.tag.textContent) && !w.back) { const m = pathAt(S, .5), q = w.tag.getComputedTextLength() / 2 + 3; placed.push({ x0: m.x - q, y0: m.y - 10, x1: m.x + q, y1: m.y + 10 }); continue }
      for (const u of (w.back && /^×/.test(w.tag.textContent) ? [.5, .46, .54, .42, .58] : [.5, .44, .56, .38, .62, .32, .68, .26, .74, .2, .8, .14, .86, .08, .92])) { for (const off of (w.back ? [9, 14] : [0, 8, 13])) { for (const sd of order(S, u)) {
        const m = pathAt(S, u), c = pathAt(S, u + .01), dx = c.x - m.x, dy = c.y - m.y, l = Math.hypot(dx, dy) || 1, nx = -dy / l * sd, ny = dx / l * sd
        const cx = m.x + nx * (off + (Math.abs(nx) > .3 ? ww / 2 : 0)), cy = m.y + ny * (off + (Math.abs(ny) > .3 ? hh / 2 : 0))
        const B = { x0: cx - ww / 2 - 3, y0: cy - hh / 2 - 3, x1: cx + ww / 2 + 3, y1: cy + hh / 2 + 3 }
        const free = (off === 0 || !samples.some(p => p.x > B.x0 - 2 && p.x < B.x1 + 2 && p.y > B.y0 - 2 && p.y < B.y1 + 2)) && !boxes.concat(placed).some(o => B.x0 < o.x1 && o.x0 < B.x1 && B.y0 < o.y1 && o.y0 < B.y1) && B.x0 > 0 && B.x1 < W && B.y0 > 0 && B.y1 < L.height
        if (free) { w.tag.setAttribute('x', cx); w.tag.setAttribute('y', cy + 4); w.tag.setAttribute('text-anchor', 'middle'); placed.push(B); done = true }
        if (done) break } if (done) break } if (done) break }
    }
    wordsPlaced = true
  }
  const clampIn = (x, y, W, H) => [Math.max(14, Math.min(W - 14, x)), Math.max(14, Math.min(H - 14, y))]
  function showReset() { const b = $('reset'); if (b) b.hidden = !Object.keys(pins).length }
  // double-click a role, or Escape, or the reset control: back to the layout
  function unpin(list) {
    for (const r of list) { delete pins[r]; if (sim && idx[r] != null) sendHome(sim, idx[r], L.pos[r].x, L.pos[r].y) }
    showReset(); moving = true; wordsPlaced = false; wake()
  }
  const current = () => { const C = {}; for (const r of M.roles) { const d = sim.N[idx[r]]; C[r] = { x: d.x, y: d.y } } return C }
  function update(u) { const C = current(); for (const f of ups) f(u, C) }
  function wake() { if (!raf) { last = performance.now(); raf = requestAnimationFrame(tick) } }
  function tick(now) {
    const dt = Math.max(0, (now - last) / 1000); last = now
    const still = settled(sim)
    if (!still) { step(sim, dt); moving = true; wordsPlaced = false }
    const turning = orbiters.some(s => s.o.sc[s.k].status === 'working'), beadOn = (liveEdge || breathers.length || turning) && !reduce.matches
    const sec = (now - t0) / 1000, C0 = current()
    for (const s of orbiters) { const q = satAt(s.o, s.k, sec, reduce.matches); s.c.setAttribute('transform', `translate(${q.x} ${q.y})`); satNow[s.key] = { x: C0[s.lead].x + q.x, y: C0[s.lead].y + q.y } }
    update(liveEdge && !reduce.matches ? ((now - t0) / 1600) % 1 : .62)
    for (const b of breathers) { b.halo.setAttribute('opacity', reduce.matches ? .34 : .34 + .08 * Math.sin((now - t0) / 1000 * 2 * Math.PI / 2.6)); if (b.arc) b.arc.setAttribute('transform', reduce.matches ? '' : `rotate(${((now - t0) / 3200 * 360) % 360})`) }
    if (still && moving) { moving = false; placeWords() }
    glideTip(dt)
    if (!still || beadOn || tipGliding()) raf = requestAnimationFrame(tick); else { raf = 0; if (sim.held < 0) sim.src = -1 }
  }
  function layoutDepth() { const depth = { planner: 0 }; for (let k = 0; k < M.roles.length; k++) for (const [a, b, kind] of M.edges) if (kind !== 'revise' && kind !== 'extra' && kind !== 'sendback' && depth[a] != null && (depth[b] == null || depth[b] < depth[a] + 1)) depth[b] = depth[a] + 1; return depth }

  // ---------- hover reveal: follows the pointer, eased; never covers anything ----------
  let tipFor = null, tipGoal = null, tipAt = null, slot = null, viaKey = false
  const scoutOf = k => { const [, lead, i] = k.split(':'); return { lead, x: (M.scouts[lead] || [])[+i] } }
  const scoutWord = x => M.stall && M.stall.id === x.id && !M.outcome && !M.dead ? 'Gone quiet' : x.status === 'working' ? 'Working' : x.status === 'failed' ? 'Problem' : x.status === 'stopped' ? 'Stopped' : x.status === 'planned' ? (M.outcome ? "Didn't run" : 'Planned') : 'Done'
  const took = s => 'Done in ' + (s > 90 ? plural(Math.round(s / 60), 'minute', 'minutes') : plural(Math.max(1, Math.round(s)), 'second', 'seconds')) + '.'
  function fillTip(r) {
    const t = $('tip'); t.replaceChildren()
    if (r.startsWith('scout:')) { const { lead, x } = scoutOf(r); if (!x) return; el('b', {}, t, `Helper ${x.n} of ${nm(lead)}`); el('span', {}, t, scoutWord(x)); el('span', { class: 'brief' }, t, (x.status === 'working' ? 'Looking things up for the ' : x.status === 'planned' ? 'Will look things up for the ' : 'Looked things up for the ') + nm(lead) + '.'); if (x.took) el('span', { class: 'meta' }, t, took(x.took)); return }
    el('b', {}, t, nm(r)); if (word(r)) el('span', {}, t, word(r))
    el('span', { class: 'brief' }, t, M.jobs[r] ? clean(M.jobs[r], 160) : ROLE_LINE[r === 'codex-review' && M.finalReview ? 'final' : r] || '')
    if (sessionOf(M, r)) el('span', { class: 'meta' }, t, 'Session: ' + sessionOf(M, r))
    if (M.status[r] === 'working' && (DOING[r] || M.kinds[r])) el('span', { class: 'brief' }, t, nowWorking({ ...M, roles: [r] }))
    if (r === 'planner' && M.lessonsUsed && M.lessonsUsed.length) el('span', { class: 'meta' }, t, 'Used ' + plural(M.lessonsUsed.length, 'lesson', 'lessons'))
  }
  function tipObstacles() {
    const b = $('board').getBoundingClientRect(), boxes = [], pts = []
    const rel = q => ({ x0: q.left - b.left - 6, y0: q.top - b.top - 6, x1: q.right - b.left + 6, y1: q.bottom - b.top + 6 })
    document.querySelectorAll('#graph .hub .disc, #graph .scout .sat, #graph .out, #graph .term, .edge-word').forEach(e => boxes.push(rel(e.getBoundingClientRect())))
    document.querySelectorAll('#labels .lab b, #labels .lab span').forEach(t => { const rg = document.createRange(); rg.selectNodeContents(t); boxes.push(rel(rg.getBoundingClientRect())) })
    document.querySelectorAll('#graph .edge .line').forEach(p => {
      const n = p.getTotalLength(); for (let d = 0; d <= n; d += 5) pts.push(p.getPointAtLength(d))
      // an arrowhead (planned returns only) is a mark too
      if (p.hasAttribute('marker-end')) { const e = p.getPointAtLength(n), f = p.getPointAtLength(Math.max(0, n - 8)), hx = (e.x + f.x) / 2, hy = (e.y + f.y) / 2; boxes.push({ x0: hx - 8, y0: hy - 8, x1: hx + 8, y1: hy + 8 }) }
    })
    return { boxes, pts }
  }
  // the nearest clear spot around the pointer (or the role, for keyboard focus and reduced motion);
  // the previous slot is kept while it stays clear, so the reveal glides instead of jumping sides
  function placeTip(r, px, py) {
    const t = $('tip'), W = $('board').clientWidth, H = L.height, w = t.offsetWidth, h = t.offsetHeight, ob = tipObstacles(), p = r.startsWith('scout:') ? satNow[r] || pos[r.split(':')[1]] : pos[r]
    const cx = px == null ? p.x : px, cy = py == null ? p.y : py
    const score = c => {
      if (c.x < 0 || c.x + w > W || c.y < 0 || c.y + h > H) return 1e6
      let n = 0
      for (const B of ob.boxes) if (c.x < B.x1 && B.x0 < c.x + w && c.y < B.y1 && B.y0 < c.y + h) n += 10
      return n
    }
    const around = (d, a) => { const ux = Math.cos(a * Math.PI / 4), uy = Math.sin(a * Math.PI / 4); return { x: cx + ux * d + (ux > .3 ? 0 : ux < -.3 ? -w : -w / 2), y: cy + uy * d + (uy > .3 ? 0 : uy < -.3 ? -h : -h / 2), d, a } }
    if (slot) { const c = around(slot.d, slot.a); if (score(c) === 0) return c }
    let best = null, bs = Infinity
    for (const d of [18, 36, 60, 92, 132, 180, 240]) { for (let a = 0; a < 8; a++) { const c = around(d, a), sc = score(c); if (sc < bs) { bs = sc; best = c } if (bs === 0) break } if (bs === 0) break }
    if (bs > 0) for (let y = 0; y + h <= H; y += 12) for (let x = 0; x + w <= W; x += 12) { const c = { x, y }, sc = score(c); if (sc < bs || (sc === bs && Math.hypot(x + w / 2 - cx, y + h / 2 - cy) < Math.hypot(best.x + w / 2 - cx, best.y + h / 2 - cy))) { bs = sc; best = c } }
    slot = best.d != null ? { d: best.d, a: best.a } : null
    return best
  }
  function showTip(r, px, py) {
    const t = $('tip')
    if (stacked()) t.style.width = Math.min(220, $('board').clientWidth / 2 - L.R - 20) + 'px'; else t.style.width = ''
    if (tipFor !== r) { tipFor = r; fillTip(r); t.hidden = false; tipAt = null; slot = null }
    tipGoal = placeTip(r, px, py); if (!tipAt || reduce.matches || viaKey) tipAt = { ...tipGoal }
    t.style.transform = `translate(${tipAt.x}px,${tipAt.y}px)`; wake()
  }
  function hideTip() { tipFor = null; const t = $('tip'); if (t) t.hidden = true }
  const tipGliding = () => tipFor && tipGoal && tipAt && !reduce.matches && !viaKey && Math.hypot(tipGoal.x - tipAt.x, tipGoal.y - tipAt.y) > .5
  function glideTip(dt) { if (!tipGliding()) return; const a = 1 - Math.exp(-dt * 20); tipAt.x += (tipGoal.x - tipAt.x) * a; tipAt.y += (tipGoal.y - tipAt.y) * a; $('tip').style.transform = `translate(${tipAt.x}px,${tipAt.y}px)` }
  // the old entry point: tip(role) shows the reveal for keyboard focus; tip(null) hides it
  function tip(r, px, py) { if (!r || String(r).includes('>')) { hideTip(); return } viaKey = px == null; showTip(r, px, py) }

  // ---------- timeline: rows in route order; bars are working time; a tick ends each result ----------
  const LANEKEY = [['line', 'Line: working'], ['hand', 'Joined dots: handed on'], ['wait', 'Square: waiting'], ['pass', 'Green dot: tests passed'], ['fail', 'Cross: tests failed'], ['accepted', 'Dot on You: accepted'], ['sentback', 'Cross on You: sent back'], ['stop', 'Short bar: stopped']]
  function drawLane() {
    const svg = $('lane'), W = $('board').clientWidth || 600; svg.replaceChildren()
    const cap = $('lane-cap'), key = $('lane-key'), used = new Set(); if (M.timed.length < 2) { svg.style.display = 'none'; cap.hidden = key.hidden = true; return } svg.style.display = ''; cap.hidden = key.hidden = false
    const Lg = L || layoutGraph(M, W, stacked()), rows = [...M.roles].sort((x, y) => Lg.depth[x] - Lg.depth[y] || Lg.row[x] - Lg.row[y])
    const T0 = Date.parse(M.timed[0].e.utc), T1 = Date.parse(M.timed[M.timed.length - 1].e.utc), Lx = stacked() ? 88 : 110, PR = 22
    const X = u => Lx + (W - Lx - 14) * (Date.parse(u) - T0) / Math.max(1, T1 - T0), Y = r => 12 + rows.indexOf(r) * PR
    svg.setAttribute('height', 12 + rows.length * PR + 30)
    // each row starts with its role's symbol; a row with no working time yet has a dotted rule
    rows.forEach(r => {
      const g = el('g', { 'data-roles': r }, svg), gl = el('g', { transform: `translate(5 ${Y(r)}) scale(.42)`, class: 'rowglyph' }, g); gl.style.setProperty('--c', ty(r, M).hue); el('path', { d: Lg.symbol(r) }, gl)
      el('text', { x: 16, y: Y(r) + 4, class: 'row' }, g, nm(r)); el('line', { x1: Lx, x2: W - 14, y1: Y(r), y2: Y(r), class: 'rule' + (M.intervals.some(iv => iv.role === r) ? '' : ' queued') }, g)
    })
    // a minute grid
    // the start is always labelled; then each minute and the end, each only when its time differs from the last
    // label and it does not crowd it
    const tickY = 12 + rows.length * PR + 10, ticks = [{ x: X(M.timed[0].e.utc), t: hhmm(M.timed[0].e.utc), a: 'start' }]
    for (let m = Math.ceil(T0 / 60000) * 60000; m <= T1; m += 60000) { const x = X(new Date(m).toISOString()); el('line', { x1: x, x2: x, y1: 4, y2: 12 + rows.length * PR - 6, class: 'minute' }, svg); ticks.push({ x, t: hhmm(new Date(m).toISOString()), a: 'middle' }) }
    ticks.push({ x: X(M.timed[M.timed.length - 1].e.utc), t: hhmm(M.timed[M.timed.length - 1].e.utc), a: 'end' })
    let lastTick = null
    for (const k of ticks) { if (lastTick && (k.t === lastTick.t || k.x - lastTick.x < 70)) continue; el('text', { x: k.x, y: tickY, class: 'row tick', 'text-anchor': k.a }, svg, k.t); lastTick = k }
    for (const iv of M.intervals) {
      if (!iv.from || !rows.includes(iv.role)) continue
      const end = iv.open ? M.timed[M.timed.length - 1].e.utc : (iv.until || iv.from), g = el('g', { 'data-roles': iv.role, class: 'span' }, svg)
      const bar = el('line', { x1: X(iv.from), x2: Math.max(X(iv.from) + 1, X(end)), y1: Y(iv.role), y2: Y(iv.role), class: 'bar' + (iv.open ? ' open' : '') }, g)
      if (!iv.open) bar.style.stroke = ty(iv.role, M).hue
      used.add('line')
      el('title', {}, g, `${nm(iv.role)} working, ${hhmm(iv.from)} to ${iv.open ? 'now' : hhmm(end)}`)
    }
    for (const { e: e0 } of M.timed) {
      const e = e0.kind === 'gate' && e0.gate === 'checks' && /^(pass|fail)$/.test(e0.state) ? { ...e0, kind: 'done', role: 'checks', text: e0.state === 'fail' ? 'exited 1' : 'exited 0' } : e0
      const x = X(e.utc)
      if (e.kind === 'handoff') {
        const a = role(e.from), b = role(e.to); if (!rows.includes(a) || !rows.includes(b)) continue
        const y0 = Y(a), y1 = Y(b), s = Math.sign(y1 - y0) || 1, g = el('g', { class: 'hand', 'data-edge': a + '>' + b, 'data-roles': a + ' ' + b, tabindex: 0 }, svg)
        el('line', { x1: x, x2: x, y1: y0, y2: y1 }, g); el('circle', { cx: x, cy: y0, r: 1.3, class: 'from' }, g); el('circle', { cx: x, cy: y1, r: 2, class: 'to' }, g); used.add('hand')
        el('title', {}, g, `${hhmm(e.utc)} ${eventLine(M, e)}`)
      } else if (e.kind === 'owner') {
        if (!rows.includes('you')) continue
        const y = Y('you'), g = el('g', { class: 'mark owner', 'data-roles': 'you' }, svg)
        used.add(e.state === 'accepted' ? 'accepted' : e.state === 'sent-back' ? 'sentback' : 'wait')
        if (e.state === 'accepted') el('circle', { cx: x, cy: y, r: 1.8, class: 'pass' }, g)
        else if (e.state === 'sent-back') el('path', { d: `M${x - 2.2},${y - 2.2} L${x + 2.2},${y + 2.2} M${x + 2.2},${y - 2.2} L${x - 2.2},${y + 2.2}`, class: 'fail' }, g)
        else el('rect', { x: x - 3, y: y - 3, width: 6, height: 6, class: 'wait' }, g)
        el('title', {}, g, `${hhmm(e.utc)} ${eventLine(M, e)}`)
      } else if (e.kind === 'done' || e.kind === 'waiting') {
        const r = role(e.role); if (!rows.includes(r)) continue
        const g = el('g', { class: 'mark ' + e.kind, 'data-roles': r }, svg)
        // a stop gets a white tick; a check run ends in a green dot when it passed, a white X when it failed
        used.add(e.kind === 'done' && e.status === 'STOP' ? 'stop' : e.kind === 'done' && r === 'checks' ? (/exited\s+(?!0\b)-?\d+/.test(e.text || '') ? 'fail' : 'pass') : e.kind === 'waiting' ? 'wait' : '')
        if (e.kind === 'done' && e.status === 'STOP') el('line', { x1: x, x2: x, y1: Y(r) - 4, y2: Y(r) + 4, class: 'end stop' }, g)
        else if (e.kind === 'done' && r === 'checks') { if (/exited\s+(?!0\b)-?\d+/.test(e.text || '')) el('path', { d: `M${x - 2.2},${Y(r) - 2.2} L${x + 2.2},${Y(r) + 2.2} M${x + 2.2},${Y(r) - 2.2} L${x - 2.2},${Y(r) + 2.2}`, class: 'fail' }, g); else el('circle', { cx: x, cy: Y(r), r: 1.8, class: 'pass' }, g) }
        else if (e.kind === 'waiting') el('rect', { x: x - 3, y: Y(r) - 3, width: 6, height: 6, class: 'wait' }, g)   // a plain finish draws no end cap
        el('title', {}, g, `${hhmm(e.utc)} ${eventLine(M, e)}`)
      }
    }
    // a hairline cursor at the latest event
    if (!M.outcome) { const xl = X(M.timed[M.timed.length - 1].e.utc); el('line', { x1: xl, x2: xl, y1: 2, y2: 12 + rows.length * PR - 4, class: 'cursor' }, svg) }
    // the key names only the marks this timeline draws
    key.textContent = LANEKEY.filter(([k]) => used.has(k)).map(([, t]) => t).join(' · ')
  }

  // ---------- occlusion check (debug only): every mark against every other, edges sampled every 2 px ----------
  // debug only: every 5 degrees of each orbit (where a helper can be mid-turn) against the real label text,
  // other roles and every line not touching its lead
  window.__orbits = () => {
    const out = [], b = $('board').getBoundingClientRect(), C = current()
    const labs = []; document.querySelectorAll('#labels .lab').forEach(l => l.querySelectorAll('b,span').forEach(t => { const rg = document.createRange(); rg.selectNodeContents(t); const q = rg.getBoundingClientRect(); if (q.width) labs.push({ owner: l.dataset.owner, x0: q.left - b.left, y0: q.top - b.top, x1: q.right - b.left, y1: q.bottom - b.top }) }))
    const lines = [...document.querySelectorAll('#graph .edge')].map(g => { const p = g.querySelector('.line'), n = p.getTotalLength(), m = p.getScreenCTM(), Q = []; for (let d = 0; d <= n; d += 2) { const q = p.getPointAtLength(d).matrixTransform(m); Q.push({ x: q.x - b.left, y: q.y - b.top }) } return { key: g.dataset.edge, ends: g.dataset.edge.split('>'), Q } })
    const discs = [...document.querySelectorAll('#graph .hub')].map(h => { const q = h.querySelector('.disc').getBoundingClientRect(); return { r: h.dataset.role, x0: q.left - b.left, y0: q.top - b.top, x1: q.right - b.left, y1: q.bottom - b.top } })
    for (const s of new Set(orbiters.map(o => o.o))) {
      const c = C[s.lead], pad = s.s + 1
      for (let a = 0; a < 360; a += 5) {
        const x = c.x + s.R * Math.sin(a * Math.PI / 180), y = c.y - s.R * Math.cos(a * Math.PI / 180), inBox = B => x > B.x0 - pad && x < B.x1 + pad && y > B.y0 - pad && y < B.y1 + pad
        for (const B of labs) if (inBox(B)) out.push(`${s.lead} orbit x ${B.owner} label`)
        for (const B of discs) if (B.r !== s.lead && inBox(B)) out.push(`${s.lead} orbit x ${B.r}`)
        for (const l of lines) if (!l.ends.includes(s.lead) && l.Q.some(q => Math.hypot(q.x - x, q.y - y) < pad)) out.push(`${s.lead} orbit x ${l.key}`)
      }
    }
    return [...new Set(out)]
  }
  // debug only: helpers in one state are drawn alike (size, fill, stroke, opacity)
  window.__satLook = () => { const by = {}; document.querySelectorAll('#graph .scout').forEach(s => { const c = s.querySelector('.sat'), st = getComputedStyle(c), k = ['working', 'failed', 'planned'].find(x => s.classList.contains(x)) || 'done'; (by[k] = by[k] || new Set()).add([c.getAttribute('r'), st.fill, st.fillOpacity, st.stroke, st.strokeWidth, st.strokeDasharray, st.opacity].join('|')) }); return Object.fromEntries(Object.entries(by).map(([k, v]) => [k, [...v]])) }
  window.__overlaps = () => {
    const out = [], boxes = [], R = L.R
    const add = (kind, owner, r, pad = 1) => { if (r.width && r.height) boxes.push({ kind, owner, x0: r.left - pad, y0: r.top - pad, x1: r.right + pad, y1: r.bottom + pad }) }
    document.querySelectorAll('#graph .scout .sat').forEach(sc => add('sat', sc.closest('.hub').dataset.role, sc.getBoundingClientRect()))
    document.querySelectorAll('#graph .hub').forEach(h => { const r = h.dataset.role; add('node', r, h.querySelector('.disc').getBoundingClientRect(), 3); h.querySelectorAll('.out').forEach(o => add('out', r, o.getBoundingClientRect())) })
    document.querySelectorAll('#graph .term').forEach(t => add('node', t.classList.contains('start') ? 'start' : 'end', t.getBoundingClientRect(), 3))
    document.querySelectorAll('#labels .lab').forEach(l => l.querySelectorAll('b,span').forEach(t => { const rg = document.createRange(); rg.selectNodeContents(t); add('label', l.dataset.owner, rg.getBoundingClientRect()) }))
    document.querySelectorAll('#graph .edge-word').forEach(w => add('word', w.dataset.edge, w.getBoundingClientRect()))
    if (!$('tip').hidden) add('tip', tipFor, $('tip').getBoundingClientRect(), 0)
    const paths = [...document.querySelectorAll('#graph .edge')].map(g => {
      const p = g.querySelector('.line'), n = p.getTotalLength(), m = p.getScreenCTM(), pts = []
      for (let d = 0; d <= n; d += 2) pts.push(p.getPointAtLength(d).matrixTransform(m))
      const a = pts[pts.length - 1], b = p.getPointAtLength(Math.max(0, n - 8)).matrixTransform(m), cx = (a.x + b.x) / 2, cy = (a.y + b.y) / 2
      if (p.hasAttribute('marker-end')) boxes.push({ kind: 'head', owner: g.dataset.edge, x0: cx - 3.5, y0: cy - 3.5, x1: cx + 3.5, y1: cy + 3.5 })   // only planned returns draw a head
      return { key: g.dataset.edge, ends: g.dataset.edge.split('>'), pts }
    })
    const hit = (A, B) => A.x0 < B.x1 && B.x0 < A.x1 && A.y0 < B.y1 && B.y0 < A.y1, ends = o => String(o).split('>')
    for (let i = 0; i < boxes.length; i++) for (let j = i + 1; j < boxes.length; j++) {
      const A = boxes[i], B = boxes[j]
      if (A.owner === B.owner) continue
      // allowed: an arrowhead meeting its own target's disc
      if ((A.kind === 'head' && B.kind === 'node' && ends(A.owner)[1] === B.owner) || (B.kind === 'head' && A.kind === 'node' && ends(B.owner)[1] === A.owner)) continue
      if (hit(A, B)) out.push(`${A.kind} ${A.owner} x ${B.kind} ${B.owner}`)
    }
    for (const P of paths) for (const q of P.pts) for (const B of boxes) {
      if (B.kind === 'head' || B.owner === P.key) continue
      if ((B.kind === 'node' || B.kind === 'sat') && P.ends.includes(B.owner)) continue   // a helper may pass over its own lead's lines
      // a line through a label is a fault, unless the label had no clear side (lines through both) or the line
      // is a bow with no clear route; there the label's knock-out keeps it readable. Words carry a keyline.
      const f = L.arcK && L.arcK[P.key]
      if (B.kind === 'word' || B.kind === 'tip' || (B.kind === 'label' && (L.forced[B.owner] || (f && f.bow && !f.clear)))) continue
      if (q.x > B.x0 && q.x < B.x1 && q.y > B.y0 && q.y < B.y1) { out.push(`edge ${P.key} x ${B.kind} ${B.owner}`); break }
    }
    // two edges running along each other (closer than 3 px for 8 px or more) away from a shared role
    for (let i = 0; i < paths.length; i++) for (let j = i + 1; j < paths.length; j++) {
      const A = paths[i], B = paths[j], shared = A.ends.filter(x => B.ends.includes(x)).map(x => document.querySelector(`#graph .hub[data-role="${x}"] .disc`) || (x === 'end' || x === 'start' ? document.querySelector('#graph .term.' + x) : null)).filter(Boolean).map(d => d.getBoundingClientRect())
      let run = 0, worst = 0
      // running along = closer than 3 px and heading the same way (within 30 degrees); a crossing is __crossings'
      const dir = (P, k) => { const p = P[Math.max(0, k - 1)], q = P[Math.min(P.length - 1, k + 1)], l = Math.hypot(q.x - p.x, q.y - p.y) || 1; return [(q.x - p.x) / l, (q.y - p.y) / l] }
      A.pts.forEach((p, k) => {
        const nearShared = shared.some(r => Math.hypot(p.x - (r.left + r.right) / 2, p.y - (r.top + r.bottom) / 2) < R + 40), u = dir(A.pts, k)   // centre-axis lines converge in their last 40 px by design
        const close = !nearShared && B.pts.some((c, m) => Math.abs(c.x - p.x) < 3 && Math.abs(c.y - p.y) < 3 && (v => Math.abs(u[0] * v[0] + u[1] * v[1]) > .866)(dir(B.pts, m)))
        run = close ? run + 2 : 0; worst = Math.max(worst, run)
      })
      if (worst >= 8) out.push(`edge ${A.key} along edge ${B.key} (${worst} px)`)
    }
    return [...new Set(out)]
  }
  // debug only: the line grammar, from live positions (shape rules) and the layout (alignment, mirroring),
  // plus counts on their own line at mid-length
  window.__grammar = () => {
    const bad = [], C = current(), st = L.stacked, col = L.depth, row = L.row
    const cross = (p, q, r) => (q.x - p.x) * (r.y - q.y) - (q.y - p.y) * (r.x - q.x)
    const pts = (e, n, at) => { const S = routeEdge(L, e, at); return Array.from({ length: n + 1 }, (_, i) => pathAt(S, i / n)) }
    for (const e of M.edges) {
      if (idx[e[0]] == null || idx[e[1]] == null) continue
      const P = pts(e, 80, C), key = e[0] + '>' + e[1], fwd = col[e[0]] < col[e[1]] && !L.skipSide[key]
      const turns = []; for (let i = 1; i < 80; i++) { const c = cross(P[i - 1], P[i], P[i + 1]); if (Math.abs(c) > 1e-3) turns.push(Math.sign(c)) }
      let flips = 0; for (let i = 1; i < turns.length; i++) if (turns[i] !== turns[i - 1]) flips++
      const off = st ? Math.abs(P[80].x - P[0].x) : Math.abs(P[80].y - P[0].y)
      if (fwd && off < 1 && turns.length) bad.push(key + ': same row but not straight')
      if (fwd && off >= 1 && flips !== 1) bad.push(key + ': S with ' + flips + ' inflections')
      if (!fwd && flips) bad.push(key + ': arc has an inflection')
    }
    const mirror = (x, y, c) => { const X = pts(x, 20, L.pos), Y = pts(y, 20, L.pos); return Math.max(...X.map((p, i) => st ? Math.hypot(p.x - (2 * c.x - Y[i].x), p.y - Y[i].y) : Math.hypot(p.x - Y[i].x, p.y - (2 * c.y - Y[i].y)))) }
    for (const a of M.roles) { const out = M.edges.filter(e => e[0] === a && col[e[1]] === col[a] + 1); for (const x of out) for (const y of out) if (x !== y && row[x[1]] === -row[y[1]] && row[x[1]] < 0 && mirror(x, y, L.pos[a]) > 1.5) bad.push(x.join('>') + ' / ' + y.join('>') + ': fork not mirrored') }
    for (const b of M.roles) { const ins = M.edges.filter(e => e[1] === b && col[e[0]] === col[b] - 1); for (const x of ins) for (const y of ins) if (x !== y && row[x[0]] === -row[y[0]] && row[x[0]] < 0 && mirror(x, y, L.pos[b]) > 1.5) bad.push(x.join('>') + ' / ' + y.join('>') + ': merge not mirrored') }
    for (const d in L.cols) if (new Set(L.cols[d].map(r => Math.round(st ? L.pos[r].y : L.pos[r].x))).size > 1) bad.push('column ' + d + ' not aligned')
    for (const w of words) { if (!/^×/.test(w.tag.textContent)) continue; const m = pathAt(w.geo(C), .5), b = w.tag.getBBox(), gap = Math.hypot(Math.max(b.x - m.x, 0, m.x - b.x - b.width), Math.max(b.y - m.y, 0, m.y - b.y - b.height)); if (w.back ? gap > 16 : Math.hypot(+w.tag.getAttribute('x') - m.x, +w.tag.getAttribute('y') - 4 - m.y) > 1.5) bad.push(w.key + ': count not on its line') }   // a forward count rides on its line; a return's count sits within 16 px of its chevron
    return bad
  }
  // debug only: edges with a corner (a bend radius under 10 px: more than 17.2 degrees of turn per 3 px step)
  window.__corners = () => {
    const bad = []
    document.querySelectorAll('#graph .edge').forEach(g => {
      const p = g.querySelector('.line'), n = p.getTotalLength(); let worst = 0
      for (let d = 3; d <= n - 3; d += 3) { const a = p.getPointAtLength(d - 3), b = p.getPointAtLength(d), c = p.getPointAtLength(d + 3); let t = Math.abs(Math.atan2(c.y - b.y, c.x - b.x) - Math.atan2(b.y - a.y, b.x - a.x)); if (t > Math.PI) t = 2 * Math.PI - t; worst = Math.max(worst, t * 180 / Math.PI) }
      if (worst > 17.2) bad.push(g.dataset.edge + ' ' + worst.toFixed(1) + ' deg')
    })
    return bad
  }
  // debug only: edge pairs that cross away from a role both touch (sampled every 3 px, hits within 8 px merged)
  window.__crossings = () => {
    const P = [...document.querySelectorAll('#graph .edge')].map(g => { const p = g.querySelector('.line'), n = p.getTotalLength(), m = p.getScreenCTM(), pts = []; for (let d = 0; d <= n; d += 3) pts.push(p.getPointAtLength(d).matrixTransform(m)); return { key: g.dataset.edge, ends: g.dataset.edge.split('>'), pts } })
    const centre = r => { const d = document.querySelector(`#graph .hub[data-role="${r}"] .disc`) || document.querySelector('#graph .term.' + r); if (!d) return null; const b = d.getBoundingClientRect(); return { x: (b.left + b.right) / 2, y: (b.top + b.bottom) / 2 } }
    const X = (a, b, c, d) => { const den = (b.x - a.x) * (d.y - c.y) - (b.y - a.y) * (d.x - c.x); if (!den) return null; const t = ((c.x - a.x) * (d.y - c.y) - (c.y - a.y) * (d.x - c.x)) / den, u = ((c.x - a.x) * (b.y - a.y) - (c.y - a.y) * (b.x - a.x)) / den; return t >= 0 && t <= 1 && u >= 0 && u <= 1 ? { x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y) } : null }
    const found = []
    for (let i = 0; i < P.length; i++) for (let j = i + 1; j < P.length; j++) {
      const A = P[i], B = P[j], shared = A.ends.filter(x => B.ends.includes(x)).map(centre).filter(Boolean)
      for (let a = 1; a < A.pts.length; a++) for (let b = 1; b < B.pts.length; b++) {
        const q = X(A.pts[a - 1], A.pts[a], B.pts[b - 1], B.pts[b]); if (!q || shared.some(c => Math.hypot(q.x - c.x, q.y - c.y) < 34)) continue
        if (!found.some(f => Math.hypot(f.x - q.x, f.y - q.y) < 8)) found.push({ x: q.x, y: q.y, pair: A.key + ' x ' + B.key })
      }
    }
    return { count: found.length, pairs: found.map(f => f.pair) }
  }

  // ---------- focus, hover and detail ----------
  function applyFocus() {
    const f0 = hovered || pinned, f = f0 && f0.startsWith('scout:') ? f0.split(':')[1] : f0, edge = f && f.includes('>') ? f : null, keep = edge ? edge.split('>') : f ? [f] : null
    document.querySelectorAll('[data-roles]').forEach(n => {
      if (!keep) { n.classList.remove('dim'); return }
      const roles = n.dataset.roles.split(' ')
      const on = edge ? (n.dataset.edge ? n.dataset.edge === edge : roles.length === 1 && keep.includes(roles[0])) : roles.includes(f)
      n.classList.toggle('dim', !on)
    })
    document.querySelectorAll('.hub').forEach(h => h.classList.toggle('sel', h.dataset.role === pinned))
  }
  // detail: a non-modal panel in the rail; focus moves to its title and returns on close
  let returnFocus = null
  function detail(r, quiet) {
    const d = $('detail')
    if (r && !pinned) returnFocus = document.activeElement
    pinned = r; d.replaceChildren(); d.hidden = !r; applyFocus(); tip(null)
    if (!r) { if (returnFocus && returnFocus.focus && document.contains(returnFocus)) returnFocus.focus({ preventScroll: true }); returnFocus = null; return }
    const head = (title) => { const h = el('div', { class: 'detail-head' }, d); const h2 = el('h2', { tabindex: -1 }, h, title); const close = el('button', { type: 'button', class: 'close', 'aria-label': 'Close details' }, h, 'Close'); close.addEventListener('click', () => detail(null)); return h2 }
    const list = (h, items) => { if (!items.length) return; el('h3', {}, d, h); const ul = el('ul', {}, d); items.forEach(([u, t]) => { const li = el('li', {}, ul); if (u) el('time', {}, li, hhmm(u)); li.append(t) }) }
    const exact = raw => { if (!raw) return; const x = el('details', { class: 'exact' }, d); el('summary', {}, x, 'Exact instructions'); el('p', {}, x, raw) }
    if (r.startsWith('scout:')) {
      const { lead, x } = scoutOf(r); if (!x) return
      const h2 = head(`Helper ${x.n} of ${nm(lead)}`)
      el('p', { class: 'status' }, d, scoutWord(x))
      el('h3', {}, d, 'Its job'); el('p', {}, d, ROLE_LINE.helper)
      if (x.text) { el('h3', {}, d, 'What it was asked'); el('p', {}, d, brief(x.text)); exact(x.text) }
      if (x.result) { el('h3', {}, d, x.status === 'failed' ? 'What went wrong' : 'What it found'); el('p', {}, d, clean(x.result, 400)) }
      if (x.took) el('p', { class: 'muted' }, d, took(x.took) + (x.result ? '' : ` What it found went to the ${nm(lead)}.`))
      if (!quiet) h2.focus({ preventScroll: true })
      return
    }
    const h2 = head(nm(r))
    el('p', { class: 'status' }, d, word(r) || (M.started ? 'Not started yet.' : 'Part of the plan; nothing has started.'))
    el('h3', {}, d, 'Its job'); el('p', {}, d, M.jobs[r] || ROLE_LINE[r === 'codex-review' && M.finalReview ? 'final' : r] || '')
    if (M.kinds[r] || M.node[r]) { el('h3', {}, d, 'Its session'); if (sessionOf(M, r)) { el('p', { class: 'session' }, d, sessionOf(M, r)); el('p', {}, d, SESSION_LINE) } else el('p', {}, d, 'Not opened yet.') }
    const raw = M.briefs[r] || (!own(M.kinds, r) && M.latest && M.latest[r]) || ''
    if (raw && r !== 'planner' && r !== 'checks') { el('h3', {}, d, 'What it was asked'); el('p', {}, d, brief(raw)); exact(raw) }
    if (r === 'planner' && M.ownerFix) { const f = M.ownerFix; el('h3', {}, d, 'Fixing what you sent back'); if (f.feedback) el('p', {}, d, 'You said: "' + f.feedback + '"'); if (f.lesson) el('p', {}, d, 'What it takes from that: ' + clean(f.lesson, 300)) }
    if (r === 'planner' && M.lessonsUsed && M.lessonsUsed.length) list('Lessons it used', M.lessonsUsed.map(l => ['', clean(l.text, 300)]))
    if ((M.scouts[r] || []).length) list('Its helpers', M.scouts[r].map(x => ['', `Helper ${x.n}: ${scoutWord(x).toLowerCase()}.`]))
    else if (M.helperNone[r]) { el('h3', {}, d, 'Its helpers'); el('p', {}, d, 'None used: ' + clean(M.helperNone[r], 300)) }
    if (M.peer[r]) { const v = M.peer[r]; el('h3', {}, d, 'Second look at its work'); el('p', {}, d, (v.status === 'planned' ? 'Planned: another AI checks its work before it moves on.' : v.status === 'working' ? 'Happening now.' : v.status === 'skipped' ? 'Skipped.' : v.status === 'findings' ? (v.held ? 'Found problems it had no tries left to fix. They are left for you to judge.' : 'Found problems.') : 'Passed.') + (v.fixes ? ' ' + plural(v.fixes, 'fix', 'fixes') + '.' : '')); if (v.held && v.findings && v.findings.length) { const ul = el('ul', {}, d); v.findings.forEach(x => el('li', {}, ul, String(x).slice(0, 200))) } }
    if (r === 'you') list('Your reviews', M.owners.length ? M.owners.map(o => [o.utc, o.state === 'waiting' ? (o.held ? 'It waited for you, with something left for you to judge. ' + heldPlain(o.held) : 'It passed and waited for you.') : o.state === 'accepted' ? 'You accepted it.' : `You sent it back: "${o.text}"`]) : [['', 'When the work passes, it waits here for you to accept it or say what is wrong.']])
    if (r === 'you' && M.noticed && M.noticed.length) { const x = el('details', { class: 'noticed' }, d); el('summary', {}, x, `Noticed, not acted on (${M.noticed.length})`); el('p', { class: 'muted' }, x, 'The reviews saw these, but nothing you asked for covers them, so nobody changed anything. Ask in the chat if you want any of them handled.'); const ul = el('ul', {}, x); M.noticed.forEach(t => el('li', {}, ul, clean(t, 400))) }
    if (r === 'you' && M.criteria && M.criteria.length) list('What counts as done', M.criteria.map(c => ['', c]))
    const mine = (M.events || []).filter(e => e && ((/^(node|helper|review)$/.test(e.kind) && (e.node === r || (r === 'codex-review' && e.node === 'final-review'))) || (e.kind === 'gate' && (GATE[e.gate] === r || (e.gate === 'bans' && r === 'checks'))) || (role(e.role) === r && !e.lead && !/^(node|helper|review|gate)$/.test(e.kind)) || role(e.lead) === r || (e.kind === 'handoff' && (role(e.from) === r || role(e.to) === r)) || (r === 'you' && e.kind === 'owner')))
    const did = mine.map(e => [e.utc || '', eventLine(M, e)]).filter(x => x[1])
    list('What it did', did.length ? did : [['', 'Nothing yet.']])
    if (!quiet) h2.focus({ preventScroll: true })
  }
  const focusHub = r => { const h = document.querySelector(`.hub[data-role="${r}"]`); if (h) h.focus() }
  function wire() {
    const svg = $('graph'), lane = $('lane')
    // hover reveals a role's short facts after a 150 ms rest and dims nothing; dimming belongs to selection
    // the reveal follows the pointer over a role (under reduced motion it sits at the role)
    svg.addEventListener('pointermove', e => {
      if (sim && sim.held >= 0) return
      const sat = e.target.closest('.scout'), h = e.target.closest('.hub'); if (!h) { hideTip(); return }
      const b = $('board').getBoundingClientRect(); viaKey = false
      if (sat) { if (reduce.matches) showTip(sat.dataset.scout); else showTip(sat.dataset.scout, e.clientX - b.left, e.clientY - b.top); return }
      if (reduce.matches) showTip(h.dataset.role); else showTip(h.dataset.role, e.clientX - b.left, e.clientY - b.top)
    })
    svg.addEventListener('pointerleave', () => hideTip())
    svg.addEventListener('focusin', e => { const sat = e.target.closest('.scout'), h = e.target.closest('.hub'); if (sat) tip(sat.dataset.scout); else if (h) tip(h.dataset.role) })
    svg.addEventListener('focusout', () => tip(null))
    // drag: mouse grabs at once, touch after a 350 ms hold; a short still tap stays a click
    let press = null, holdTimer = 0, dragged = false
    const local = e => { const b = $('board').getBoundingClientRect(); return [e.clientX - b.left, e.clientY - b.top] }
    svg.addEventListener('pointerdown', e => {
      const h = e.target.closest('.hub'); if (!h || e.button > 0 || !sim) return
      const sat = e.target.closest('.scout'); if (sat) { press = { id: e.pointerId, sat: sat.dataset.scout, x: e.clientX, y: e.clientY }; dragged = false; return }
      press = { id: e.pointerId, r: h.dataset.role, x: e.clientX, y: e.clientY }; dragged = false
      const start = () => { if (!press) return; grab(sim, idx[press.r]); svg.setPointerCapture(press.id); wake(); if (e.pointerType === 'touch' && navigator.vibrate) navigator.vibrate(8) }
      if (e.pointerType === 'touch') holdTimer = setTimeout(start, 350); else start()
    })
    svg.addEventListener('pointermove', e => {
      if (!press || e.pointerId !== press.id) return
      if (Math.hypot(e.clientX - press.x, e.clientY - press.y) > 6) { dragged = true; if (sim.held < 0) clearTimeout(holdTimer) }
      if (sim.held >= 0 && !press.sat) { const b = $('board'); dragTo(sim, ...clampIn(...local(e), b.clientWidth, L.height)); wake() }
    })
    // pointer capture retargets the click, so selection is decided here from the press itself
    let fromPress = false
    const release = e => {
      clearTimeout(holdTimer)
      if (press && sim.held >= 0) { const r = M.roles[sim.held]; letGo(sim); if (dragged) { const d = sim.N[idx[r]]; pins[r] = { dx: d.hx - L.pos[r].x, dy: d.hy - L.pos[r].y } } else sendHome(sim, idx[r], L.pos[r].x + (pins[r] ? pins[r].dx : 0), L.pos[r].y + (pins[r] ? pins[r].dy : 0)); showReset(); wake() }
      if (press && e.type === 'pointerup' && !dragged) choose(press.sat || press.r, e.pointerType)
      fromPress = !!press; press = null
    }
    svg.addEventListener('pointerup', release); svg.addEventListener('pointercancel', release)
    const choose = (r, type) => {
      // touch: the first tap reveals, the second opens
      if ((type === 'touch' || matchMedia('(pointer: coarse)').matches) && touchReveal !== r) { touchReveal = r; hovered = r; applyFocus(); tip(r); return }
      touchReveal = null; detail(r)
    }
    svg.addEventListener('click', e => {
      if (fromPress) { fromPress = false; dragged = false; return }
      if (!e.target.closest('.hub')) detail(null)
    })
    svg.addEventListener('keydown', e => {
      const sat = e.target.closest('.scout'); if (sat && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); detail(sat.dataset.scout); return }
      const h = e.target.closest('.hub'); if (!h) return
      const i = M.roles.indexOf(h.dataset.role)
      if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); detail(h.dataset.role) }
      else if (e.key === 'ArrowRight' || e.key === 'ArrowDown') { e.preventDefault(); focusHub(M.roles[(i + 1) % M.roles.length]) }
      else if (e.key === 'ArrowLeft' || e.key === 'ArrowUp') { e.preventDefault(); focusHub(M.roles[(i - 1 + M.roles.length) % M.roles.length]) }
    })
    svg.addEventListener('dblclick', e => { const h = e.target.closest('.hub'); if (h) unpin([h.dataset.role]) })
    addEventListener('keydown', e => { if (e.key !== 'Escape') return; if (pinned) detail(null); else unpin(Object.keys(pins)) })
    if ($('reset')) $('reset').addEventListener('click', () => unpin(Object.keys(pins)))
    $('task').addEventListener('click', () => { const d = document.querySelector('#more details[data-key="request"]'); if (d) { d.open = true; d.scrollIntoView({ block: 'nearest' }); d.querySelector('summary').focus({ preventScroll: true }) } })
    const laneHover = e => { const h = e.target.closest('.hand'), m = e.target.closest('.mark,.span'); hovered = h ? h.dataset.edge : m ? m.dataset.roles : null; applyFocus() }
    lane.addEventListener('pointerover', laneHover); lane.addEventListener('focusin', laneHover)
    lane.addEventListener('pointerleave', () => { hovered = null; applyFocus() }); lane.addEventListener('focusout', () => { hovered = null; applyFocus() })
    addEventListener('resize', () => { if (M) { document.body.classList.toggle('stack', stacked()); drawGraph(); drawLane() } })
    reduce.addEventListener('change', () => M && drawGraph())
  }

  // ---------- rail: one status card at rest; everything else behind closed native <details> ----------
  const sayQuote = s => (/"([^"]+)"/.exec(s) || [])[1] || ''
  function sayLine(parent, s) {
    const li = el('li', { class: 'say' }, parent), q = sayQuote(s)
    el('span', {}, li, s)
    if (q && navigator.clipboard) { const b = el('button', { type: 'button', class: 'copy', 'aria-label': `Copy "${q}"` }, li, 'Copy'); b.addEventListener('click', () => navigator.clipboard.writeText(q).then(() => { b.textContent = 'Copied' }, () => {})) }
  }
  const open = {}   // which Details sections the person opened stay open across redraws
  function section(parent, key, title, fill) {
    const d = el('details', { 'data-key': key }, parent); if (open[key]) d.open = true
    d.addEventListener('toggle', () => { open[key] = d.open })
    el('summary', {}, d, title); fill(d); return d
  }
  function rail() {
    const P = plain(M), card = $('card'); card.replaceChildren(); card.dataset.state = P.chip.toLowerCase().replace(/\W+/g, '-')
    if (P.heading) el('h2', {}, card, P.heading)
    if (P.now) el('p', { class: 'now' }, card, P.now)
    if (P.why) el('p', { class: 'why' }, card, P.why)
    if (P.activity) el('p', { class: 'muted activity' }, card, P.activity)
    P.extra.forEach(t => el('p', { class: 'truth' }, card, t))
    if (P.say.length) { el('h3', {}, card, 'Say this in your chat'); const ul = el('ul', { class: 'says' }, card); P.say.forEach(s => sayLine(ul, s)); el('p', { class: 'muted where' }, card, WHERE) }
    const more = $('more'); more.replaceChildren(); more.hidden = !M.latest && !M.records.length
    if (P.task) section(more, 'request', 'Your request', d => el('p', { class: 'request' }, d, P.task))
    if (P.plan) section(more, 'plan', 'The plan', d => {
      const list = (h, items) => { if (!items.length) return; el('h3', {}, d, h); const ul = el('ul', {}, d); items.forEach(x => { const li = el('li', {}, ul); if (typeof x === 'string') li.textContent = x; else { el('b', {}, li, x.b); li.append(' ' + x.t) } }) }
      list('What counts as done', P.plan.done)
      if (P.plan.why) { el('h3', {}, d, 'Why this plan'); el('p', {}, d, P.plan.why) }
      list('The team', P.plan.team); list('Who does what', P.plan.jobs)
      if (P.plan.goal) list('Goal beyond this change', [{ b: 'This plan:', t: P.plan.goal }, ...P.plan.later.map(t => ({ b: 'Idea for later:', t: t + ' Each needs your OK.' }))])
      list('Tools it suggested (not used)', P.plan.tools)
    })
    if (P.happened.length) section(more, 'happened', 'What happened', d => { const ul = el('ul', {}, d); P.happened.forEach(x => { const li = el('li', {}, ul); if (x.utc) el('time', {}, li, hm(x.utc)); li.append(x.t) }) })
    if (P.learned.length) section(more, 'learned', `What the team will remember (${P.learned.length})`, d => { const ul = el('ul', {}, d); P.learned.forEach(x => { const li = el('li', {}, ul); if (x.utc) el('time', {}, li, hm(x.utc)); li.append(x.t + (x.say ? ' ' + x.say : '')) }) })
    if (M.latest || M.outcome || M.log.length) section(more, 'tech', 'Technical details', d => {
      const sv = sessionView(M), row = (b, t) => { const p = el('p', {}, d); el('b', {}, p, b + ': '); p.append(t) }
      if (M.outcome) { el('h3', {}, d, 'Runner report'); el('pre', {}, d, M.outcome.text); if (M.outcome.calls) row('AI requests', String(M.outcome.calls)) }
      if (M.revision) row('Revision', String(M.revision))
      if (sv.run || sv.mode || sv.startedBy) row('Mode', [sv.run, sv.mode, sv.startedBy].filter(Boolean).join('. ') + '.')
      if (M.origin) row('Plan origin', ({ customised: 'Adapted default', default: 'Default', catalog: 'Default', 'built-in': 'Built-in', project: 'Made for this project' }[M.origin.kind] || 'Planned from scratch') + (M.origin.id ? ' ' + M.origin.id : '') + (M.origin.changes.length ? ': ' + M.origin.changes.join('; ') : ''))
      if (M.revisionChanges && M.latest.revision > 1) row('Changed since the last revision', M.revisionChanges.join(', ') || 'nothing in the plan')
      if (M.duties && M.duties.length) row('Duties', M.duties.map(x => x.duty + ' (' + name(x.owner) + ')').join('; '))
      const A = M.ambition; if (A) for (const sec of ambitionRail(A)) sec.items.forEach(x => row(x.b, x.t || ''))
      for (const l of P.learned) if (l.tech) row('Undo or turn on', l.tech)
      if (sv.decisions.length) { el('h3', {}, d, 'Decisions made for you'); const ul = el('ul', {}, d); sv.decisions.forEach(x => { const li = el('li', {}, ul); if (x.utc) el('time', {}, li, hm(x.utc)); li.append(x.t) }) }
      if (M.transfers.length) { el('h3', {}, d, 'Handoff texts'); const ul = el('ul', {}, d); M.transfers.forEach(t => { const li = el('li', {}, ul); if (t.utc) el('time', {}, li, hm(t.utc)); li.append(`${name(t.from)} to ${name(t.to)}: ${t.text}`) }) }
      if (sv.log.length) { el('h3', {}, d, 'Session log'); const ul = el('ul', { class: 'log' }, d); sv.log.forEach(l => { const li = el('li', {}, ul); if (l.utc) el('time', {}, li, hm(l.utc)); el('b', {}, li, l.kind); li.append(' ' + l.t) }) }
    })
  }
  function render() {
    const P = plain(M), dm = $('demo'); dm.textContent = P.banner; dm.hidden = !P.banner; document.body.classList.toggle('replay', !!M.demo)
    // the headline; clicking it opens the full request in Details
    const tk = $('task'); tk.textContent = P.title; tk.hidden = !P.title; tk.title = P.task   // hover or focus shows the full request; a click opens it in Details
    const st = $('run-state'); st.textContent = P.chip; st.dataset.state = M.state.toLowerCase().replace(/\s+/g, '-')
    // narrow screens put the plan first only while it waits for approval; once running, the board comes first
    document.body.classList.toggle('awaiting', st.dataset.state === 'awaiting-approval')
    const a = document.activeElement, keep = a && a.closest && a.closest('.hub') ? a.closest('.hub').dataset.role : null
    const inDetail = a && a.closest && a.closest('#detail') ? (a.classList.contains('close') ? '.close' : 'h2') : null
    document.body.classList.toggle('stack', stacked())
    rail(); drawGraph(); drawLane()
    if (keep && M.roles.includes(keep)) { const h = document.querySelector(`.hub[data-role="${keep}"]`); if (h) h.focus({ preventScroll: true }) }
    if (pinned && (M.roles.includes(pinned) || (pinned.startsWith('scout:') && scoutOf(pinned).x))) detail(pinned, true)
    // the detail was rebuilt just above; put focus back where it was inside it
    if (inDetail && pinned) { const t = document.querySelector('#detail ' + inDetail); if (t) t.focus({ preventScroll: true }) }
    $('announce').textContent = [P.heading, P.now].filter(Boolean).join('. ')
  }
  async function poll() {
    const c = $('connection')
    try {
      const res = await fetch('./events', { cache: 'no-store' })
      if (!res.ok) throw Error()
      const records = await res.json(); if (!Array.isArray(records)) throw Error()
      c.hidden = true; c.dataset.online = 'true'
      const reset = seen > records.length || (seen && JSON.stringify(records[seen - 1]) !== previous)
      if (reset || seen < records.length) { seen = records.length; previous = JSON.stringify(records[seen - 1]); M = model(records); render() }
    } catch { c.textContent = 'Lost connection to the run. Trying again.'; c.hidden = false; c.dataset.online = 'false' }
    finally { setTimeout(poll, 800) }
  }
  M = model([]); wire(); render(); poll()
})()

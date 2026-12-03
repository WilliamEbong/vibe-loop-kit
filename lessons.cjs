'use strict';
// Project lessons as trials (D8). One store: the project's .vibe-loop/lessons.md. A row whose last column holds
// "sign: <number>; kind: <agent kind or all>" is a change with a named sign: approving it puts it on trial for its
// next three measured runs, one trial per agent kind. At the end of every run the kit (no model call) compares the
// run's numbers with earlier comparable runs, settles trials, and names at most one lesson to retire.
// Usage: node lessons.cjs approve <project> L-nnn | retire <project> L-nnn | settle <project> <session> <revision>
const fs = require('node:fs');
const path = require('node:path');

// Numbers a sign may name; lower is better for each.
const NUMBERS = ['elapsedMinutes', 'agentMinutes', 'sessions', 'reviewCalls', 'rounds', 'firstPassMisses', 'fixRounds', 'tokensOut'];
const TRIAL_RUNS = 3, RETIRE_RUNS = 4, BASELINE_RUNS = 5;

const lessonsFile = project => path.join(project, '.vibe-loop', 'lessons.md');
function load(project) {
  let body = '';
  try { body = fs.readFileSync(lessonsFile(project), 'utf8'); } catch (e) { if (e.code !== 'ENOENT') throw e; }
  const lines = body.split(/\r?\n/);
  const rows = [];
  lines.forEach((line, i) => {
    const cells = line.trim().split('|').map(c => c.trim());
    if (cells.length === 8 && /^L-\d+$/.test(cells[1])) rows.push({ i, id: cells[1], state: cells[2], text: cells[4], cells, ...meta(cells[6]) });
  });
  return { lines, rows };
}
function meta(revisit) {
  const sign = /\bsign:\s*(\w+)/.exec(revisit), kind = /\bkind:\s*([\w-]+)/.exec(revisit), trial = /\btrial:\s*([-\d.,]*)/.exec(revisit);
  return { sign: sign && NUMBERS.includes(sign[1]) ? sign[1] : null, kind: kind ? kind[1] : 'all',
    deltas: trial && trial[1] ? trial[1].split(',').filter(Boolean).map(Number) : [] };
}
function setRow(file, row, state, deltas) {
  const cells = row.cells.slice();
  cells[2] = state;
  if (deltas) cells[6] = cells[6].replace(/;?\s*trial:\s*[-\d.,]*/, '') + '; trial: ' + deltas.map(d => +d.toFixed(2)).join(',');
  file.lines[row.i] = cells.join(' | ').trim();
  row.state = state; if (deltas) row.deltas = deltas;
}
function save(project, file) {
  const target = lessonsFile(project), temp = target + '.' + process.pid + '.tmp';
  fs.writeFileSync(temp, file.lines.join('\n'), 'utf8');
  fs.renameSync(temp, target);
}
const sameKind = (a, b) => a.kind === 'all' || b.kind === 'all' || a.kind === b.kind;
function refusal(message) { const e = Error(message); e.exitCode = 3; return e; }

function approve(project, id) {
  const file = load(project), row = file.rows.find(r => r.id === id);
  if (!row) throw refusal('No lesson ' + id + '.');
  if (['approved', 'trial', 'waiting'].includes(row.state)) return id + ' is already ' + row.state + '.';
  let state = 'approved';
  if (row.sign) state = file.rows.some(r => r !== row && r.state === 'trial' && sameKind(r, row)) ? 'waiting' : 'trial';
  setRow(file, row, state);
  save(project, file);
  return id + ' is ' + state + (state === 'trial' ? ' for its next ' + TRIAL_RUNS + ' measured runs (sign: ' + row.sign + ').' : state === 'waiting' ? ': another ' + row.kind + ' trial is running.' : '.');
}
function retire(project, id) {
  const file = load(project), row = file.rows.find(r => r.id === id);
  if (!row) throw refusal('No lesson ' + id + '.');
  setRow(file, row, 'retired'); save(project, file);
  return id + ' is retired.';
}

function runs(project) {
  const out = [];
  for (const name of ['measurements-1.jsonl', 'measurements.jsonl']) {
    let text = '';
    try { text = fs.readFileSync(path.join(project, '.vibe-loop', name), 'utf8'); } catch { continue; }
    for (const line of text.split(/\r?\n/)) { try { const r = JSON.parse(line); if (r.kind === 'run') out.push(r); } catch { /* skip */ } }
  }
  return out;
}
function value(run, number) {
  if (number === 'fixRounds') return Object.values(run.fixRounds || {}).reduce((a, b) => a + Number(b || 0), 0);
  const v = Number(run[number]);
  return Number.isFinite(v) ? v : null;
}
const median = xs => { const s = xs.slice().sort((a, b) => a - b), m = s.length >> 1; return s.length ? (s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2) : null; };
const active = (run, id) => (run.lessons || []).includes(id);
// Earlier runs like this one: same graph, else same size; only measured runs; optionally only runs without a lesson.
function comparable(all, index, without) {
  const before = all.slice(0, index).filter(r => Number(r.elapsedMinutes) > 0 && (!without || !active(r, without)));
  const run = all[index];
  let same = before.filter(r => r.graph === run.graph);
  if (!same.length) same = before.filter(r => r.size === run.size);
  return same.slice(-BASELINE_RUNS);
}
function delta(all, index, number, without) {
  const base = median(comparable(all, index, without).map(r => value(r, number)).filter(v => v !== null));
  const now = value(all[index], number);
  return base === null || now === null ? null : now - base;
}

function settle(project, session, revision) {
  const all = runs(project);
  const index = all.map((r, i) => (r.session === session && String(r.revision) === String(revision) ? i : -1)).filter(i => i >= 0).pop();
  if (index === undefined) return 'Performance: no measurement for this run.';
  const run = all[index];
  const folder = path.join(project, '.vibe-loop', 'sessions', session);
  const record = path.join(folder, 'performance-r' + revision + '.md');
  if (fs.existsSync(record)) return fs.readFileSync(record, 'utf8').trim(); // already settled: never count a run twice

  const earlier = comparable(all, index);
  const table = NUMBERS.map(n => {
    const base = median(earlier.map(r => value(r, n)).filter(v => v !== null));
    return '| ' + n + ' | ' + (value(run, n) ?? '-') + ' | ' + (base === null ? '-' : +base.toFixed(1)) + ' |';
  });
  // Across runs: which numbers got better, and the one furthest behind, where the run's one proposal should aim.
  const gaps = NUMBERS.map(n => { const b = median(earlier.map(r => value(r, n)).filter(v => v !== null)), v = value(run, n); return b && v !== null ? { n, v, b, d: (v - b) / b } : null; }).filter(Boolean);
  const better = gaps.filter(g => g.d < 0).map(g => g.n + ' ' + g.v + ' (earlier ' + +g.b.toFixed(1) + ')');
  const worst = gaps.filter(g => g.d > 0.1).sort((a, b) => b.d - a.d)[0];
  const file = load(project), said = [], used = run.lessons || [];
  let changed = false;
  // Trials: each run that used the change adds one difference against earlier runs without it.
  for (const row of file.rows.filter(r => r.state === 'trial' && used.includes(r.id))) {
    const d = delta(all, index, row.sign, row.id);
    if (d === null) { said.push(row.id + ' trial: no earlier comparable run without it, so this run does not count.'); continue; }
    const deltas = row.deltas.concat(d);
    if (deltas.length < TRIAL_RUNS) { setRow(file, row, 'trial', deltas); said.push(row.id + ' trial ' + deltas.length + '/' + TRIAL_RUNS + ': ' + row.sign + ' ' + (d > 0 ? '+' : '') + +d.toFixed(1) + ' against earlier runs.'); changed = true; continue; }
    const mean = deltas.reduce((a, b) => a + b, 0) / deltas.length;
    const kept = mean < 0;
    setRow(file, row, kept ? 'approved' : 'off', deltas); changed = true;
    said.push(row.id + (kept ? ' kept: ' : ' switched off by the kit: ') + row.sign + ' changed by ' + +mean.toFixed(1) + ' on average over ' + TRIAL_RUNS + ' runs. Tell the owner.');
    const next = file.rows.find(r => r.state === 'waiting' && sameKind(r, row));
    if (next) { setRow(file, next, 'trial'); said.push(next.id + ' starts its trial.'); }
  }
  // Retirement: an approved lesson used in several measured runs with no gain on its sign (else agent minutes).
  for (const row of file.rows.filter(r => r.state === 'approved' && used.includes(r.id))) {
    const number = row.sign || 'agentMinutes';
    const ds = all.map((r, i) => (active(r, row.id) ? delta(all, i, number, row.id) : null)).filter(d => d !== null);
    if (ds.length >= RETIRE_RUNS && ds.reduce((a, b) => a + b, 0) / ds.length >= 0) {
      said.push('Retire ' + row.id + '? Used in ' + ds.length + ' measured runs; ' + number + ' was no lower than in runs without it. Ask the owner; on yes run lessons.cjs retire.');
      break;
    }
  }
  if (changed) save(project, file);
  const text = ['# Performance, revision ' + revision, '',
    'This run against the median of ' + earlier.length + ' earlier comparable run(s) (same graph, else same size). Lower is better.', '',
    '| Number | This run | Earlier |', '|---|---|---|', ...table, '',
    'Improved against earlier runs: ' + (better.length ? better.join(', ') : earlier.length ? 'none' : 'no earlier run to compare') + '.',
    worst ? 'Furthest behind: ' + worst.n + ' ' + worst.v + ' against ' + +worst.b.toFixed(1) + ' (+' + Math.round(worst.d * 100) + '%). Aim this run\'s one proposal at it.'
      : 'Furthest behind: none; no number is more than 10% behind the earlier runs. Propose nothing unless the records show a problem.',
    'Lessons active: ' + (used.length ? used.join(', ') : 'none') + '.', ...said].join('\n');
  fs.mkdirSync(folder, { recursive: true });
  fs.writeFileSync(record, text + '\n', 'utf8');
  return text;
}

function main([command, project, ...rest]) {
  if (!project) throw refusal('Use approve <project> L-nnn, retire <project> L-nnn, or settle <project> <session> <revision>.');
  if (command === 'approve') return approve(project, rest[0]);
  if (command === 'retire') return retire(project, rest[0]);
  if (command === 'settle') return settle(project, rest[0], rest[1]);
  throw refusal('Unknown command ' + command + '.');
}
if (require.main === module) {
  try { console.log(main(process.argv.slice(2))); } catch (e) { console.error(e.message); process.exitCode = e.exitCode || 1; }
}
module.exports = { approve, retire, settle, load, NUMBERS };

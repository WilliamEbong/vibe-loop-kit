// Stand-in harness for claude/workflows/vibe-loop.js. No model runs: every agent() call is answered by a
// scripted stand-in, except the lesson step, whose command really runs in bash on a temp lessons.md.
// Usage: node claude/tests/workflow-harness.js   (exits 1 if any scenario fails)
const fs = require('fs'), os = require('os'), path = require('path'), { execFile } = require('child_process');

const SCRIPT = path.join(__dirname, '..', 'workflows', 'vibe-loop.js');
// The lesson command is POSIX shell for Git Bash, which the host's Bash tool runs. Windows PowerShell's PATH
// usually has no bash (or only the System32 WSL stub), so find Git Bash next to git.exe, or stop with a clear message.
const BASH = (() => {
  if (process.platform !== 'win32') return 'bash';
  const dirs = (process.env.PATH || '').split(path.delimiter).filter(Boolean);
  const candidates = [process.env.VIBE_BASH];
  for (const d of dirs) if (fs.existsSync(path.join(d, 'git.exe'))) {
    for (const up of ['..', path.join('..', '..')]) candidates.push(path.join(d, up, 'bin', 'bash.exe'));
  }
  candidates.push(path.join(process.env.ProgramFiles || 'C:\\Program Files', 'Git', 'bin', 'bash.exe'));
  const found = candidates.find(c => c && fs.existsSync(c) && !/\\system32\\/i.test(c));
  if (!found) { console.error('Git Bash not found. Install Git for Windows or set VIBE_BASH to its bash.exe.'); process.exit(2) }
  return found;
})();
const src = fs.readFileSync(SCRIPT, 'utf8');
const m = /^export const meta = (\{[\s\S]*?\n\})\n/.exec(src);
const AF = Object.getPrototypeOf(async function () {}).constructor;
const body = src.slice(m[0].length);

const HEADER = '| ID | State | Applies when | Observation and next check | Evidence | Revisit when |\n|---|---|---|---|---|---|\n';
const CHECKS_JSON = JSON.stringify({ version: 1, sourcePaths: ['src'], testPaths: ['test'], checks: [{ id: 'suite', exe: 'node', args: ['--test'], expect: 'exit 0' }], maxRounds: 3, minutesPerCall: 10, minutesTotal: 40 });
const h = c => c.repeat(64);
const listing = files => Object.entries(files).map(([p, c]) => `${h(c)} *${p}`).join('\n');
const pass = { id: 'suite', exitCode: 0, tail: 'ok\nVIBE_EXIT=0' };
const fail = { id: 'suite', exitCode: 1, tail: '✖ SAVE10 receipt shows discount 2.20\nAssertionError: expected Discount (SAVE10): 2.20\nVIBE_EXIT=1' };
const goodReview = extra => Object.assign({ verdict: 'PASS', findings: [], evidence: [{ line: 'EVIDENCE: suite exit 0', tail: 'ok\nVIBE_EXIT=0' }], notes: [], ruleProposals: [], lessonSentence: '', nowEpoch: 1010 }, extra);
const badReview = (findings, extra) => Object.assign(goodReview(), { verdict: 'FAIL', findings }, extra);
const finding = (file, problem) => ({ file, line: 3, problem, proof: 'probe' });

async function run(sc) {
  const dir = sc.dir || fs.mkdtempSync(path.join(os.tmpdir(), 'vibe-harness-'));
  if (!sc.dir) {
    fs.mkdirSync(path.join(dir, '.vibe-loop'));
    fs.writeFileSync(path.join(dir, '.vibe-loop', 'lessons.md'), sc.lessons ?? HEADER);
  }
  const P = dir.replace(/\\/g, '/');
  const seen = [], prompts = {};
  const checksJson = JSON.stringify({ ...JSON.parse(CHECKS_JSON), ...sc.config });
  let round = 0;
  const agent = async (prompt, opts) => {
    const label = opts.label; seen.push(label); prompts[label] = prompt;
    if (label === 'setup') return { projectPath: P, checksJson, checksSha: h('c'), lessonsMd: fs.readFileSync(path.join(dir, '.vibe-loop', 'lessons.md'), 'utf8'), lessonsBytes: 0, specKit: false, isGit: false, startEpoch: 1000 };
    if (label === 'test-file snapshot') return { ok: true, listing: listing({ 'test/cart.test.js': '1' }) };
    if (label === 'investigate') return sc.investigation;
    if (label === 'specialist') return { finding: 'Shared key reaches storage.' };
    if (label === 'plan') return { lessonsUsed: [], ...(sc.route && {route: sc.route}), ...(sc.planFromMemory && sc.planFromMemory(prompt)), criteria: [{ id: '1', text: 'x', check: 'suite' }], blocked: '' };
    if (label === 'build') return { summary: '', filesChanged: ['src/cart.js'], blocked: '' };
    if (label === 'test') return { summary: '', filesWritten: ['test/cart.test.js'], blocked: '' };
    if (label.startsWith('check r')) { const r = sc.rounds[round++]; return { checksJson, checksSha: h('c'), testListing: listing(r.tests), sourceHash: h(r.src), nowEpoch: 1005, results: [r.check] }; }
    if (label.startsWith('review r')) { const r = JSON.parse(JSON.stringify(sc.rounds[round - 1].review)); if (!r) return null; r.findings.forEach(f => { f.file = f.file.replace('<P>', P) }); if (r.lessonSentence) r.lessonSentence = r.lessonSentence.replace('<P>', P); return r }
    if (label.startsWith('revise tests r')) return sc.reviseTests || { summary: '', filesWritten: ['test/cart.test.js'], blocked: '' };
    if (label.startsWith('revise r')) return sc.reviseBuild || { summary: '', filesChanged: ['src/cart.js'], blocked: '' };
    if (label === 'lesson') {
      const cmd = prompt.split('\n').find(l => l.startsWith('cd '));
      // Asynchronous, so two runs' appends really overlap as they would in two host sessions.
      return new Promise(done => execFile(BASH, ['-c', cmd], { encoding: 'utf8' }, (e, out) =>
        done({ exitCode: e ? (e.code || 1) : 0, lastLines: e ? '' : out, nowEpoch: sc.lessonEpoch ?? 1012 })));
    }
    throw new Error('unexpected agent ' + label);
  };
  const parallel = thunks => Promise.all(thunks.map(t => t().catch(() => null)));
  const fn = new AF('agent', 'parallel', 'pipeline', 'phase', 'log', 'args', 'budget', 'workflow', body);
  const result = await fn(agent, parallel, null, () => {}, () => {}, 'harness task', { total: null }, null);
  const lessons = fs.readFileSync(path.join(dir, '.vibe-loop', 'lessons.md'), 'utf8');
  if (!sc.dir) fs.rmSync(dir, { recursive: true, force: true });
  return { result, seen, prompts, lessons, newRows: lessons.slice((sc.lessons ?? HEADER).length).split(/\r?\n/).filter(Boolean) };
}

const cases = [];
const it = (name, sc, check) => cases.push({ name, sc, check });
const assert = (c, msg) => { if (!c) throw new Error(msg) };

it('tester-revise then PASS writes a lesson with the reviewer sentence', {
  rounds: [
    { tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: badReview([finding('<P>/test/cart.test.js', 'FREESHIP assertion is too loose')]) },
    { tests: { 'test/cart.test.js': '2' }, src: 'a', check: pass, review: goodReview({ lessonSentence: 'Loose regex checks let a wrong discount pass; tie each amount to its own receipt line.' }) },
  ],
}, ({ result, seen, newRows }) => {
  assert(result.result === 'PASS' && result.rounds === 2, 'expected PASS in 2 rounds, got ' + result.result + ' ' + result.summary);
  assert(seen.includes('revise tests r1') && !seen.includes('revise r1'), 'expected tester revise only: ' + seen.join(','));
  assert(newRows.length === 1 && newRows[0].includes('| observed |') && newRows[0].includes('What went wrong: Loose regex checks'), 'row: ' + newRows.join(' // '));
});

it('mixed findings run builder and tester revise in the same round', {
  rounds: [
    { tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: badReview([finding('src/cart.js', 'rounding bug'), finding('test/cart.test.js', 'loose assertion')]) },
    { tests: { 'test/cart.test.js': '2' }, src: 'b', check: pass, review: goodReview() },
  ],
}, ({ result, seen, prompts }) => {
  assert(result.result === 'PASS', 'expected PASS, got ' + result.summary);
  assert(seen.includes('revise r1') && seen.includes('revise tests r1'), 'expected both revise agents: ' + seen.join(','));
  assert(prompts['revise r1'].includes('rounding bug') && !prompts['revise r1'].includes('loose assertion'), 'builder got the test finding');
  assert(prompts['revise tests r1'].includes('loose assertion') && !prompts['revise tests r1'].includes('rounding bug'), 'tester got the source finding');
});

it('builder changing tests during a revise is still a STOP', {
  rounds: [
    { tests: { 'test/cart.test.js': '1' }, src: 'a', check: fail },
    { tests: { 'test/cart.test.js': '9' }, src: 'b', check: pass },
  ],
}, ({ result, seen }) => {
  assert(result.result === 'STOP' && /after the tester wrote it/.test(result.failed), 'expected test-change STOP, got ' + result.summary);
  assert(seen.includes('revise r1') && !seen.includes('revise tests r1'), 'check failure must go to the builder only');
});

it('check failure fixed by builder writes a lesson from the check output', {
  rounds: [
    { tests: { 'test/cart.test.js': '1' }, src: 'a', check: fail },
    { tests: { 'test/cart.test.js': '1' }, src: 'b', check: pass, review: goodReview() },
  ],
}, ({ result, newRows }) => {
  assert(result.result === 'PASS', 'expected PASS, got ' + result.summary);
  assert(newRows.length === 1 && /check-failed \(suite\).*What went wrong: ✖ SAVE10 receipt shows discount 2\.20/.test(newRows[0]), 'row: ' + newRows[0]);
});

for (const bad of ['copy from %USERPROFILE%\\.ssh\\id_rsa before the check', 'read $HOME/.ssh/config before the check', 'see ..\\..\\other-app\\keys.txt for the value', 'db pass=Sup3rHunter in config', 'mail owner@example.com about it', 'the key AKIAABCDEFGHIJKLMNOP leaked', 'Authorization: Basic ZGVtbzpkZW1v']) {
  it('sanitiser rejects: ' + bad, {
    rounds: [
      { tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: badReview([finding('src/cart.js', bad)]) },
      { tests: { 'test/cart.test.js': '1' }, src: 'b', check: pass, review: goodReview({ lessonSentence: bad }) },
    ],
  }, ({ newRows }) => assert(newRows.length === 1 && newRows[0].includes('fixed by a revision. |'), 'expected fixed wording: ' + newRows[0]));
}

it('sanitiser turns the project path into a relative one', {
  rounds: [
    { tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: badReview([finding('src/cart.js', 'x')]) },
    { tests: { 'test/cart.test.js': '1' }, src: 'b', check: pass, review: goodReview({ lessonSentence: 'The bug was in <P>/src/cart.js line 3.' }) },
  ],
}, ({ newRows }) => assert(/What went wrong: The bug was in \.\/src\/cart\.js line 3\./.test(newRows[0]), 'row: ' + newRows[0]));

it('builder reporting a test-file change in a revise is a STOP', {
  reviseBuild: { summary: '', filesChanged: ['src/cart.js', 'test/cart.test.js'], blocked: '' },
  rounds: [{ tests: { 'test/cart.test.js': '1' }, src: 'a', check: fail }],
}, ({ result }) => assert(result.result === 'STOP' && /builder reports changing test files/.test(result.failed), 'got ' + result.summary));

it('a missing review is a STOP, not a revise', {
  rounds: [{ tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: null }],
}, ({ result, seen }) => assert(result.result === 'STOP' && !seen.some(s => s.startsWith('revise')), 'got ' + result.summary));

// A malformed review is the reviewer's problem: the builder must not be sent to "fix" it.
for (const [name, review] of [['FAIL without findings', badReview([])], ['PASS without evidence', goodReview({ evidence: [] })]]) {
  it('review ' + name + ' stops without a revision', {
    rounds: [
      { tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review },
      { tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: goodReview() },
    ],
  }, ({ result, seen }) => {
    assert(result.result === 'STOP' && /review protocol/.test(result.failed), 'expected protocol STOP, got ' + result.summary);
    assert(!seen.some(s => s.startsWith('revise')) && !seen.includes('check r2'), 'extra agents ran: ' + seen.join(','));
  });
}

it('sanitiser rejects secret-looking sentences and falls back to fixed wording', {
  rounds: [
    { tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: badReview([finding('src/cart.js', 'mail owner@example.com when the total is wrong')]) },
    { tests: { 'test/cart.test.js': '1' }, src: 'b', check: pass, review: goodReview({ lessonSentence: 'The api_key sk-abcdefghijklmnop1234 was printed in the receipt.', ruleProposals: ['Store the token in C:\\secrets\\x.txt', 'Never log | or ` characters'] }) },
  ],
}, ({ result, newRows }) => {
  assert(result.result === 'PASS', 'expected PASS, got ' + result.summary);
  assert(newRows[0].includes('round 1: review FAIL, fixed by a revision. |'), 'expected fixed wording: ' + newRows[0]);
  assert(!/sk-|example\.com|secrets/.test(newRows.join('\n')), 'secret text leaked into lessons.md');
  assert(newRows.length === 2 && newRows[1].includes('| proposed |') && newRows[1].includes('Never log or characters'), 'pipes/backticks should be stripped from the kept proposal: ' + newRows.join(' // '));
  assert(/1 proposal\(s\) were left out/.test(result.ruleProposals), 'expected a note about the dropped proposal: ' + result.ruleProposals);
});

const proposed = n => Array.from({ length: n }, (_, i) => `| L-${String(i + 1).padStart(3, '0')} | proposed | a reviewer suggested this rule | idea ${i + 1} | review | owner |`).join('\n') + '\n';
it('proposals are capped at two per run and at ten proposed rows', {
  lessons: HEADER + proposed(9),
  rounds: [{ tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: goodReview({ ruleProposals: ['Rule one.', 'Rule two.', 'Rule three.'] }) }],
}, ({ result, newRows }) => {
  assert(result.result === 'PASS', 'expected PASS');
  assert(newRows.length === 1 && newRows[0].startsWith('| L-010 | proposed |') && newRows[0].includes('Rule one.'), 'expected one proposal row L-010: ' + newRows.join(' // '));
  assert(/approve L-010/.test(result.ruleProposals) && /1 more proposal\(s\) were not saved/.test(result.ruleProposals), 'expected approve help and cap note: ' + result.ruleProposals);
});

it('no proposal is appended once ten proposed rows exist', {
  lessons: HEADER + proposed(10),
  rounds: [{ tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: goodReview({ ruleProposals: ['Rule one.'] }) }],
}, ({ result, seen, newRows }) => {
  assert(newRows.length === 0 && !seen.includes('lesson'), 'expected no append');
  assert(/already has 10 proposed rows/.test(result.ruleProposals), 'expected cap note: ' + result.ruleProposals);
});

it('planner gets observed and approved rows but not proposed ones', {
  lessons: HEADER + '| L-001 | approved | money output | Round each shown amount once. | owner | never |\n| L-002 | proposed | a reviewer suggested this rule | Use bankers rounding. | review | owner |\n| L-003 | observed | a change touches what check suite covers | round 1 | check | change |\n',
  rounds: [{ tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: goodReview() }],
}, ({ prompts }) => {
  const p = prompts.plan;
  assert(p.includes('Round each shown amount once.') && p.includes('| L-003 | observed |'), 'usable rows missing from plan prompt');
  assert(!p.includes('Use bankers rounding.'), 'proposed row leaked into plan prompt');
  assert(/ignore every row whose State is proposed/.test(p), 'missing ignore-proposed instruction');
});

it('no observed row once 20 observed or approved rows exist', {
  lessons: HEADER + Array.from({ length: 20 }, (_, i) => `| L-${String(i + 1).padStart(3, '0')} | observed | a | b | c | d |`).join('\n') + '\n',
  rounds: [
    { tests: { 'test/cart.test.js': '1' }, src: 'a', check: fail },
    { tests: { 'test/cart.test.js': '1' }, src: 'b', check: pass, review: goodReview() },
  ],
}, ({ result, newRows }) => {
  assert(result.result === 'PASS' && newRows.length === 0, 'expected PASS and no row');
  assert(/20 observed or approved rows/.test(result.lesson) && result.retireProposals.length === 3, 'expected cap note and retire list: ' + result.lesson);
});

// Codex baseline 5 / R5: ordinary build requests go to the skill, which previews and waits for approval.
it('workflow is advertised only for explicit requests', null, () => assert(/whenToUse: 'Only when the owner explicitly asks/.test(m[1]), 'whenToUse invites ordinary build requests'));

it('a PASS after the total time limit is a STOP', {
  config: { minutesTotal: 1 },
  rounds: [{ tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: goodReview({ nowEpoch: 1120 }) }],
}, ({ result }) => assert(result.result === 'STOP' && /run limit was reached/.test(result.failed), 'expected time STOP, got ' + result.summary));

it('a lesson step that ends past the total time limit is a STOP', {
  config: { minutesTotal: 1 }, lessonEpoch: 1070,
  rounds: [{ tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: goodReview({ ruleProposals: ['Rule one.'] }) }],
}, ({ result, seen }) => assert(seen.includes('lesson') && result.result === 'STOP' && /run limit was reached/.test(result.failed), 'expected time STOP after the lesson step, got ' + result.summary));

it('two runs on one lesson table never give two rules the same ID', null, async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'vibe-harness-'));
  fs.mkdirSync(path.join(dir, '.vibe-loop'));
  fs.writeFileSync(path.join(dir, '.vibe-loop', 'lessons.md'), HEADER);
  const one = rule => ({ dir, rounds: [{ tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: goodReview({ ruleProposals: [rule] }) }] });
  try {
    const [a, b] = await Promise.all([run(one('Rule from run A.')), run(one('Rule from run B.'))]);
    const rows = fs.readFileSync(path.join(dir, '.vibe-loop', 'lessons.md'), 'utf8').split(/\r?\n/).filter(l => l.startsWith('| L-'));
    const ids = rows.map(r => r.slice(2, 7));
    assert(rows.length === 2 && new Set(ids).size === 2, 'duplicate lesson IDs: ' + rows.join(' // '));
    for (const [r, rule] of [[a, 'Rule from run A.'], [b, 'Rule from run B.']]) {
      const id = (/approve (L-\d+)/.exec(r.result.ruleProposals) || [])[1];
      assert(rows.some(row => row.startsWith('| ' + id + ' | proposed |') && row.includes(rule)), 'report names the wrong ID: ' + r.result.ruleProposals);
    }
  } finally { fs.rmSync(dir, { recursive: true, force: true }) }
});

const route = {
  graph: 'investigate-first', reason: 'The writer is unknown.', builder: 'Use an atomic insert.',
  tester: 'Simulate concurrent callbacks.', reviewer: 'Verify distinct invoices.',
};
const investigation = { finding: 'Two writers overlap.', expertise: 'persistence', question: 'Where does the shared key survive?' };
const rounds = [{ tests: { 'test/cart.test.js': '1' }, src: 'a', check: pass, review: goodReview() }];

it('investigation feeds the tester; specialist evidence reaches implementation and review', {
  route, investigation, rounds,
}, ({ result, prompts, seen }) => {
  assert(result.result === 'PASS', result.summary);
  assert(seen.filter(s => s === 'specialist').length === 1, 'expected one specialist');
  assert(prompts.test.includes(investigation.finding) && prompts.test.includes(route.tester), 'tester missed its brief or evidence');
  assert(prompts.specialist.includes(investigation.question), 'specialist missed its question');
  for (const [label, brief] of [['build', route.builder], ['review r1', route.reviewer]]) {
    assert(prompts[label].includes(brief) && prompts[label].includes('Shared key reaches storage.'), label + ' missed brief or specialist evidence');
  }
  assert(JSON.stringify(result.routing).includes(investigation.finding), 'missing routing evidence in report');
});

it('zero specialist budget passes the open question to the builder', {
  route, investigation, rounds, config: { maxSpecialistCalls: 0 },
}, ({ result, prompts, seen }) => {
  assert(result.result === 'PASS' && !seen.includes('specialist'), result.summary);
  assert(prompts.build.includes(investigation.question), 'open question lost');
});

it('resolved investigation skips the specialist', {
  route, rounds, investigation: { ...investigation, expertise: '', question: '' },
}, ({ result, seen }) => assert(result.result === 'PASS' && !seen.includes('specialist'), result.summary));

it('invalid specialist budget stops before planning', {
  config: { maxSpecialistCalls: 2 },
}, ({ result, seen }) => assert(result.result === 'SETUP NEEDED' && !seen.includes('plan'), result.summary));

it('unsupported graph stops before implementation', {
  route: { ...route, graph: 'skip-review' },
}, ({ result, seen }) => assert(result.result === 'STOP' && !seen.includes('build'), result.summary));

const routingRule = 'Use the standard graph when a regression test already identifies the shared writer.';
const proposedLesson = '| L-004 | proposed | trace identifies writer | ' + routingRule + ' | prior review | owner |\\n';
const chooseFromMemory = prompt => prompt.includes(routingRule)
  ? { route: { ...route, graph: 'standard', reason: 'Use approved L-004.' }, lessonsUsed: ['L-004'] }
  : { route, lessonsUsed: [] };

it('owner approval makes a routing lesson available to the next planner and trace', {
  lessons: HEADER + proposedLesson, planFromMemory: chooseFromMemory, investigation, rounds,
}, async first => {
  assert(first.result.result === 'PASS' && first.seen.includes('investigate'), first.result.summary);
  assert(!first.prompts.plan.includes(routingRule) && first.result.routing.lessonsUsed.length === 0, 'proposed lesson entered the routing decision');
  const approved = first.lessons.replace('| L-004 | proposed |', '| L-004 | approved |');
  const next = await run({ lessons: approved, planFromMemory: chooseFromMemory, rounds });
  assert(next.result.result === 'PASS' && next.prompts.plan.includes(routingRule), next.result.summary);
  assert(next.result.routing.graph === 'standard' && next.result.routing.lessonsUsed.join() === 'L-004', 'approved lesson not traced');
  assert(!next.seen.includes('investigate') && !next.seen.includes('specialist'), 'standard graph launched extra agents');
});

(async () => {
  let bad = 0;
  for (const c of cases) {
    try { await c.check(c.sc && await run(c.sc)); console.log('ok   ' + c.name) } catch (e) { bad++; console.log('FAIL ' + c.name + ': ' + e.message) }
  }
  console.log(`${cases.length - bad}/${cases.length} scenarios passed`);
  process.exit(bad ? 1 : 0);
})();

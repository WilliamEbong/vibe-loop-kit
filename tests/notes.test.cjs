'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawn } = require('node:child_process');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'vibe-notes-test-'));
process.env.VIBE_LOOP_HOME = root; // children inherit it
const notesPath = path.resolve(__dirname, '..', 'notes.cjs');
const notes = require(notesPath);

// Each scenario gets its own home inside the temp dir.
let n = 0;
function fresh() { const h = path.join(root, 'home' + (++n)); process.env.VIBE_LOOP_HOME = h; return h; }
function cli(...args) {
  try {
    const stdout = execFileSync(process.execPath, [notesPath, ...args], { encoding: 'utf8', stdio: 'pipe', env: process.env });
    return { status: 0, stdout: stdout.trim(), stderr: '' };
  } catch (e) { return { status: e.status, stdout: String(e.stdout || '').trim(), stderr: String(e.stderr || '').trim() }; }
}
const propose = (text, ...more) => cli('propose', '--text', text, ...more);

async function main() {
  const project = path.join(root, 'shop-front');
  fs.mkdirSync(path.join(project, 'src'), { recursive: true });
  fs.writeFileSync(path.join(project, 'cart.js'), '');

  // Codex review regressions: connection-string passwords, nested project files, project names in evidence, lost locks.
  fresh();
  assert.equal(propose('Example connection used PWD=demo').status, 3);
  fs.mkdirSync(path.join(project, 'tests'), { recursive: true });
  fs.writeFileSync(path.join(project, 'tests', 'checkout.test.js'), '');
  assert.equal(propose('Update checkout.test.js before release', '--project', project).status, 2);
  assert.equal(propose('A generic host fact', '--evidence', 'Observed in cart.js', '--project', project).status, 2);
  assert.equal(propose('Unsafe evidence is refused before routing', '--evidence', 'cart.js, password=example', '--project', project).status, 3);
  const engineNamed = path.join(root, 'codex');
  fs.mkdirSync(engineNamed, { recursive: true });
  assert.equal(propose('Runner evidence naming the engine stays global', '--evidence', 'Reviewer, codex run 2026-11-27', '--project', engineNamed).status, 0);

  {
    const h = fresh();
    fs.mkdirSync(path.join(h, 'notes.lock'), { recursive: true });
    fs.writeFileSync(path.join(h, 'notes.lock', 'owner'), 'someone-else');
    const stale = new Date(Date.now() - 120000);
    fs.utimesSync(path.join(h, 'notes.lock'), stale, stale);
    assert.equal(propose('A stale lock from a crashed writer is reclaimed').status, 0);
    assert.ok(!fs.existsSync(path.join(h, 'notes.lock')));
  }

  // Final-review regressions: credentials in headers, README naming, evidence naming, folder paths, ID reuse.
  {
    const h = fresh();
    assert.equal(propose('Header was Authorization: Basic ZGVtbzpkZW1v').status, 3);
    assert.equal(propose('Basic checks fail on a cold cache').status, 0);
    fs.writeFileSync(path.join(project, 'README.md'), '');
    assert.equal(propose('README.md contains the internal release sequence', '--project', project).status, 2);
    assert.equal(propose('A generic note', '--evidence', 'Observed in shop-front', '--project', project).status, 2);
    assert.equal(propose('Inspect private/releases before startup').status, 3);
    assert.equal(propose('Claude Code can read/write files').status, 0);
    const id = propose('A note that the owner will delete').stdout;
    const body = fs.readFileSync(notes.file(), 'utf8').split(String.fromCharCode(10)).filter(l => !l.startsWith('| ' + id + ' ')).join(String.fromCharCode(10));
    fs.writeFileSync(notes.file(), body);
    assert.notEqual(propose('A different note proposed later').stdout, id);
    void h;
  }

  // 1. IDs and dedupe
  fresh();
  let r = propose('Claude Code cannot run hooks in plan mode');
  assert.equal(r.status, 0); assert.equal(r.stdout, 'G-001');
  r = propose('The host shell resets its directory between calls');
  assert.equal(r.stdout, 'G-002');
  r = propose('Claude Code cannot run hooks in plan mode');
  assert.equal(r.status, 0); assert.equal(r.stdout, 'G-001');
  assert.equal(propose('claude code cannot run hooks in plan mode').stdout, 'G-001');
  assert.equal(fs.readFileSync(notes.file(), 'utf8').split('\n').filter(l => l.startsWith('| G-')).length, 2);

  // 2. project-specific text
  fresh();
  for (const text of ['The shop-front build is slow', 'Edits to cart.js are lost']) {
    r = propose(text, '--project', project);
    assert.equal(r.status, 2, text);
    assert.ok(r.stderr.startsWith('project:') || r.stdout.startsWith('project:'), r.stderr);
    r = cli('classify', '--text', text, '--project', project);
    assert.ok(r.stdout.startsWith('project:'), r.stdout);
  }
  r = propose('Claude Code cannot run hooks in plan mode', '--project', project);
  assert.equal(r.status, 0);
  assert.ok(cli('classify', '--text', 'a plain tool fact', '--project', project).stdout.startsWith('global:'));

  // 3. refusals
  fresh();
  const bad = [
    'Use sk-abcdefghijklmnop for the call', 'Mail me at someone@example.com', 'See http://example.com for more',
    'Look in C:\\x for it', 'Edit src/app.ts first', 'ab '.repeat(70),
  ];
  for (const text of bad) assert.equal(propose(text).status, 3, text.slice(0, 30));
  assert.equal(propose('Run /compact when context fills up').status, 0);

  // 4. read and approve
  fresh();
  propose('Fact one about the host'); propose('Fact two about the host');
  assert.equal(cli('read').stdout, '');
  assert.equal(cli('approve', 'G-001').status, 0);
  assert.equal(cli('approve', 'G-001').status, 0);
  const shown = cli('read').stdout;
  assert.ok(shown.includes('Fact one about the host') && !shown.includes('Fact two'), shown);
  assert.equal(shown.split('\n').length, 1);
  assert.match(fs.readFileSync(notes.file(), 'utf8'), /\| G-001 \| approved \|/);
  assert.match(fs.readFileSync(notes.file(), 'utf8'), /\| G-002 \| proposed \|/);
  assert.equal(cli('approve', 'G-099').status, 1);

  // 5. caps
  fresh();
  const names = 'alpha bravo charlie delta echo foxtrot golf hotel india juliet kilo'.split(' ');
  for (const w of names.slice(0, 10)) assert.equal(propose('Tool fact ' + w).status, 0, w);
  assert.equal(propose('Tool fact ' + names[10]).status, 3);
  const home = fresh();
  fs.mkdirSync(home, { recursive: true });
  const head = '# Global notes\n\n| ID | State | Applies when | Observation and next check | Evidence | Revisit when |\n|---|---|---|---|---|---|\n';
  const per = Math.floor((8160 - head.length) / 20);
  let body = head;
  for (let i = 1; i <= 20; i++) {
    const id = 'G-' + String(i).padStart(3, '0');
    const prefix = '| ' + id + ' | approved | a | ';
    const suffix = ' | c | d |\n';
    body += prefix + 'x'.repeat(per - prefix.length - suffix.length) + suffix;
  }
  assert.ok(Buffer.byteLength(body) > 8100 && Buffer.byteLength(body) <= 8192);
  fs.writeFileSync(notes.file(), body);
  assert.equal(propose('Another tool fact for the file').status, 3);
  assert.equal(fs.readFileSync(notes.file(), 'utf8'), body);

  // 6. concurrency
  const h6 = fresh();
  const results = await Promise.all(Array.from({ length: 6 }, (_, i) => new Promise(resolve => {
    const child = spawn(process.execPath, [notesPath, 'propose', '--text', 'Parallel fact ' + 'abcdef'[i]], { env: process.env });
    let out = '';
    child.stdout.on('data', d => { out += d; });
    child.on('close', code => resolve({ code, out: out.trim() }));
  })));
  assert.deepEqual(results.map(x => x.code), [0, 0, 0, 0, 0, 0]);
  assert.equal(new Set(results.map(x => x.out)).size, 6, JSON.stringify(results));
  assert.ok(!fs.existsSync(path.join(h6, 'notes.lock')));

  // 7. file shape
  const text = fs.readFileSync(notes.file(), 'utf8');
  assert.ok(text.startsWith('# Global notes'));
  const rows = text.split('\n').filter(l => l.startsWith('| G-'));
  assert.equal(rows.length, 6);
  for (const row of rows) assert.equal(row.split('|').length, 8, row);
}

main().then(() => {
  console.log('PASS: notes proposes, dedupes, refuses unsafe or project text, caps rows and bytes, and survives 6 parallel writers.');
}).catch(e => { console.error(e); process.exitCode = 1; }).finally(() => {
  fs.rmSync(root, { recursive: true, force: true });
});

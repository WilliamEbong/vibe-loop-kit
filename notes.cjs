'use strict';
// Global notes: facts about a host, tool or model that hold in any project ("Claude Code cannot do X").
// Anything about one project's code belongs in that project's .vibe-loop/lessons.md instead.
// Usage: node notes.cjs path | read | classify --text T [--project P]
//        | propose --text T [--applies A] [--evidence E] [--project P] | approve G-nnn
// Exit codes: 0 ok, 1 usage or I/O error, 2 project-specific text (file it as a project lesson), 3 refused.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const LIMITS = { proposed: 10, approved: 30, bytes: 8192, text: 200 };
const HEADER = '# Global notes\n\nFacts about hosts, tools and models that hold in any project. Planners use approved rows. ' +
  'A proposed row waits for the owner to ask, for example "approve G-003". Anything about one project\'s code is a project lesson in that project\'s .vibe-loop/lessons.md.\n\n' +
  '| ID | State | Applies when | Observation and next check | Evidence | Revisit when |\n|---|---|---|---|---|---|\n';

const home = () => process.env.VIBE_LOOP_HOME || path.join(os.homedir(), '.vibe-loop');
const file = () => path.join(home(), 'notes.md');

// Same refusals as the runner's lesson text: no secrets, contact details, links, paths or control characters.
const unsafe = [
  /[\p{Cc}\p{Cf}]/u,
  /password|passwd|secret|token|api[ _-]?key|key=|private key|\b(?:pwd|pass|uid|user id|account ?key)\s*=/i,
  /\b(?:sk-|ghp_|github_pat_|AKIA|ASIA|xox[a-z]-|AIza)|\b(?:Bearer|Basic)\s+[A-Za-z0-9+/=._-]{8,}|\bAuthorization\s*:/i,
  /\b[0-9a-f]{24,}\b/i, /[A-Za-z0-9+/]{32,}/,
  /[^\s@]+@[^\s@]+\.[a-z]{2,}/i, /:\/\//,
  // Drive paths, backslashes, relative file paths and %VARIABLES%. Slash commands such as /compact stay allowed.
  // Folder paths of two segments or more (private/releases) are refused too; a single "read/write" pair is allowed.
  /\b[a-z]:[\\/]/i, /\\/, /\.{1,2}\//, /[\w-]+\/[\w./-]*\.\w{1,5}\b/, /%[A-Za-z_]+%/,
  /\b[a-z][\w-]*\/[a-z][\w-]*\/[\w-]/i, /\b(?:private|src|lib|app|test|tests|docs|config|scripts)\/\w/i,
];
function clean(text, field) {
  const value = String(text ?? '').replace(/[|`]/g, ' ').replace(/\s+/g, ' ').trim();
  if (!value) throw refusal('Empty ' + field + '.');
  if (unsafe.some(re => re.test(value))) throw refusal('The ' + field + ' looks like it holds a secret, contact detail, link or path. Rephrase it without them.');
  if (value.length > LIMITS.text) throw refusal('Keep the ' + field + ' to ' + LIMITS.text + ' characters.');
  return value;
}
function refusal(message, code = 3) { const e = Error(message); e.exitCode = code; return e; }

// Names of files and folders in the project, three levels deep, skipping dependencies. Capped for large trees.
function projectNames(root) {
  // Breadth first, so the cap never drops a name nearer the root.
  const names = new Set();
  let level = [root];
  for (let depth = 1; depth <= 3 && level.length && names.size < 5000; depth++) {
    const next = [];
    for (const dir of level) {
      let entries = [];
      try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { continue; }
      for (const entry of entries) {
        if (names.size >= 5000 || entry.name.startsWith('.') || ['node_modules', 'bin', 'obj', 'dist', 'build'].includes(entry.name)) continue;
        names.add(entry.name);
        if (entry.isDirectory()) next.push(path.join(dir, entry.name));
      }
    }
    level = next;
  }
  return [...names];
}
// Global unless the text names this project: its folder name or a distinctive file or folder inside it.
function classify(text, project, extra = '') {
  // Evidence counts too, except the runner's own fixed form, which names the engine (a folder may be called codex).
  const generated = /^Reviewer, (?:codex|claude) run \d{4}-\d{2}-\d{2}$/.test(String(extra));
  const value = String(text ?? '') + (generated ? '' : ' ' + String(extra ?? ''));
  if (!project) return { scope: 'global', reason: 'No project named; checked for paths only.' };
  const root = path.resolve(project);
  const name = path.basename(root);
  const lower = value.toLowerCase();
  if (name.length > 2 && new RegExp('(?:^|[^a-z0-9])' + name.toLowerCase().replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '(?:[^a-z0-9]|$)').test(lower)) {
    return { scope: 'project', reason: 'It names the project ' + name + '.' };
  }
  const entries = projectNames(root).filter(entry => entry.length > 2);
  const all = (value + ' ' + extra).toLowerCase();
  // Only the hosts' own instruction files are generic enough to name in a global note.
  const hit = entries.find(entry => all.includes(entry.toLowerCase()) && /[./_-]|[A-Z]/.test(entry) && !['AGENTS.md', 'CLAUDE.md'].includes(entry));
  if (hit) return { scope: 'project', reason: 'It names ' + hit + ', which is in this project.' };
  return { scope: 'global', reason: 'It names nothing in this project.' };
}

function load() {
  let body;
  try { body = fs.readFileSync(file(), 'utf8'); } catch (error) { if (error.code === 'ENOENT') return { body: HEADER, rows: [] }; throw error; }
  const rows = body.split(/\r?\n/).map(line => line.trim().split('|').map(cell => cell.trim()))
    .filter(cells => cells.length === 8 && /^G-\d+$/.test(cells[1])).map(cells => ({ id: cells[1], state: cells[2], cells }));
  return { body, rows };
}
function save(body, owner) {
  // A writer paused past the stale timeout may have lost its lock; never let it overwrite a newer table.
  if (fs.readFileSync(path.join(home(), 'notes.lock', 'owner'), 'utf8') !== owner) throw refusal('Lost the global notes lock to another writer. Try again.', 1);
  const temp = file() + '.' + process.pid + '-' + Math.random().toString(36).slice(2) + '.tmp';
  fs.writeFileSync(temp, body, { encoding: 'utf8', flag: 'wx' });
  fs.renameSync(temp, file());
}
// One writer at a time across chats and runs. A lock older than a minute is from a crashed writer.
function locked(work) {
  fs.mkdirSync(home(), { recursive: true });
  const lock = path.join(home(), 'notes.lock');
  const owner = process.pid + '-' + Math.random().toString(36).slice(2);
  for (let tries = 0; ; tries++) {
    try { fs.mkdirSync(lock); fs.writeFileSync(path.join(lock, 'owner'), owner); break; } catch (error) {
      if (error.code !== 'EEXIST') throw error;
      try {
        const old = fs.statSync(lock);
        if (!old.isDirectory()) throw refusal('Remove the file named notes.lock in ' + home() + '; it is not a Vibe Loop lock.', 1);
        if (Date.now() - old.mtimeMs > 60000) {
          // Only a lock made here: a folder holding nothing but its owner file.
          if (fs.readdirSync(lock).some(entry => entry !== 'owner')) throw refusal('notes.lock in ' + home() + ' holds unexpected files. Remove it by hand.', 1);
          fs.rmSync(lock, { recursive: true, force: true });
          continue;
        }
      } catch (inner) { if (inner.exitCode) throw inner; continue; }
      if (tries > 100) throw refusal('Global notes are locked by another writer. Try again.', 1);
      Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 50);
    }
  }
  try { return work(owner); } finally {
    try { if (fs.readFileSync(path.join(lock, 'owner'), 'utf8') === owner) fs.rmSync(lock, { recursive: true, force: true }); } catch { /* already reclaimed */ }
  }
}

function propose({ text, applies = 'Planning similar work', evidence = 'Reported during a Vibe Loop run', project }) {
  const observation = clean(text, 'note');
  // Sanitise every field first, so unsafe text is refused (exit 3) before any project routing (exit 2).
  const row = [observation, clean(applies, 'condition'), clean(evidence, 'evidence')];
  const where = classify(row[0] + ' ' + row[1], project, row[2]);
  if (where.scope === 'project') throw refusal('project: ' + where.reason + ' File it in the project\'s .vibe-loop/lessons.md.', 2);
  return locked(owner => {
    const { body, rows } = load();
    const same = rows.find(r => r.cells[4].toLowerCase() === observation.toLowerCase());
    if (same) return same.id;
    if (rows.filter(r => r.state === 'proposed').length >= LIMITS.proposed) throw refusal('Global notes already hold ' + LIMITS.proposed + ' proposals. Approve or remove some first.');
    // IDs are never reused, even after a row is removed, so a late "approve G-005" cannot approve other text.
    const seqPath = path.join(home(), 'notes.seq');
    let last = 0;
    try { last = Number(fs.readFileSync(seqPath, 'utf8')) || 0; } catch { /* first note */ }
    const next = Math.max(last, 0, ...rows.map(r => Number(r.id.slice(2)))) + 1;
    const id = 'G-' + String(next).padStart(3, '0');
    const line = '| ' + [id, 'proposed', row[1], row[0], row[2], 'The tool or host changes'].join(' | ') + ' |\n';
    const updated = (body.endsWith('\n') ? body : body + '\n') + line;
    if (Buffer.byteLength(updated) > LIMITS.bytes) throw refusal('Global notes are full (' + LIMITS.bytes + ' bytes). Remove old rows first.');
    // Counter first: if it cannot be written, nothing is filed and the caller may file elsewhere safely.
    fs.writeFileSync(seqPath, String(next));
    save(updated, owner);
    return id;
  });
}
function approve(id) {
  if (!/^G-\d{3,}$/.test(String(id))) throw refusal('Name a global note such as G-003.', 1);
  return locked(owner => {
    const { body, rows } = load();
    const row = rows.find(r => r.id === id);
    if (!row) throw refusal('No global note ' + id + '.', 1);
    if (row.state === 'approved') return id;
    if (rows.filter(r => r.state === 'approved').length >= LIMITS.approved) throw refusal('Global notes already hold ' + LIMITS.approved + ' approved rows. Remove one first.');
    const pattern = new RegExp('^(\\|\\s*' + id + '\\s*\\|\\s*)proposed(\\s*\\|)', 'm');
    save(body.replace(pattern, '$1approved$2'), owner);
    return id;
  });
}
// What planners read: approved rows only, as table lines.
function read() {
  const { rows } = load();
  return rows.filter(r => r.state === 'approved').map(r => '| ' + r.cells.slice(1, 7).join(' | ') + ' |').join('\n');
}

function main(argv) {
  const [command, ...rest] = argv;
  if (command === 'approve') return approve(rest[0]);
  const options = {};
  for (let i = 0; i < rest.length; i += 2) {
    const key = rest[i];
    if (!['--text', '--applies', '--evidence', '--project'].includes(key) || rest[i + 1] === undefined || key.slice(2) in options) throw refusal('Unknown or repeated option ' + key + '.', 1);
    options[key.slice(2)] = rest[i + 1];
  }
  if (command === 'path') return file();
  if (command === 'read') return read();
  if (command === 'classify') { const c = classify(options.text, options.project); return c.scope + ': ' + c.reason; }
  if (command === 'propose') return propose(options);
  if (command === 'approve') return approve(rest[0]);
  throw refusal('Use path, read, classify --text T [--project P], propose --text T [--applies A] [--evidence E] [--project P], or approve G-nnn.', 1);
}
if (require.main === module) {
  try { const out = main(process.argv.slice(2)); if (out) console.log(out); }
  catch (e) { console.error(e.message); process.exitCode = e.exitCode || 1; }
}
module.exports = { classify, propose, approve, read, file, LIMITS };

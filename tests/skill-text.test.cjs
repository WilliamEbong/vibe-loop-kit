'use strict';
// The installed vibe-loop skill: no unfilled placeholder, none of the sentences removed for
// session-agents (REQUIREMENTS I2, I5), and the session-mode rules a fresh chat depends on.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const kit = path.resolve(__dirname, '..');
const home = fs.mkdtempSync(path.join(os.tmpdir(), 'vibe-skill-test-'));
try {
  execFileSync(process.platform === 'win32' ? 'powershell.exe' : 'pwsh', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(kit, 'install.ps1'), '-UserHome', home], { stdio: 'pipe' });
  for (const host of ['.claude', '.agents']) {
    const text = fs.readFileSync(path.join(home, host, 'skills', 'vibe-loop', 'SKILL.md'), 'utf8');
    assert.doesNotMatch(text, /\{\{\w+\}\}/, `${host}: unfilled placeholder`);
    assert.ok(text.includes(kit.replace(/\\/g, '/') + '/loop.ps1'), `${host}: skill does not name this kit`);
    const removed = [
      /closest supported/i,
      /domain step names as additional executable roles/i,
      /roles are separate processes/i,
      /not as extra agents/i,
      /small has no helpers/i,
      /within the caps/i,
      /say why in teamReason/i,
      /may (shrink|reduce|cut) the team/i,
    ];
    for (const re of removed) assert.doesNotMatch(text, re, `${host}: removed sentence is back: ${re}`);
    const required = [
      'select:mcp__ccd_session__start_session', 'model: "claude-opus-5-5"', 'use_worktree: false',
      'SendMessage', '-Action Next', 'SaveGraph', process.platform === 'win32' ? '-Display none|image|live' : 'always none; do not ask', 'risk:', 'Never fold a requested agent',
      'Background mode:', 'Session mode:', 'existing session', 'Audit',
    ];
    for (const s of required) assert.ok(text.includes(s), `${host}: missing "${s}"`);
  }
  for (const f of ['lead.md', 'custom.md']) assert.ok(fs.statSync(path.join(kit, 'roles', f)).size > 0, `roles/${f} missing`);
  const lead = fs.readFileSync(path.join(kit, 'roles', 'lead.md'), 'utf8').replace(/\r/g, '');
  for (const s of ['model sonnet', 'Review', 'NodeDone', 'same session']) {
    assert.ok(lead.includes(s), `roles/lead.md missing "${s}"`);
  }
  // Backlog 11: what an agent does when the shared Playwright browser is busy or its MCP fails, and what the orchestrator does.
  assert.match(lead, /Playwright[^.]*busy[^.]*\./i, 'roles/lead.md: no rule for a busy shared browser');
  assert.match(lead, /never copy its profile/i, 'roles/lead.md: must forbid copying the browser profile');
  assert.match(lead, /OBSTACLE line at the top of your report/i, 'roles/lead.md: the report must lead with the browser obstacle');
  const skill = fs.readFileSync(path.join(kit, 'commands', 'vibe-loop', 'SKILL.md'), 'utf8').replace(/\r/g, ''); // a Windows checkout may add CR
  assert.match(skill, /shared browser/i, 'SKILL.md: the orchestrator is not told what to do when an agent finds the browser busy');
  // Backlog 4: the log refuses session ids and the kit records them itself, so the skill must not ask to log one.
  assert.doesNotMatch(skill, /opened <node> as/, 'SKILL.md: still asks the orchestrator to log a session id');
  assert.match(skill, /exact file names and counts/, 'SKILL.md: the planner is not told to write exact file names and counts (backlog 10)');
  assert.match(skill, /`propose` that names a `graph`/, 'SKILL.md: the fix revision after the round limit is not described (backlog 7)');
  assert.match(skill, /`worktree: true`/, 'SKILL.md: the planner is not told about a worktree per agent (backlog 12)');
  assert.match(skill, /overlaps, or builds and tests run in parallel that interfere/, 'SKILL.md: no guidance on when to choose a worktree (backlog 12)');
  assert.match(lead, /own git worktree/, 'roles/lead.md: no worktree exception to the commit rule (backlog 12)');
  assert.doesNotMatch(skill, /Never cut helpers, reviews or nodes/, 'SKILL.md: still forbids a smaller team (backlog 17)');
  assert.match(skill, /Smallest team: one builder/, 'SKILL.md: no smallest-team rule (lean D4)');
  // Lean loop D5: the skill and the shared role text stay short.
  // About 1,000 characters of that is the one-change-per-run step (D8 c).
  assert.ok(skill.length <= 11100, `SKILL.md is ${skill.length} characters; keep it near 9,000 (lean D5)`);
  assert.match(skill, /at most one change, only for a problem the records show/, 'SKILL.md: no one-change step (D8 c)');
  assert.match(skill, /lessons\.cjs approve/, 'SKILL.md: approval does not start a trial (D8 d)');
  assert.ok(lead.length <= 2500, `roles/lead.md is ${lead.length} characters (lean D5)`);
  assert.doesNotMatch(skill, /-Action Intent -Revision <approved> -Verdict met/, 'SKILL.md: session mode has no separate intent step (lean D1)');
  assert.match(skill, /`later`/, 'SKILL.md: no Later list (backlog 17)');
  assert.match(skill, /long machine jobs/, 'SKILL.md: planning does not schedule long machine jobs off the critical path (backlog 19)');
  assert.match(lead, /Ready line/, 'roles/lead.md: no Ready line (backlog 19)');
  assert.match(skill, /Read `-Action Measurements` first/, 'SKILL.md: planning does not read Measurements first (backlog 21)');
  assert.match(skill, /State that budget and the last comparable run's time/, 'SKILL.md: the plan does not state its budget (backlog 21)');
  assert.match(skill, /prefer a direct edit/, 'SKILL.md: no direct-edit preference for a few specific changes (backlog 21)');
  console.log('PASS: skill text');
} finally {
  fs.rmSync(home, { recursive: true, force: true });
}

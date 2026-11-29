'use strict';

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { randomBytes } = require('node:crypto');

const directory = process.argv[2];
// Reuse the previous address after a restart so an open tab reconnects by itself.
const addressPath = path.join(directory, 'viewer.json');
let saved = {};
try { saved = JSON.parse(fs.readFileSync(addressPath, 'utf8')) || {}; } catch { /* first start */ }
const prefix = /^\/[a-f0-9]{48}\/$/.test(saved.prefix) ? saved.prefix : '/' + randomBytes(24).toString('hex') + '/';
const assets = new Map([
  ['', ['index.html', 'text/html; charset=utf-8']],
  ['app.js', ['app.js', 'text/javascript; charset=utf-8']],
  ['style.css', ['style.css', 'text/css; charset=utf-8']],
  ['icon.svg', ['icon.svg', 'image/svg+xml']],
  ['icon.ico', ['icon.ico', 'image/x-icon']],
]);
const eventsPath = path.join(directory, 'events.jsonl');
const donePath = path.join(directory, 'done');
const started = Date.now();
const idleMs = Number(process.env.VIBE_LOOP_VIEWER_IDLE_MS) > 0 ? Number(process.env.VIBE_LOOP_VIEWER_IDLE_MS) : 300000;
let lastVisit = 0; // 0 until a page has really asked for something
let lastNoted = 0;

function readEvents() {
  let input = '';
  try {
    // Serve only the session's own log, never another file reached through a link.
    // Check the open handle as well as the name, so the file read is the file checked.
    const named = fs.lstatSync(eventsPath);
    if (!named.isFile()) throw Error('The event log must be an ordinary file.');
    const fd = fs.openSync(eventsPath, 'r');
    try {
      const entry = fs.fstatSync(fd);
      if (!entry.isFile() || entry.nlink !== 1 || entry.ino !== named.ino || entry.dev !== named.dev) throw Error('The event log must be an ordinary file.');
      input = fs.readFileSync(fd, 'utf8');
    } finally { fs.closeSync(fd); }
  }
  catch (error) { if (error.code !== 'ENOENT') throw error; }
  // The worker appends whole lines. A poll may race the write of the final line.
  const lines = input.replace(/^\uFEFF/, '').split(/\r?\n/);
  lines.pop();
  // Skip a line that is not JSON rather than hiding every event from the viewer.
  const events = lines.filter(Boolean).flatMap(line => { try { const event = JSON.parse(line); return event && typeof event === 'object' && !Array.isArray(event) ? [event] : []; } catch { return []; } });
  // Only the current run counts: an end recorded before the latest approval belongs to an earlier revision.
  const approvedAt = events.map(event => event.kind).lastIndexOf('approved');
  const ended = () => events.slice(approvedAt + 1).some(event => event.kind === 'end');
  if (fs.existsSync(donePath) && !ended()) {
    events.push({ kind: 'end', status: 'STOP', text: 'Runner exited before recording its final status.' });
  }
  // Contract A20: while the current run has no end, the runner's heartbeat is served as one synthetic event (never logged).
  if (!ended()) {
    try {
      const beat = JSON.parse(fs.readFileSync(path.join(directory, 'heartbeat.json'), 'utf8').replace(/^\uFEFF/, '').trim());
      const last = Date.parse(beat.lastActivityUtc || beat.utc);
      if (beat && typeof beat === 'object' && Number.isFinite(last)) {
        events.push({ kind: 'heartbeat', utc: String(beat.utc || ''), agent: String(beat.agent || ''), lastActivityUtc: new Date(last).toISOString(),
          ageSeconds: Math.max(0, Math.round((Date.now() - last) / 1000)), beatAgeSeconds: Math.max(0, Math.round((Date.now() - (Date.parse(beat.utc) || last)) / 1000)) });
      }
    } catch { /* no heartbeat yet, or a write in progress */ }
  }
  return events;
}

// Write through a new file and rename, so a link planted at the name is replaced, never written through.
const publish = (target, text) => {
  const temp = target + '.' + process.pid + '-' + randomBytes(4).toString('hex') + '.tmp';
  fs.writeFileSync(temp, text, { flag: 'wx' });
  try { fs.renameSync(temp, target); } catch (error) { try { fs.unlinkSync(temp); } catch { /* already gone */ } throw error; }
};

// Window and taskbar title: "Vibe Loop · <project folder name>", from the session's own manifest.
// Exit outright: an open page keeps its connection alive, so server.close() alone would wait for ever.
function stop() {
  server.close();
  if (server.closeAllConnections) server.closeAllConnections();
  process.exit(0);
}

function titled(html) {
  let project = '', demo = false;
  try {
    const session = JSON.parse(fs.readFileSync(path.join(directory, 'session.json'), 'utf8').trim());
    project = path.basename(String(session.project || ''));
    demo = session.demo === true;
  } catch { return html; }
  if (demo) project = 'Demo replay, no AI running';
  if (!project) return html;
  const safe = project.replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  return Buffer.from(html.toString('utf8').replace(/<title>[^<]*<\/title>/, () => '<title>Vibe Loop · ' + safe + '</title>'), 'utf8');
}

const server = http.createServer((req, res) => {
  const address = server.address();
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  // Lets start.ps1 tell this viewer from another local service that later took the same port.
  res.setHeader('X-Vibe-Loop', 'viewer');
  res.setHeader('Content-Security-Policy', "default-src 'self'; connect-src 'self'; img-src 'self' data:; object-src 'none'; frame-ancestors 'none'; base-uri 'none'");
  if (req.method !== 'GET' || req.headers.host !== '127.0.0.1:' + address.port || !req.url.startsWith(prefix)) {
    res.writeHead(404).end();
    return;
  }
  const name = req.url.slice(prefix.length);
  try {
    if (name === 'events') {
      const probe = req.headers['x-vibe-loop-probe'] === '1';
      // Note open pages for the demo: it stops once no window has asked for events for a while.
      if (!probe && Date.now() - lastNoted > 2000) { lastNoted = Date.now(); try { publish(path.join(directory, 'visited'), String(lastNoted)); } catch { /* session folder removed */ } }
      if (!probe) lastVisit = Date.now();
      const body = JSON.stringify(readEvents());
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' }).end(body);
      return;
    }
    if (assets.has(name)) {
      const [filename, type] = assets.get(name);
      let data = fs.readFileSync(path.join(__dirname, filename));
      if (name === '') data = titled(data);
      lastVisit = Date.now();
      res.writeHead(200, { 'Content-Type': type }).end(data);
      return;
    }
    res.writeHead(404).end();
  } catch {
    if (!res.headersSent) res.writeHead(503);
    res.end();
  }
});

function listen(port) {
  server.once('error', error => {
    if (port) listen(0); // saved port taken or reserved: take any free port
    else throw error;
  });
  server.listen(port, '127.0.0.1');
}
listen(Number.isInteger(saved.port) && saved.port > 0 && saved.port < 65536 ? saved.port : 0);
server.on('listening', () => {
  const url = 'http://127.0.0.1:' + server.address().port + prefix;
  // Write through a new file and rename, so a link planted at either name is replaced, never written through.
  publish(addressPath, JSON.stringify({ port: server.address().port, prefix }));
  const readyPath = path.join(directory, 'ready');
  publish(readyPath, url);
  process.on('exit', () => {
    try { if (fs.readFileSync(readyPath, 'utf8') === url) fs.unlinkSync(readyPath); }
    catch { /* session owner may already have removed the directory */ }
  });
  setInterval(() => {
    if (!fs.existsSync(directory) || fs.existsSync(path.join(directory, 'cancel'))) { stop(); return; }
    const workerMarker = path.join(directory, 'running');
    if (!fs.existsSync(donePath) && fs.existsSync(workerMarker)) {
      const owner = Number(fs.readFileSync(workerMarker, 'utf8'));
      if (Number.isSafeInteger(owner) && owner > 0) {
        try { process.kill(owner, 0); }
        catch (error) { if (error.code === 'ESRCH') fs.writeFileSync(donePath, 'interrupted'); }
      }
    }
    // Lifetime. While a run is in progress the viewer stays. Otherwise it exits once no page has asked for anything
    // for 5 minutes (counted from its start if no page ever came), however it was started: an open window polls
    // every second, so this only ends viewers nobody is looking at. Status or the next step restarts it on the same
    // address. Tests shorten the window with VIBE_LOOP_VIEWER_IDLE_MS.
    const now = Date.now();
    const active = fs.existsSync(workerMarker) && !fs.existsSync(donePath);
    if (!active && now - Math.max(started, lastVisit) > idleMs) stop();
  }, 3000).unref();
});

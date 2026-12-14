// scripts/runner.js: the console's hand on the Mac (make runner-start; make up
// starts it). The tier runs stay where they always ran: Ansible on the Mac,
// with Sam's hand from .secrets/hands (D17). The console asks this runner to
// start one of four make targets, and nothing else:
//   - loopback only; every route but /healthz needs the bearer token from
//     .build/run/runner/runner.token (new on every start, 0600, gone on stop);
//   - a request with an Origin header is refused (browsers never call it), and
//     the Host header must name this runner (DNS rebinding);
//   - the target comes from the fixed list below, never from the request;
//   - one run at a time; a run that outlives the quorum wait is stopped;
//   - every run uses the requester's hand (.secrets/hands/<requester>). If it
//     would not outlast a held tier, the runner answers 428 and runs nothing:
//     the console signs the requester in through Keycloak in the same browser
//     tab and posts the fresh Vault token, which the runner writes as the hand
//     (0600) before it starts. The CLI's browser login (a localhost:8250 page
//     that does not lead back to the console) is never started from here.
// Output stays in memory (the last lines, for the console to show); the log
// file holds events only.
import { createServer } from 'node:http';
import { spawn as nodeSpawn, execFile } from 'node:child_process';
import { randomBytes, timingSafeEqual } from 'node:crypto';
import { mkdirSync, chmodSync, writeFileSync, rmSync, renameSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const ACTIONS = ['tier1', 'tier2', 'tier3', 'refusals'];
const KEEP = 20;

// make's own flags (the runner is started from make up) must not reach the run.
const MAKE_VARS = new Set(['MAKEFLAGS', 'MAKELEVEL', 'MFLAGS', 'MAKEOVERRIDES', 'MAKE_TERMOUT', 'MAKE_TERMERR']);
export const childEnv = (env) => Object.fromEntries(Object.entries(env).filter(([k]) => !MAKE_VARS.has(k)));

// A Vault service or batch token, nothing else, is written as a hand.
export const HAND_RE = /^hv[sb]\.[A-Za-z0-9_-]{20,}$/;

// The hand outlives a held tier's wait: scripts/login.sh --check, which never logs in.
const checkHandWith = (root, requester) => () =>
  new Promise((ok) => execFile(join(root, 'scripts/login.sh'), ['--check', requester], { cwd: root, timeout: 15_000 }, (err) => ok(!err)));

// The hand file, written whole or not at all.
const writeHandWith = (root, requester) => (token) => {
  const dir = join(root, '.secrets/hands');
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  const tmp = join(dir, `.${requester}.${process.pid}`);
  writeFileSync(tmp, token, { mode: 0o600 });
  renameSync(tmp, join(dir, requester));
};

const log = (event, fields = {}) => console.log(JSON.stringify({ ts: new Date().toISOString(), event, ...fields }));

export function createRunner({ root, token, timeoutMs, requester = 'sam', spawn = nodeSpawn, kill = process.kill, env = process.env, now = Date.now, checkHand = checkHandWith(root, requester), writeHand = writeHandWith(root, requester) }) {
  const want = Buffer.from(`Bearer ${token}`);
  let seq = 0;
  let current = null;
  let latest = null;

  const view = (op) => op && {
    id: op.id, action: op.action, state: op.state, started_at: new Date(op.startedAt).toISOString(),
    duration_ms: (op.endedAt ?? now()) - op.startedAt, exit_code: op.exitCode, lines: [...op.lines],
  };

  function start(action) {
    if (!ACTIONS.includes(action)) throw Object.assign(new Error('no such action'), { code: 404 });
    if (current) throw Object.assign(new Error('a run is going'), { code: 409 });
    const op = { id: ++seq, action, state: 'running', startedAt: now(), endedAt: null, exitCode: null, lines: [] };
    const push = (line) => {
      op.lines.push(line.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, '').slice(0, 300)); // colour codes are noise
      if (op.lines.length > KEEP) op.lines.shift();
    };
    const child = spawn('make', ['-C', root, action], { cwd: root, shell: false, stdio: ['ignore', 'pipe', 'pipe'], detached: true, env: childEnv(env) });
    current = latest = op;
    log('run_started', { action, op: op.id });
    for (const stream of [child.stdout, child.stderr]) {
      let buf = '';
      stream?.setEncoding?.('utf8');
      stream?.on('data', (d) => {
        buf += d;
        let i;
        while ((i = buf.indexOf('\n')) >= 0) { push(buf.slice(0, i).replace(/\r$/, '')); buf = buf.slice(i + 1); }
      });
      stream?.on('end', () => { if (buf) push(buf); buf = ''; });
    }
    const group = (sig) => { try { kill(-child.pid, sig); } catch { /* already gone */ } };
    let timedOut = false;
    const timer = setTimeout(() => {
      timedOut = true;
      push(`[runner] no exit after ${Math.round(timeoutMs / 1000)} s: stopping make`);
      group('SIGTERM');
      setTimeout(() => group('SIGKILL'), 10_000).unref();
    }, timeoutMs);
    const finish = (code, why) => {
      if (op.endedAt) return;
      clearTimeout(timer);
      if (why) push(`[runner] ${why}`);
      op.endedAt = now();
      op.exitCode = code;
      op.state = timedOut ? 'timed-out' : code === 0 ? 'succeeded' : 'failed';
      current = null;
      log('run_ended', { action, op: op.id, state: op.state, exit_code: code, duration_ms: op.endedAt - op.startedAt });
    };
    child.on('error', (e) => finish(null, `could not start make (${e.code ?? 'error'})`));
    child.on('close', (code, signal) => finish(code, signal ? `make ended by ${signal}` : null));
    op.kill = group;
    return view(op);
  }

  const send = (res, code, obj) => {
    res.writeHead(code, { 'content-type': 'application/json', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff' });
    res.end(JSON.stringify(obj));
  };
  const authorized = (req) => {
    const got = Buffer.from(req.headers.authorization ?? '');
    return got.length === want.length && timingSafeEqual(got, want);
  };
  const hostOk = (host) => {
    const p = server.address()?.port;
    return [`127.0.0.1:${p}`, `localhost:${p}`, `host.containers.internal:${p}`].includes(host ?? '');
  };

  const readBody = (req) =>
    new Promise((ok, bad) => {
      let size = 0;
      const chunks = [];
      req.on('data', (c) => {
        size += c.length;
        if (size > 4096) return bad(new Error('too large'));
        chunks.push(c);
      });
      req.on('end', () => ok(Buffer.concat(chunks).toString('utf8')));
      req.on('error', bad);
    });

  async function ask(req, res, action) {
    if (!ACTIONS.includes(action)) return send(res, 404, { error: 'no such action' });
    if (current) return send(res, 409, { error: 'a run is going', run: view(current) });
    let hand = null;
    try {
      const raw = await readBody(req);
      hand = raw.trim() ? JSON.parse(raw).hand ?? null : null;
    } catch {
      return send(res, 400, { error: 'send JSON, at most 4 KiB' });
    }
    if (hand !== null) {
      if (typeof hand !== 'string' || !HAND_RE.test(hand)) return send(res, 400, { error: 'that is not a Vault token' });
      writeHand(hand);
      log('hand_written', { requester });
    } else if (!(await checkHand())) {
      return send(res, 428, { error: `${requester} holds no hand that outlasts a held tier: sign in first`, needs_hand: true });
    }
    try {
      return send(res, 202, { run: start(action) });
    } catch (e) {
      return send(res, e.code === 409 ? 409 : 404, { error: e.message, run: view(current) });
    }
  }

  const server = createServer((req, res) => {
    const path = new URL(req.url, 'http://runner').pathname;
    if (!hostOk(req.headers.host)) return send(res, 400, { error: 'unexpected Host header' });
    if (req.headers.origin !== undefined) return send(res, 403, { error: 'browsers do not call the runner' });
    if (req.method === 'GET' && path === '/healthz') return send(res, 200, { ok: true });
    if (!authorized(req)) return send(res, 401, { error: 'missing or wrong token' });
    if (req.method === 'GET' && path === '/run') return send(res, 200, { run: view(current ?? latest) });
    const m = /^\/run\/([a-z0-9]+)$/.exec(path);
    if (req.method === 'POST' && m) {
      return void ask(req, res, m[1]).catch((e) => {
        log('ask_failed', { message: String(e.message).slice(0, 200) });
        if (!res.headersSent) send(res, 500, { error: 'the runner hit an error; see its log' });
      });
    }
    return send(res, 404, { error: 'no such route' });
  });

  return { server, start, current: () => view(current), stop: () => current?.kill('SIGTERM') };
}

function main() {
  const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
  const port = Number(process.env.VHS_PORT_RUNNER ?? 14304);
  // The quorum wait, plus room for a browser login and the change itself.
  const timeoutMs = (Number(process.env.VHS_QUORUM_TTL ?? 600) + 600) * 1000;
  const dir = join(root, '.build/run/runner'); // its own dir: vhs-ui mounts it, so a new file on restart is seen
  const tokenFile = join(dir, 'runner.token');
  const token = randomBytes(32).toString('base64url');
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  chmodSync(dir, 0o700);
  writeFileSync(tokenFile, token, { mode: 0o600 });
  chmodSync(tokenFile, 0o600);

  const requester = JSON.parse(readFileSync(join(root, 'config/story.json'), 'utf8')).requester;
  const r = createRunner({ root, token, timeoutMs, requester });
  r.server.listen(port, '127.0.0.1', () => log('runner_started', { port }));
  const stop = (sig) => {
    log('runner_stopping', { signal: sig });
    r.server.close();
    r.stop();
    rmSync(tokenFile, { force: true });
    process.exit(0);
  };
  process.on('SIGTERM', () => stop('SIGTERM'));
  process.on('SIGINT', () => stop('SIGINT'));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main();

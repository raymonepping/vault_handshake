import { test } from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { PassThrough } from 'node:stream';
import { request } from 'node:http';
import { createRunner, childEnv } from './runner.js';

// A fake make: records what was spawned; the test ends it.
function fakeSpawn() {
  const calls = [];
  const spawn = (cmd, args, opts) => {
    const child = Object.assign(new EventEmitter(), { pid: 4242, stdout: new PassThrough(), stderr: new PassThrough() });
    calls.push({ cmd, args, opts, child });
    return child;
  };
  return { spawn, calls };
}

async function withRunner(fn, { handOk = true } = {}) {
  const fake = fakeSpawn();
  const hands = [];
  const r = createRunner({
    root: '/lab', token: 'right', timeoutMs: 60_000, spawn: fake.spawn, kill: () => {}, env: { PATH: '/bin', MAKEFLAGS: 'w', HANDS: 'browser' },
    checkHand: async () => handOk, writeHand: (t) => hands.push(t),
  });
  await new Promise((ok) => r.server.listen(0, '127.0.0.1', ok));
  const port = r.server.address().port;
  const call = (method, path, headers = {}, body) =>
    new Promise((ok, bad) => {
      const req = request({ host: '127.0.0.1', port, method, path, headers: { host: `127.0.0.1:${port}`, ...(body ? { 'content-type': 'application/json' } : {}), ...headers } }, (res) => {
        let b = '';
        res.on('data', (d) => (b += d));
        res.on('end', () => ok({ status: res.statusCode, body: JSON.parse(b) }));
      });
      req.on('error', bad);
      req.end(body);
    });
  try {
    await fn({ call, fake, hands, auth: { authorization: 'Bearer right' } });
  } finally {
    r.server.close();
  }
}

test('health is open, everything else needs the token', () =>
  withRunner(async ({ call }) => {
    assert.equal((await call('GET', '/healthz')).status, 200);
    assert.equal((await call('GET', '/run')).status, 401);
    assert.equal((await call('POST', '/run/tier1', { authorization: 'Bearer wrong' })).status, 401);
  }));

test('a browser (Origin) and a foreign Host are refused even with the token', () =>
  withRunner(async ({ call, auth, fake }) => {
    assert.equal((await call('POST', '/run/tier1', { ...auth, origin: 'https://localhost:14301' })).status, 403);
    assert.equal((await call('POST', '/run/tier1', { ...auth, host: 'evil.example:80' })).status, 400);
    assert.equal(fake.calls.length, 0);
  }));

test('only the four targets run, as make -C <root> <target>, one at a time', () =>
  withRunner(async ({ call, auth, fake }) => {
    assert.equal((await call('POST', '/run/stage-reset', auth)).status, 404);
    assert.equal((await call('POST', '/run/tier3', auth)).status, 202);
    assert.deepEqual([fake.calls[0].cmd, fake.calls[0].args], ['make', ['-C', '/lab', 'tier3']]);
    assert.equal(fake.calls[0].opts.shell, false);
    assert.equal(fake.calls[0].opts.env.MAKEFLAGS, undefined);
    assert.equal(fake.calls[0].opts.env.HANDS, 'browser');
    assert.equal((await call('POST', '/run/tier1', auth)).status, 409);
    const child = fake.calls[0].child;
    child.stdout.write('login: sam\'s hand still works\n');
    await new Promise((ok) => setImmediate(ok));
    child.emit('close', 0, null);
    const { body } = await call('GET', '/run', auth);
    assert.equal(body.run.state, 'succeeded');
    assert.deepEqual(body.run.lines, ["login: sam's hand still works"]);
    assert.equal((await call('POST', '/run/tier1', auth)).status, 202);
  }));

test('make flags never reach the run', () => {
  assert.deepEqual(childEnv({ MAKELEVEL: '1', MFLAGS: '-w', HOME: '/h' }), { HOME: '/h' });
});

test('no hand that lasts: 428, and make never starts (no CLI browser login)', () =>
  withRunner(async ({ call, auth, fake }) => {
    const r = await call('POST', '/run/tier2', auth);
    assert.equal(r.status, 428);
    assert.equal(r.body.needs_hand, true);
    assert.equal(fake.calls.length, 0);
  }, { handOk: false }));

test('a fresh token from the console is written as the hand, then the run starts', () =>
  withRunner(async ({ call, auth, fake, hands }) => {
    // Synthetic, shaped like a Vault service token.
    const fresh = 'hvs.' + 'x'.repeat(24);
    assert.equal((await call('POST', '/run/tier2', auth, JSON.stringify({ hand: 'not-a-token' }))).status, 400);
    assert.equal(hands.length, 0);
    assert.equal((await call('POST', '/run/tier2', auth, JSON.stringify({ hand: fresh }))).status, 202);
    assert.deepEqual(hands, [fresh]);
    assert.deepEqual(fake.calls[0].args, ['-C', '/lab', 'tier2']);
  }, { handOk: false }));

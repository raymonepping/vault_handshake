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

async function withRunner(fn) {
  const fake = fakeSpawn();
  const r = createRunner({ root: '/lab', token: 'right', timeoutMs: 60_000, spawn: fake.spawn, kill: () => {}, env: { PATH: '/bin', MAKEFLAGS: 'w', HANDS: 'browser' } });
  await new Promise((ok) => r.server.listen(0, '127.0.0.1', ok));
  const port = r.server.address().port;
  const call = (method, path, headers = {}) =>
    new Promise((ok, bad) => {
      const req = request({ host: '127.0.0.1', port, method, path, headers: { host: `127.0.0.1:${port}`, ...headers } }, (res) => {
        let b = '';
        res.on('data', (d) => (b += d));
        res.on('end', () => ok({ status: res.statusCode, body: JSON.parse(b) }));
      });
      req.on('error', bad);
      req.end();
    });
  try {
    await fn({ call, fake, auth: { authorization: 'Bearer right' } });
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

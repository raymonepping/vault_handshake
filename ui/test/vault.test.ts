import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { vaultClient } from '../server/lib/vault.ts';
import { Sessions } from '../server/lib/sessions.ts';

const listen = (s: Server) => new Promise<number>((r) => s.listen(0, '127.0.0.1', () => r((s.address() as AddressInfo).port)));

test('the client moves on to the next node when one does not answer, and passes token and namespace', async () => {
  const dead = createServer();
  const deadPort = await listen(dead);
  await new Promise((r) => dead.close(r)); // nothing listens there any more
  const seen: Record<string, string | undefined> = {};
  const live = createServer((req, res) => {
    seen.token = req.headers['x-vault-token'] as string;
    seen.ns = req.headers['x-vault-namespace'] as string;
    res.writeHead(403, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ errors: ['1 error occurred:\n\t* permission denied\n\n'] }));
  });
  const livePort = await listen(live);
  try {
    const v = vaultClient([`http://127.0.0.1:${deadPort}`, `http://127.0.0.1:${livePort}`], 'handshake', 2000);
    const a = await v.call('tok-1', 'GET', 'sys/health');
    assert.equal(a.status, 403);
    assert.equal(a.said, '1 error occurred: * permission denied');
    assert.deepEqual(seen, { token: 'tok-1', ns: 'handshake' });
  } finally {
    live.close();
  }
});

test('no node answering is an error, not a hang', async () => {
  const dead = createServer();
  const port = await listen(dead);
  await new Promise((r) => dead.close(r));
  const v = vaultClient([`http://127.0.0.1:${port}`], 'handshake', 500);
  await assert.rejects(v.call('t', 'GET', 'sys/health'), /no node answered/);
});

test('creating a session sweeps the abandoned ones', async () => {
  const s = new Sessions(30, 1000);
  const old = s.create({ person: 'sam', name: 'Sam', groups: [] });
  await new Promise((r) => setTimeout(r, 50));
  s.create({ person: 'alice', name: 'Alice', groups: [] });
  assert.equal((s as unknown as { rows: Map<string, unknown> }).rows.has(old.id), false);
});

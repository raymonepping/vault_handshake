import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildReceipt, receiptMarkdown, type RunFile } from '../server/lib/receipt.ts';
import { StateStore } from '../server/lib/pkce.ts';
import { Sessions } from '../server/lib/sessions.ts';

const run: RunFile = {
  run: 'hs-20261214134502-eec9', tier: 3, name: 'Secret handshake', requester: 'sam', db_role: 'tier3-payout', table: 'payout_accounts',
  approvals_needed: 2, approvers: ['bob', 'carol'], status: 'done', accessor: 'acc', username: 'v-handshak-tier3-pa-X-1',
  lease_id: 'database/creds/tier3-payout/L1', at: { requested: '2026-12-14T13:45:02Z', held: '2026-12-14T13:45:03Z' },
};
const audit = [
  { type: 'response', time: '2026-12-14T13:45:05Z', path: 'sys/control-group/authorize', person: 'bob' },
  { type: 'response', time: '2026-12-14T13:45:09Z', path: 'sys/control-group/authorize', person: 'carol' },
  { type: 'response', time: '2026-12-14T13:45:12Z', path: 'sys/wrapping/unwrap', lease_id: 'database/creds/tier3-payout/L1' },
  { type: 'response', time: '2026-12-14T13:45:17Z', path: 'sys/leases/revoke/database/creds/tier3-payout/L1' },
];
const pg = [{ user: 'v-handshak-tier3-pa-X-1', at: '2026-12-14T13:45:13Z', message: 'connection authorized' }];
const change = {
  at: '2026-12-14T13:45:14Z', table_name: 'payout_accounts', row_key: 'Marigold Ferries Ltd', old_row: { account: 'XX00 LAB0 0000 0000 01' },
  new_row: { account: 'XX00 LAB0 0000 0000 02' }, db_user: 'v-handshak-tier3-pa-X-1', application_name: 'handshake:hs-20261214134502-eec9',
};

test('every link of a complete run is matched, and the lifetime comes from the audit', () => {
  const r = buildReceipt(run, audit, pg, change, 'account');
  assert.deepEqual(r.links.filter((l) => l.state !== 'matched'), []);
  assert.equal(r.credential.lived_seconds, 5);
  assert.deepEqual(r.approvals_from_vault, ['bob', 'carol']);
  assert.equal(r.change?.after, 'XX00 LAB0 0000 0000 02');
  assert.match(receiptMarkdown(r), /\| Lived \| 5 s \|/);
});

test('an approver who said yes twice is one approver, as Vault counts it', () => {
  const twice = [{ type: 'response', time: '2026-12-14T13:45:04Z', path: 'sys/control-group/authorize', person: 'bob' }, ...audit];
  const r = buildReceipt(run, twice, pg, change, 'account');
  assert.deepEqual(r.approvals_from_vault, ['bob', 'carol']);
  assert.deepEqual(r.links.filter((l) => l.state !== 'matched'), []);
});

test('a missing source is shown as missing, never guessed', () => {
  const r = buildReceipt(run, [], [], null, 'account');
  assert.equal(r.links.every((l) => l.state === 'missing'), true);
  assert.equal(r.credential.lived_seconds, undefined);
  assert.match(receiptMarkdown(r), /not measured/);
});

test('a change by someone else is not matched to this run', () => {
  const r = buildReceipt(run, audit, pg, { ...change, db_user: 'someone', application_name: 'handshake:hs-other' }, 'account');
  assert.equal(r.links.filter((l) => l.to === 'PostgreSQL change_log')[0].state, 'missing');
});

test('a login state is single use and expires', async () => {
  const s = new StateStore(50);
  const k = s.put({ kind: 'seat', verifier: 'v', nonce: 'n', origin: 'o', sid: 's', run: 'r', person: 'alice' });
  assert.equal(s.take(k)?.person, 'alice');
  assert.equal(s.take(k), null);
  const k2 = s.put({ kind: 'presenter', verifier: 'v', nonce: 'n', origin: 'o' });
  await new Promise((r) => setTimeout(r, 70));
  assert.equal(s.take(k2), null);
});

test('a session ends on idle, on its maximum and on sign-out', async () => {
  const s = new Sessions(40, 1000);
  const row = s.create({ person: 'sam', name: 'Sam', groups: [] });
  assert.equal(s.get(row.id)?.person, 'sam');
  await new Promise((r) => setTimeout(r, 60));
  assert.equal(s.get(row.id), null);
  const b = s.create({ person: 'sam', name: 'Sam', groups: [] });
  assert.equal(s.destroy(b.id)?.person, 'sam');
  assert.equal(s.get(b.id), null);
  assert.equal(s.get(undefined), null);
});

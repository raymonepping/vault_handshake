import { test } from 'node:test';
import assert from 'node:assert/strict';
import { evidenceStats } from '../server/lib/stats.ts';
import type { RunFile } from '../server/lib/receipt.ts';
import type { HsEvent } from '../server/lib/events.ts';

const run = (over: Partial<RunFile>): RunFile => ({
  run: 'hs-20261214100000-aaaa', tier: 1, name: 'x', requester: 'sam', db_role: 'r', table: 't', status: 'done', at: { requested: '2026-12-14T10:00:00Z' }, ...over,
});
const runs: RunFile[] = [
  run({ tier: 1, at: { requested: '2026-12-14T10:00:00Z', issued: '2026-12-14T10:00:02Z', revoked: '2026-12-14T10:00:05Z' } }),
  run({ tier: 3, approvers: ['alice', 'bob'], at: { requested: '2026-12-14T10:01:00Z', held: '2026-12-14T10:01:02Z', approved: '2026-12-14T10:01:40Z', issued: '2026-12-14T10:01:41Z', revoked: '2026-12-14T10:01:44Z' } }),
  run({ tier: 2, status: 'expired', at: { requested: '2026-12-14T10:02:00Z', held: '2026-12-14T10:02:01Z', expired: '2026-12-14T10:12:01Z' } }),
  run({ tier: 2, status: 'held', at: { requested: '2026-12-14T10:20:00Z', held: '2026-12-14T10:20:01Z' } }),
];
const ev = (at: string, lane: HsEvent['lane'], kind: HsEvent['kind'], source: HsEvent['source'] = 'vault-audit', title = 't'): HsEvent => ({
  id: `${at}${lane}${kind}${title}`, at, lane, kind, source, actor: 'sam', title_engineer: title, title_executive: title,
});

test('tiles and outcomes come from the run files as recorded', () => {
  const s = evidenceStats(runs, [], []);
  assert.deepEqual(s.tiles, { runs: 4, approvals: 2, issued: 2, given_back: 2, expired: 1, refusals: 0 });
  assert.deepEqual(s.by_tier.find((t) => t.tier === 2), { tier: 2, done: 0, running: 1, expired: 1, failed: 0 });
});

test('timings use only runs that have both timestamps', () => {
  const s = evidenceStats(runs, [], []);
  assert.deepEqual(s.quorum.map((q) => q.seconds), [38]); // the expired and the held run never got a quorum
  assert.deepEqual(s.lifetime.map((l) => l.seconds), [3, 3]);
  assert.deepEqual(s.approvers, [{ person: 'alice', n: 1 }, { person: 'bob', n: 1 }]);
});

test('refusals by layer: the record, plus PostgreSQL refusals from the stream once each', () => {
  const events = [ev('2026-12-14T10:00:03Z', 'postgres', 'refusal', 'postgres-log', 'permission denied'), ev('2026-12-14T10:00:04Z', 'postgres', 'refusal', 'postgres-log', 'permission denied')];
  const s = evidenceStats([], [{ id: 'R3', layer: 'vault-policy' }, { id: 'R7', layer: 'vault-policy' }, { id: 'R5', layer: 'egp' }], events);
  assert.deepEqual(s.layers, [{ layer: 'vault-policy', n: 2 }, { layer: 'egp', n: 1 }, { layer: 'postgres-grant', n: 1 }]);
});

test("Vault's answers per minute count audit events only", () => {
  const events = [
    ev('2026-12-14T10:00:10Z', 'vault', 'machine'),
    ev('2026-12-14T10:00:50Z', 'vault', 'refusal'),
    ev('2026-12-14T10:01:05Z', 'approvers', 'human'),
    ev('2026-12-14T10:01:06Z', 'person', 'human', 'run-file'),
  ];
  const s = evidenceStats([], [], events);
  assert.deepEqual(s.answers.buckets, [
    { start: '2026-12-14T10:00:00.000Z', answered: 1, refused: 1 },
    { start: '2026-12-14T10:01:00.000Z', answered: 1, refused: 0 },
  ]);
});

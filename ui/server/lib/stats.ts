// server/lib/stats.ts: "What happened" on the Stats page, counted from what
// the console already reads: the run files (every tier run since the last
// stage reset), the latest refusals record, and the live event stream
// (Vault's audit log as the collector saw it). Pure: the API hands it the
// inputs, the unit test hands it fixtures. Nothing is estimated: a run without
// a timestamp is left out of the timing charts, not filled in.
import type { RunFile } from './receipt.ts';
import type { HsEvent } from './events.ts';

type Outcome = 'done' | 'running' | 'expired' | 'failed';

// An interception counts as failed: the run did not make its change.
const outcomeOf = (status: string): Outcome => (status === 'done' ? 'done' : status === 'expired' ? 'expired' : ['failed', 'intercepted'].includes(status) ? 'failed' : 'running');
const secs = (from?: string, to?: string) => (from && to ? Math.max(0, Math.round((Date.parse(to) - Date.parse(from)) / 1000)) : null);

export interface Refusal { id: string; layer: string }

export function evidenceStats(runs: RunFile[], refusals: Refusal[], events: HsEvent[], bucketMs = 60_000) {
  const byTier = [1, 2, 3].map((tier) => {
    const row: Record<Outcome, number> & { tier: number } = { tier, done: 0, running: 0, expired: 0, failed: 0 };
    for (const r of runs) if (r.tier === tier) row[outcomeOf(r.status)] += 1;
    return row;
  });

  const quorum = runs
    .filter((r) => r.tier > 1)
    .map((r) => ({ run: r.run, tier: r.tier, at: r.at.requested ?? '', seconds: secs(r.at.held, r.at.approved) }))
    .filter((q) => q.seconds !== null);
  const lifetime = runs
    .map((r) => ({ run: r.run, tier: r.tier, at: r.at.requested ?? '', seconds: secs(r.at.issued, r.at.revoked) }))
    .filter((l) => l.seconds !== null);

  const approvers: Record<string, number> = {};
  for (const r of runs) for (const p of r.approvers ?? []) approvers[p] = (approvers[p] ?? 0) + 1;

  // PostgreSQL's own refusals (R1, R2) arrive in the stream; Vault's in the record.
  const layers: Record<string, number> = {};
  for (const x of refusals) layers[x.layer] = (layers[x.layer] ?? 0) + 1;
  const pgRefused = new Set(events.filter((e) => e.lane === 'postgres' && e.kind === 'refusal').map((e) => e.title_engineer)).size;
  if (pgRefused) layers['postgres-grant'] = (layers['postgres-grant'] ?? 0) + pgRefused;

  // Vault's audited answers per bucket: refused, or answered.
  const buckets = new Map<number, { start: string; answered: number; refused: number }>();
  for (const e of events) {
    if (e.lane !== 'vault' && e.lane !== 'approvers' && e.lane !== 'keycloak') continue;
    if (e.source !== 'vault-audit') continue;
    const t = Math.floor(Date.parse(e.at) / bucketMs) * bucketMs;
    const b = buckets.get(t) ?? { start: new Date(t).toISOString(), answered: 0, refused: 0 };
    if (e.kind === 'refusal') b.refused += 1;
    else b.answered += 1;
    buckets.set(t, b);
  }

  return {
    tiles: {
      runs: runs.length,
      approvals: Object.values(approvers).reduce((a, n) => a + n, 0),
      issued: runs.filter((r) => r.at.issued).length,
      given_back: runs.filter((r) => r.status === 'done').length,
      expired: runs.filter((r) => r.status === 'expired').length,
      refusals: Object.values(layers).reduce((a, n) => a + n, 0),
    },
    by_tier: byTier,
    quorum,
    lifetime,
    approvers: Object.entries(approvers).map(([person, n]) => ({ person, n })).sort((a, b) => b.n - a.n),
    layers: Object.entries(layers).map(([layer, n]) => ({ layer, n })).sort((a, b) => b.n - a.n),
    answers: { bucket_ms: bucketMs, buckets: [...buckets.entries()].sort(([a], [b]) => a - b).map(([, b]) => b) },
  };
}

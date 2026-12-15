// server/utils/receipts.ts: build a run's receipt from its three sources.
import { buildReceipt } from '../lib/receipt.ts';

// A finished run's receipt is built once (it reads whole log files) and kept.
const finished = new Map<string, ReturnType<typeof buildReceipt>>();

export async function receiptOf(id: string) {
  const hit = finished.get(id);
  if (hit) return hit;
  const run = readRun(id);
  if (!run) throw createError({ statusCode: 404, statusMessage: 'no such run' });
  const column = getStory().tiers.find((t) => t.tier === run.tier)?.column ?? '';
  const change = await changeFor(run.run).catch(() => null);
  const r = buildReceipt(run, auditFor(run.lease_id), pgFor(run.username), change, column);
  // Only a complete receipt is kept: a link still missing may arrive later.
  if (['done', 'failed', 'intercepted'].includes(run.status) && r.links.every((l) => l.state === 'matched')) finished.set(id, r);
  return r;
}

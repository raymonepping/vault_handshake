// server/utils/receipts.ts: build a run's receipt from its three sources.
import { buildReceipt } from '../lib/receipt.ts';

export async function receiptOf(id: string) {
  const run = readRun(id);
  if (!run) throw createError({ statusCode: 404, statusMessage: 'no such run' });
  const column = getStory().tiers.find((t) => t.tier === run.tier)?.column ?? '';
  const change = await changeFor(run.run).catch(() => null);
  return buildReceipt(run, auditFor(run.lease_id), pgFor(run.username), change, column);
}

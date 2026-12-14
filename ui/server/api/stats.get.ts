// GET /api/stats: the Stats page. Two sources, kept apart: what happened (the
// run files, the refusals record, the event stream) and how Vault is doing
// (its own telemetry on every node, sampled by plugins/metrics.ts).
import { evidenceStats } from '../lib/stats.ts';
import { sampler, SAMPLE_EVERY_S, WINDOW_S } from '../plugins/metrics.ts';
import { live } from '../plugins/collector.ts';

export default defineEventHandler((event) => {
  requireSession(event);
  const files = listRunFiles();
  const runs = files.filter((f) => f.name.startsWith('hs-')).map((f) => readRun(f.name.replace(/\.json$/, ''))).filter((r) => r !== null);
  const rf = files.filter((f) => f.name.startsWith('rf-')).at(-1);
  const refusals = rf ? (readRefusals(rf.name)?.refusals ?? []) : [];
  const events = hub.recent();
  return {
    evidence: evidenceStats(runs, refusals, events),
    events_seen: events.length,
    since: live.started,
    vault: { series: sampler.series(), status: sampler.status(), usage: sampler.usage(), sampled_every_s: SAMPLE_EVERY_S, window_s: WINDOW_S },
  };
});

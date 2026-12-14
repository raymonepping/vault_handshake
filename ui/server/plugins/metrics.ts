// server/plugins/metrics.ts: samples Vault's own telemetry for the Stats page.
// Every node (vault-1..3 and the seal Vault) answers /v1/sys/metrics without
// a token (listener telemetry, unauthenticated_metrics_access); read every 5 s,
// one summary per 10 s interval, 15 minutes in memory.
import { createSampler } from '../lib/metrics.ts';

export const SAMPLE_EVERY_S = 5;
export const WINDOW_S = 900;

async function fetchMetrics(addr: string) {
  const ac = new AbortController();
  const timer = setTimeout(() => ac.abort(), 4000); // referenced: AbortSignal.timeout can fail to fire
  try {
    const r = await fetch(`${addr}/v1/sys/metrics`, { signal: ac.signal });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    return await r.json();
  } finally {
    clearTimeout(timer);
  }
}

const g = globalThis as unknown as { __hsMetrics?: ReturnType<typeof createSampler> };
const nodes = [...cfg.vaultNodes.map((addr) => ({ name: new URL(addr).hostname, addr })), { name: 'vault-s', addr: 'https://vault-s:8200' }];
g.__hsMetrics ??= createSampler({ nodes, fetchMetrics, keepMs: WINDOW_S * 1000 });
export const sampler = g.__hsMetrics;

export default defineNitroPlugin(() => {
  sampler.poll();
  setInterval(() => sampler.poll(), SAMPLE_EVERY_S * 1000).unref();
});

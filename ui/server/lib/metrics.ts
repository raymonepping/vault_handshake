// server/lib/metrics.ts: Vault's own telemetry for the Stats page (ported
// from vault_identity's api/lib/metrics.js, prompt 11 there).
// Every node answers GET /v1/sys/metrics without a token (listener
// telemetry, unauthenticated_metrics_access): the in-memory sink's current
// 10 s interval as JSON. The sampler reads every node every few seconds and
// keeps one summary per interval (the newest read of an interval replaces
// the earlier, partial one) for a fixed window. Names measured on 2.2.2.

const iso = (ts: unknown) => new Date(String(ts).replace(' +0000 UTC', 'Z').replace(' ', 'T')).toISOString();
const sum = (xs: any[]) => xs.reduce((a, x) => a + (x.Count || 0), 0);
const named = (list: any[] | undefined, name: string): any[] => (list || []).filter((x) => x.Name === name);
const gauge = (m: any, name: string) => named(m.Gauges, name)[0]?.Value ?? null;

// summarize(json) -> one interval of one node, only what the page draws.
export function summarize(m: any) {
  const req = named(m.Samples, 'vault.core.handle_request');
  const reqCount = sum(req);
  const tally = (list: any[], name: string, label: string) => {
    const out: Record<string, number> = {};
    for (const x of named(list, name)) {
      const k = x.Labels?.[label] ?? 'unknown';
      out[k] = (out[k] || 0) + (x.Count || 0);
    }
    return out;
  };
  return {
    interval: iso(m.Timestamp),
    requests: { count: reqCount, mean_ms: reqCount ? req.reduce((a, x) => a + (x.Sum || 0), 0) / reqCount : null },
    logins: sum(named(m.Samples, 'vault.core.handle_login_request')),
    status: tally(m.Counters, 'vault.core.response_status_code', 'code'),
    raft: { commit_ms: named(m.Samples, 'vault.raft.commitTime')[0]?.Mean ?? null, applies: sum(named(m.Counters, 'vault.raft.apply')) },
    audit_ms: named(m.Samples, 'vault.audit.log_request')[0]?.Mean ?? null,
    tokens_created: tally(m.Counters, 'vault.token.creation', 'auth_method'),
    gauges: {
      active: gauge(m, 'vault.core.active') === 1,
      in_flight: gauge(m, 'vault.core.in_flight_requests'),
      leases: gauge(m, 'vault.expire.num_leases'),
      goroutines: gauge(m, 'vault.runtime.num_goroutines'),
      alloc_bytes: gauge(m, 'vault.runtime.alloc_bytes'),
      autopilot_healthy: gauge(m, 'vault.autopilot.healthy') === null ? null : gauge(m, 'vault.autopilot.healthy') === 1,
      failure_tolerance: gauge(m, 'vault.autopilot.failure_tolerance'),
      // The usage gauges (usage_gauge_period) exist on the active node only.
      tokens_by_policy: named(m.Gauges, 'vault.token.count.by_policy').map((g) => ({ namespace: g.Labels?.namespace, policy: g.Labels?.policy, n: g.Value })),
      entities: named(m.Gauges, 'vault.identity.entity.count').map((g) => ({ namespace: g.Labels?.namespace, n: g.Value })),
    },
  };
}

// createSampler({ nodes: [{ name, addr }], fetchMetrics(addr), keepMs })
export type Summary = ReturnType<typeof summarize>;
type NodeRef = { name: string; addr: string };

export function createSampler({ nodes, fetchMetrics, keepMs = 15 * 60_000 }: { nodes: NodeRef[]; fetchMetrics: (addr: string) => Promise<any>; keepMs?: number }) {
  const series: Record<string, Summary[]> = Object.fromEntries(nodes.map((n) => [n.name, []]));
  const status: Record<string, { reachable: boolean | null; at: string | null; error: string | null }> = Object.fromEntries(nodes.map((n) => [n.name, { reachable: null, at: null, error: null }]));
  // Vault emits the usage gauges once a minute, so they sit in one interval
  // only: keep the last ones each node emitted, with that interval.
  const usage: Record<string, { interval: string; tokens_by_policy: Summary['gauges']['tokens_by_policy']; entities: Summary['gauges']['entities'] } | null> = Object.fromEntries(nodes.map((n) => [n.name, null]));
  async function poll() {
    await Promise.all(nodes.map(async (n) => {
      const at = new Date().toISOString();
      try {
        const s = summarize(await fetchMetrics(n.addr));
        const list = series[n.name]!;
        if (list.at(-1)?.interval === s.interval) list[list.length - 1] = s;
        else list.push(s);
        const cutoff = Date.parse(s.interval) - keepMs;
        while (list.length && Date.parse(list[0].interval) <= cutoff) list.shift();
        // The two families can land in different intervals: an interval with
        // only one of them must not empty the other.
        const prev = usage[n.name];
        const { tokens_by_policy: tp, entities: en } = s.gauges;
        if (tp.length || en.length)
          usage[n.name] = { interval: s.interval, tokens_by_policy: tp.length ? tp : (prev?.tokens_by_policy ?? []), entities: en.length ? en : (prev?.entities ?? []) };
        status[n.name] = { reachable: true, at, error: null };
      } catch (e) {
        status[n.name] = { reachable: false, at, error: (e as Error).message };
      }
    }));
  }
  return { poll, series: () => series, status: () => status, usage: () => usage };
}

<!-- Stats: what happened (the run files, the refusals record, the event
     stream) and how Vault is doing (its own telemetry on every node, one
     summary per 10 s interval, 15 minutes). Two sources, kept apart. Ported
     from vault_identity's Stats page. Refreshes every 10 s. -->
<script setup lang="ts">
const { data: d, error } = usePoll<any>(() => '/api/stats', 10_000);

const OUTCOMES: VizSeries[] = [
  { key: 'done', label: 'given back', color: 'var(--viz-done)' },
  { key: 'running', label: 'in flight', color: 'var(--viz-running)' },
  { key: 'expired', label: 'expired', color: 'var(--viz-expired)' },
  { key: 'failed', label: 'failed', color: 'var(--viz-failed)' },
];
const ANSWERS: VizSeries[] = [
  { key: 'answered', label: 'answered', color: 'var(--viz-machine)' },
  { key: 'refused', label: 'refused', color: 'var(--viz-refusal)' },
];
const NODES: VizSeries[] = [
  { key: 'vault-1', label: 'vault-1', color: 'var(--viz-1)' },
  { key: 'vault-2', label: 'vault-2', color: 'var(--viz-2)' },
  { key: 'vault-3', label: 'vault-3', color: 'var(--viz-3)' },
  { key: 'vault-s', label: 'vault-s (seal)', color: 'var(--viz-4)' },
];
const TIER = { 1: '1 · Fist bump', 2: '2 · Handshake', 3: '3 · Secret handshake' } as Record<number, string>;
const LAYER: Record<string, string> = {
  'vault-policy': 'Vault policy',
  'missing-approval': 'missing approval',
  egp: 'Sentinel rule (EGP)',
  'vault-wrapping': 'Vault wrapping',
  'postgres-grant': 'PostgreSQL grant',
  'none: possession': 'nobody: whoever holds it',
};
const NEWEST = 12;

const e = computed(() => d.value?.evidence ?? null);
const t = computed(() => e.value?.tiles ?? null);
const TILES = [
  ['runs', 'Tier runs'],
  ['approvals', 'Approvals'],
  ['issued', 'Credentials issued'],
  ['given_back', 'Given back'],
  ['expired', 'Expired'],
  ['refusals', 'Refusals'],
] as const;
const newest = <T,>(xs: T[]) => xs.slice(-NEWEST);
// Two runs can share a minute: the run id's tail keeps the labels (and row keys) apart.
const runLabel = (r: { tier: number; at: string; run: string }) => `tier ${r.tier}, ${hhmm(r.at)} (${r.run.slice(-4)})`;
const one = (key: string, label: string, color: string): VizSeries[] => [{ key, label, color }];

// How Vault is doing
const v = computed(() => d.value?.vault ?? null);
const nodes = computed(() => NODES.filter((n) => v.value?.series?.[n.key]));
const all = computed<any[]>(() => nodes.value.flatMap((n) => v.value.series[n.key]));
const line = (pick: (s: any) => number | null) => nodes.value.map((n) => ({ ...n, points: v.value.series[n.key].map((s: any) => ({ t: Date.parse(s.interval), v: pick(s) })) }));
const latest = (n: string) => v.value?.series?.[n]?.at(-1) ?? null;
const sumMaps = (maps: Record<string, number>[]) =>
  maps.reduce<Record<string, number>>((acc, m) => {
    for (const [k, n] of Object.entries(m || {})) acc[k] = (acc[k] || 0) + n;
    return acc;
  }, {});
const codes = computed(() => Object.entries(sumMaps(all.value.map((s) => s.status))).sort(([a], [b]) => a.localeCompare(b)));
const created = computed(() => Object.entries(sumMaps(all.value.map((s) => s.tokens_created))).sort((a, b) => b[1] - a[1]));
// The freshest usage gauges any node emitted (the active one, once a minute).
const usage = computed<any>(() => Object.values(v.value?.usage ?? {}).filter(Boolean).sort((a: any, b: any) => b.interval.localeCompare(a.interval))[0] ?? null);
const policies = computed<any[]>(() => (usage.value?.tokens_by_policy ?? []).filter((p: any) => p.n > 0).sort((a: any, b: any) => b.n - a.n));
const noSample = computed(() => (all.value.length ? null : 'No sample yet: the console reads every node every 5 seconds.'));
const roleOf = (n: string, s: any) => (n === 'vault-s' ? 'seal Vault' : s?.gauges.active ? 'active' : 'standby');
const rowsOf = (pick: (s: any) => number | null | undefined, digits = 0) => {
  const times = [...new Set(all.value.map((s) => s.interval))].sort();
  return times.map((iv) => [clock(iv), ...nodes.value.map((n) => fmt(pick(v.value.series[n.key].find((s: any) => s.interval === iv)), digits))]);
};
const mib = (b: number | null | undefined) => (b ? `${fmt(b / 1_048_576)} MiB` : '–');
</script>

<template>
  <div class="page">
    <section class="vg-hero" aria-labelledby="stats-title">
      <h1 id="stats-title">What happened, and how Vault is doing.</h1>
      <p>The run files and the audit stream count what was asked, approved and refused. Vault's own telemetry shows how the nodes carried it. Refreshes every 10 seconds.</p>
      <dl class="tiles">
        <div v-for="[k, label] in TILES" :key="k" class="vg-tile">
          <dt class="vg-tile__label">{{ label }}</dt>
          <dd class="vg-tile__value">{{ t ? fmt(t[k]) : '–' }}</dd>
        </div>
      </dl>
    </section>

    <p v-if="error" class="inline-notice error" role="alert">No statistics: {{ error }}</p>

    <template v-if="e">
      <h2 class="stats-section-h">What happened</h2>
      <p class="stats-section-sub">
        Counted from the run files since the last stage reset, the latest <code class="hs-mono">make refusals</code> record, and the
        {{ d.events_seen }} events the console has seen since {{ clock(d.since) }}. Nothing here is estimated.
      </p>

      <VizChartCard
        id="st-tiers"
        title="Runs per tier"
        sub="by how the run ended"
        :legend="OUTCOMES"
        :empty="e.tiles.runs ? null : 'No tier has run since the last stage reset. Ask as Sam on the Handshake page.'"
        :table="{ head: ['Tier', ...OUTCOMES.map((o) => o.label)], rows: e.by_tier.map((r: any) => [TIER[r.tier], ...OUTCOMES.map((o) => r[o.key])]) }"
      >
        <VizHBars :series="OUTCOMES" :rows="e.by_tier.map((r: any) => ({ label: TIER[r.tier], values: r }))" />
      </VizChartCard>

      <div class="grid-2">
        <VizChartCard
          id="st-quorum"
          title="How long the quorum took"
          :sub="`seconds from held to approved, the newest ${NEWEST} held runs`"
          :empty="e.quorum.length ? null : 'No held request has been approved yet.'"
          :table="{ head: ['Run', 'Seconds'], rows: newest(e.quorum).map((q: any) => [q.run, q.seconds]) }"
        >
          <VizHBars unit=" s" :series="one('seconds', 'seconds', 'var(--viz-human)')" :rows="newest(e.quorum).map((q: any) => ({ label: runLabel(q), values: q }))" />
        </VizChartCard>
        <VizChartCard
          id="st-life"
          title="How long a credential lived"
          :sub="`seconds from issued to revoked, the newest ${NEWEST}`"
          :empty="e.lifetime.length ? null : 'No credential has been given back yet.'"
          :table="{ head: ['Run', 'Seconds'], rows: newest(e.lifetime).map((l: any) => [l.run, l.seconds]) }"
        >
          <VizHBars unit=" s" :series="one('seconds', 'seconds', 'var(--viz-machine)')" :rows="newest(e.lifetime).map((l: any) => ({ label: runLabel(l), values: l }))" />
        </VizChartCard>
      </div>

      <div class="grid-2">
        <VizChartCard
          id="st-approvers"
          title="Who said yes"
          sub="approvals Vault counted, per person"
          :empty="e.approvers.length ? null : 'Nobody has approved yet.'"
          :table="{ head: ['Person', 'Approvals'], rows: e.approvers.map((a: any) => [a.person, a.n]) }"
        >
          <VizHBars :series="one('n', 'approvals', 'var(--viz-human)')" :rows="e.approvers.map((a: any) => ({ label: a.person, values: a }))" />
        </VizChartCard>
        <VizChartCard
          id="st-layers"
          title="Which layer said no"
          sub="the refused handshakes"
          :empty="e.layers.length ? null : 'Nothing refused yet: make tier1 shows two, make refusals the rest.'"
          :table="{ head: ['Layer', 'Refusals'], rows: e.layers.map((l: any) => [LAYER[l.layer] ?? l.layer, l.n]) }"
        >
          <VizHBars :series="one('n', 'refusals', 'var(--viz-refusal)')" :rows="e.layers.map((l: any) => ({ label: LAYER[l.layer] ?? l.layer, values: l }))" />
        </VizChartCard>
      </div>

      <VizChartCard
        id="st-answers"
        title="Vault's audited answers"
        sub="per minute, as the console saw them"
        :legend="ANSWERS"
        :empty="e.answers.buckets.length ? null : 'No Vault answer seen yet.'"
        :table="{ head: ['Minute', ...ANSWERS.map((a) => a.label)], rows: e.answers.buckets.map((b: any) => [hhmm(b.start), b.answered, b.refused]) }"
      >
        <VizStackedColumns label="Vault's audited answers per minute, answered and refused" :series="ANSWERS" :data="e.answers.buckets.map((b: any) => ({ label: hhmm(b.start), values: b }))" />
      </VizChartCard>
    </template>

    <template v-if="v">
      <h2 class="stats-section-h">How Vault is doing</h2>
      <p class="stats-section-sub">
        Vault's own telemetry: <code class="hs-mono">/v1/sys/metrics</code> on each node, read without a token every {{ v.sampled_every_s }} s and kept for
        the last {{ v.window_s / 60 }} minutes, one point per 10 s interval.
      </p>

      <VizChartCard
        id="st-nodes"
        title="The nodes, now"
        sub="the latest interval of each node"
        :table="{
          head: ['Node', 'Role', 'Leases', 'In flight', 'Goroutines', 'Memory', 'Autopilot'],
          rows: nodes.map((n) => {
            const s = latest(n.key);
            return [n.label, roleOf(n.key, s), fmt(s?.gauges.leases), fmt(s?.gauges.in_flight), fmt(s?.gauges.goroutines), mib(s?.gauges.alloc_bytes), s?.gauges.autopilot_healthy == null ? '–' : `${s.gauges.autopilot_healthy ? 'healthy' : 'unhealthy'}, tolerates ${s.gauges.failure_tolerance}`];
          }),
        }"
      >
        <dl class="node-tiles">
          <div v-for="n in nodes" :key="n.key" class="node">
            <dt class="node-state">
              <span class="viz-key viz-key--rect" :style="{ '--c': n.color }" aria-hidden="true" />
              <strong>{{ n.label }}</strong><span>, {{ v.status[n.key]?.reachable === false ? 'unreachable' : roleOf(n.key, latest(n.key)) }}</span>
            </dt>
            <dd class="node-value hs-num">{{ latest(n.key)?.gauges.leases == null ? '–' : fmt(latest(n.key).gauges.leases) }}</dd>
            <dd class="node-sub">
              {{ latest(n.key)?.gauges.leases == null ? 'only the active node counts leases' : 'leases' }}, {{ fmt(latest(n.key)?.gauges.goroutines) }} goroutines,
              {{ mib(latest(n.key)?.gauges.alloc_bytes) }}
            </dd>
          </div>
        </dl>
      </VizChartCard>

      <VizChartCard id="st-requests" title="Requests handled" sub="per 10 s interval" :legend="nodes" legend-shape="line" :empty="noSample" :table="{ head: ['Interval', ...nodes.map((n) => n.label)], rows: rowsOf((s) => s?.requests.count) }">
        <VizLineChart label="Requests handled per 10 s interval, per node" :series="line((s) => s.requests.count)" />
      </VizChartCard>

      <div class="grid-2">
        <VizChartCard id="st-latency" title="Request time" sub="mean per interval, ms" :legend="nodes" legend-shape="line" :empty="noSample" :table="{ head: ['Interval', ...nodes.map((n) => n.label)], rows: rowsOf((s) => s?.requests.mean_ms, 2) }">
          <VizLineChart label="Mean request time per interval, per node, in milliseconds" unit=" ms" :digits="2" :series="line((s) => s.requests.mean_ms)" />
        </VizChartCard>
        <VizChartCard id="st-raft" title="Raft commit time" sub="mean per interval, ms; only the leader commits" :legend="nodes" legend-shape="line" :empty="noSample" :table="{ head: ['Interval', ...nodes.map((n) => n.label)], rows: rowsOf((s) => s?.raft.commit_ms, 2) }">
          <VizLineChart label="Raft commit time per interval, per node, in milliseconds" unit=" ms" :digits="2" :series="line((s) => s.raft.commit_ms)" />
        </VizChartCard>
      </div>

      <div class="grid-2">
        <VizChartCard id="st-audit" title="Audit write time" sub="mean per interval, ms: every request waits for its audit entry" :legend="nodes" legend-shape="line" :empty="noSample" :table="{ head: ['Interval', ...nodes.map((n) => n.label)], rows: rowsOf((s) => s?.audit_ms, 3) }">
          <VizLineChart label="Audit write time per interval, per node, in milliseconds" unit=" ms" :digits="3" :series="line((s) => s.audit_ms)" />
        </VizChartCard>
        <VizChartCard id="st-codes" title="Response codes" sub="all nodes, the whole window" :empty="codes.length ? null : 'No response in the window yet.'" :table="{ head: ['Code', 'Responses'], rows: codes.map(([c, n]) => [c, n]) }">
          <VizHBars :series="one('n', 'responses', 'var(--viz-1)')" :rows="codes.map(([c, n]) => ({ label: `HTTP ${c}`, values: { n } }))" />
        </VizChartCard>
      </div>

      <div class="grid-2">
        <VizChartCard id="st-tokens" title="Tokens created" sub="by auth method, the whole window" :empty="created.length ? null : 'No token created in the window.'" :table="{ head: ['Auth method', 'Tokens'], rows: created.map(([m, n]) => [m, n]) }">
          <VizHBars :series="one('n', 'tokens', 'var(--viz-1)')" :rows="created.map(([m, n]) => ({ label: m, values: { n } }))" />
        </VizChartCard>
        <VizChartCard
          id="st-policies"
          title="Live tokens by policy"
          :sub="`usage gauges${usage ? ` of ${clock(usage.interval)}` : ''}, every minute`"
          :empty="policies.length ? null : 'The usage gauges arrive within a minute of a start.'"
          :table="{ head: ['Namespace', 'Policy', 'Tokens'], rows: policies.map((p) => [p.namespace, p.policy, p.n]) }"
        >
          <VizHBars :series="one('n', 'tokens', 'var(--viz-1)')" :rows="policies.map((p) => ({ label: `${p.namespace}/${p.policy}`, values: p }))" />
        </VizChartCard>
      </div>
    </template>
  </div>
</template>

<style scoped>
.page { display: flex; flex-direction: column; gap: 16px; }
.vg-hero h1 { margin: 0 0 6px; font-size: 28px; }
.vg-hero p { margin: 0 0 16px; color: var(--vg-text-secondary); max-width: 720px; }
.tiles { display: grid; grid-template-columns: repeat(6, minmax(0, 1fr)); gap: 10px; margin: 0; }
.tiles dd { margin: 0; }
.grid-2 { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 16px; }
.stats-section-h { margin: 8px 2px 0; }
.node-tiles { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px; margin: 0; }
.node { padding: 10px 12px; border-radius: 10px; border: 1px solid var(--vg-border-subtle); background: var(--vg-bg-surface); }
.node dd { margin: 0; }
/* No flex gap between the name and ", active": only after the colour key. */
.node-state { font-size: 12.5px; color: var(--vg-text-secondary); gap: 0; }
.node-state .viz-key { margin-right: 6px; }
.node-value { font-size: 22px; font-weight: 700; color: var(--vg-text-primary); margin-top: 4px; }
.node-sub { font-size: 12px; color: var(--vg-text-muted); }
@media (max-width: 1100px) {
  .tiles { grid-template-columns: repeat(3, minmax(0, 1fr)); }
  .grid-2, .node-tiles { grid-template-columns: minmax(0, 1fr); }
}
@media (max-width: 640px) { .tiles { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
</style>

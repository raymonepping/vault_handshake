<!-- Refused handshakes (D19): each names the layer that said no. Vault's
     refusals come from make refusals' record (Vault's answers, asserted), the
     database's from PostgreSQL's own log in the stream. -->
<script setup lang="ts">
const props = defineProps<{
  file: { at: string; refusals: { id: string; layer: string; who: string; status: number; answer: string }[] } | null;
  stream: HsEvent[];
  view: 'eng' | 'exec';
}>();
const LAYER: Record<string, string> = {
  'vault-policy': 'Vault policy',
  'missing-approval': 'missing approval',
  egp: 'Sentinel rule (EGP)',
  'vault-wrapping': 'Vault wrapping',
  'postgres-grant': 'PostgreSQL grant',
  'none: possession': 'nobody: whoever holds it',
};
const PLAIN: Record<string, string> = {
  R3: 'Sam asked for a credential his policy does not name.',
  R4: 'Sam tried to collect before anyone said yes.',
  R5: 'Carol approved her own request; only other people count.',
  R6a: 'The same handshake was used a second time.',
  R6b: 'An approver tried to collect Sam\'s credential with his own token.',
  R6c: 'Whoever holds an approved wrapping token can collect it once: it never leaves Sam\'s run.',
  R7: 'Sam tried to approve his own tier 3 request.',
};
const pgRows = computed(() => {
  const seen = new Set<string>();
  return props.stream
    .filter((e) => e.lane === 'postgres' && e.kind === 'refusal')
    .filter((e) => (seen.has(e.title_engineer) ? false : (seen.add(e.title_engineer), true)))
    .map((e) => ({ id: /must be owner/.test(e.title_engineer) ? 'R2' : 'R1', layer: 'postgres-grant', who: 'tier 1 user', status: 0, answer: e.title_engineer.replace(/^ERROR: /, ''), plain: e.title_executive }));
});
const rows = computed(() => [...pgRows.value, ...(props.file?.refusals ?? []).map((r) => ({ ...r, plain: PLAIN[r.id] ?? '' }))]);
</script>

<template>
  <section class="vg-card" aria-labelledby="refused-title">
    <div class="head">
      <h2 id="refused-title" class="vg-section-title">Refused handshakes</h2>
      <slot name="ask" />
    </div>
    <slot name="status" />
    <p v-if="!rows.length" class="state-empty">
      <span>None yet. <code class="hs-mono">make tier1</code> shows two from PostgreSQL, <code class="hs-mono">make refusals</code> the rest.</span>
    </p>
    <ul v-else class="list">
      <li v-for="r in rows" :key="r.id + r.answer" class="row" :class="r.status === 200 ? 'hs-kind hs-kind--machine' : 'hs-kind hs-kind--refusal'">
        <div class="top"><strong>{{ r.id }}</strong><span class="layer">{{ LAYER[r.layer] ?? r.layer }}</span></div>
        <p v-if="view === 'eng'" class="hs-mono said">{{ r.status ? `HTTP ${r.status}: ` : '' }}{{ r.answer }}</p>
        <p v-else class="said">{{ r.plain }}</p>
      </li>
    </ul>
  </section>
</template>

<style scoped>
.head { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap; margin-bottom: 12px; }
.head h2 { margin: 0; }
.list { list-style: none; padding: 0; margin: 0; display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 8px; }
.row { padding: 10px 12px; }
.top { display: flex; justify-content: space-between; gap: 8px; font-size: 13px; }
.layer { font-weight: 600; }
.said { margin: 6px 0 0; font-size: 13px; color: var(--vg-text-primary); overflow-wrap: anywhere; }
</style>

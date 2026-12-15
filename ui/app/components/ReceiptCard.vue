<!-- The receipt (D19): the closing moment, full width. Joined from three
     sources (run file, Vault audit, PostgreSQL), each link with its rule and
     whether it matched. Export as JSON or Markdown. -->
<script setup lang="ts">
const props = defineProps<{ run: string | null; status: string | null; view: 'eng' | 'exec' }>();
const done = computed(() => props.run && props.status && ['done', 'failed', 'intercepted'].includes(props.status));
// A finished run's receipt never changes: fetch it once per run.
const r = ref<any>(null);
const error = ref('');
watch(
  () => (done.value ? props.run : null),
  async (run) => {
    r.value = null;
    error.value = '';
    if (!run) return;
    try {
      r.value = await $fetch(`/api/runs/${run}/receipt`);
    } catch (e: any) {
      error.value = e?.statusMessage || e?.message || 'unavailable';
    }
  },
  { immediate: true },
);
const show = (v: unknown) => (v === undefined || v === null ? '?' : String(v));
</script>

<template>
  <section class="vg-card receipt" aria-labelledby="receipt-title">
    <div class="r-head">
      <h2 id="receipt-title" class="vg-section-title">Receipt<span v-if="run" class="hs-mono run"> · {{ run }}</span></h2>
      <div v-if="done && r" class="r-actions">
        <a class="secondary-button" :href="`/api/runs/${run}/receipt`" :download="`receipt-${run}.json`">Export JSON</a>
        <a class="secondary-button" :href="`/api/runs/${run}/receipt.md`">Export Markdown</a>
      </div>
    </div>
    <p v-if="!done" class="state-empty">The receipt appears when the run has given its credential back.</p>
    <p v-else-if="error" class="state-error">{{ error }}</p>
    <template v-else-if="r">
      <p class="headline">{{ r.headline }}</p>
      <dl class="facts">
        <div><dt>Requested by</dt><dd>{{ r.requested_by }}</dd></div>
        <div><dt>Approved by</dt><dd>{{ r.approved_by.length ? r.approved_by.join(', ') : 'nobody needed: identity alone' }}</dd></div>
        <div><dt>Credential lived</dt><dd class="hs-num">{{ r.credential.lived_seconds !== undefined ? `${r.credential.lived_seconds} s` : 'not measured' }}</dd></div>
        <div><dt>Change</dt><dd v-if="r.change">{{ r.change.table }}: <span class="hs-mono">{{ show(r.change.before) }}</span> to <span class="hs-mono">{{ show(r.change.after) }}</span></dd><dd v-else>no change_log row</dd></div>
        <div v-if="view === 'eng'"><dt>Database user</dt><dd class="hs-mono">{{ r.credential.username }}</dd></div>
        <div><dt>Outcome</dt><dd>{{ r.status }}</dd></div>
        <div v-if="r.interception" class="intercepted">
          <dt>Collected by someone else</dt>
          <dd>at {{ r.interception.at.slice(11, 19) }} UTC, by {{ r.interception.by }}<template v-if="view === 'eng'">; lease <span class="hs-mono">{{ r.interception.lease_id }}</span>, revoked with every lease on its path</template></dd>
        </div>
      </dl>
      <h3 class="links-title">How the sources were joined</h3>
      <ul class="links">
        <li v-for="l in r.links" :key="l.rule + l.to" :class="l.state === 'matched' ? 'hs-kind hs-kind--done' : 'hs-kind hs-kind--refusal'">
          <strong>{{ l.state }}</strong> {{ l.from }} → {{ l.to }} <span class="rule">by {{ l.rule }}</span>
        </li>
      </ul>
    </template>
  </section>
</template>

<style scoped>
.r-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 12px; flex-wrap: wrap; }
.run { font-weight: 500; color: var(--vg-text-muted); }
.r-actions { display: flex; gap: 8px; }
.r-actions a { text-decoration: none; }
.headline { font-size: 20px; font-weight: 700; margin: 6px 0 12px; color: var(--vg-text-primary); }
.facts { display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 10px 18px; margin: 0 0 14px; }
.facts dt { font-size: 12px; color: var(--vg-text-muted); }
.facts dd { margin: 2px 0 0; font-weight: 600; color: var(--vg-text-primary); overflow-wrap: anywhere; }
.facts .intercepted { grid-column: 1 / -1; }
.facts .intercepted dd { color: var(--hs-refusal); }
.links-title { font-size: 14px; margin: 0 0 8px; color: var(--vg-text-secondary); }
.links { list-style: none; padding: 0; margin: 0; display: grid; grid-template-columns: repeat(auto-fill, minmax(280px, 1fr)); gap: 6px; }
.links li { padding: 6px 10px; font-size: 13px; }
.rule { color: var(--vg-text-secondary); }
</style>

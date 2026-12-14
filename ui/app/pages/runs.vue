<!-- Runs and receipts: every run on the stage since the last stage reset. -->
<script setup lang="ts">
const { data: runs, error } = usePoll<any[]>(() => '/api/runs', 3000);
const view = useView();
const picked = ref<string | null>(null);
const pickedRun = computed(() => (runs.value ?? []).find((r) => r.run === picked.value) ?? null);
</script>

<template>
  <div class="page">
    <section class="vg-hero" aria-labelledby="runs-title">
      <h1 id="runs-title">Runs and receipts</h1>
      <p>Each tier run Ansible made, with Vault's quorum and the receipt joined from the audit log and PostgreSQL.</p>
    </section>
    <p v-if="error" class="state-error">{{ error }}</p>
    <p v-else-if="runs && !runs.length" class="state-empty">No runs since the last stage reset. <code class="hs-mono">make tier1</code> starts one.</p>
    <div v-else class="vg-table-wrap vg-card">
      <table class="vg-table">
        <caption class="sr-only">Runs, oldest first</caption>
        <thead><tr><th scope="col">Run</th><th scope="col">Tier</th><th scope="col">Requester</th><th scope="col">Approvers</th><th scope="col">Status</th><th scope="col"><span class="sr-only">Receipt</span></th></tr></thead>
        <tbody>
          <tr v-for="r in runs ?? []" :key="r.run">
            <td class="hs-mono">{{ r.run }}</td>
            <td>{{ r.tier }} · {{ r.name }}</td>
            <td>{{ r.requester }}</td>
            <td>{{ r.approvers.length ? r.approvers.join(', ') : 'identity alone' }}</td>
            <td><span class="vg-pill" :class="r.status === 'done' ? 'vg-pill--approved' : r.status === 'failed' ? 'vg-pill--rejected' : 'vg-pill--pending'">{{ r.status }}</span></td>
            <td><button type="button" class="secondary-button" :aria-pressed="picked === r.run" @click="picked = r.run">Receipt</button></td>
          </tr>
        </tbody>
      </table>
    </div>
    <ReceiptCard v-if="pickedRun" :run="pickedRun.run" :status="pickedRun.status" :view="view" />
  </div>
</template>

<style scoped>
.page { display: flex; flex-direction: column; gap: 16px; min-width: 0; }
.vg-table-wrap { overflow-x: auto; }
.vg-hero h1 { margin: 0 0 6px; }
.vg-hero p { margin: 0; color: var(--vg-text-secondary); }
.sr-only { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); white-space: nowrap; }
</style>

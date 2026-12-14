<!-- Blast radius (D19): the eight tables, lit where the credential's grants
     reach, from PostgreSQL's has_table_privilege, for the live user or, when
     none exists, the tier's group role (and it says which). -->
<script setup lang="ts">
defineProps<{ blast: { subject: string; kind: string; tables: { table: string; privileges: string[] }[]; error?: string } | null }>();
</script>

<template>
  <section class="vg-card" aria-labelledby="blast-title">
    <h2 id="blast-title" class="vg-section-title">Blast radius</h2>
    <p v-if="blast" class="muted">
      From PostgreSQL's grants for <code class="hs-mono">{{ blast.subject }}</code> ({{ blast.kind }}).
    </p>
    <p v-if="blast?.error" class="state-error">PostgreSQL did not answer: {{ blast.error }}</p>
    <ul v-if="blast" class="tables">
      <li v-for="t in blast.tables" :key="t.table" :class="t.privileges.length ? 'lit' : 'dim'">
        <span class="hs-mono">{{ t.table }}</span>
        <span class="priv">{{ t.privileges.length ? t.privileges.join(' + ') : 'no access' }}</span>
      </li>
    </ul>
  </section>
</template>

<style scoped>
.muted { color: var(--vg-text-secondary); margin: 0 0 10px; overflow-wrap: anywhere; }
.tables { list-style: none; padding: 0; margin: 0; display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
.tables li { border-radius: 10px; padding: 8px 10px; display: flex; flex-direction: column; gap: 2px; border: 1px solid var(--vg-border-subtle); }
.tables .lit { color: var(--hs-machine); background: color-mix(in srgb, var(--vg-hue-blue) 12%, transparent); border-color: color-mix(in srgb, var(--vg-hue-blue) 40%, transparent); font-weight: 600; }
.tables .dim { color: var(--vg-text-dim); background: var(--vg-well); }
.priv { font-size: 12px; }
</style>

<!-- A chart card: title, legend, the chart, and its table view ("Show the
     numbers"), so no value lives in colour or hover alone. -->
<script setup lang="ts">
defineProps<{
  id: string;
  title: string;
  sub?: string;
  legend?: VizSeries[];
  legendShape?: 'rect' | 'line';
  table?: { head: string[]; rows: (string | number)[][] };
  empty?: string | null;
}>();
</script>

<template>
  <section class="vg-card viz-card" :aria-labelledby="id">
    <div class="card-head">
      <h3 :id="id">{{ title }}</h3>
      <span v-if="sub" class="card-sub">{{ sub }}</span>
    </div>
    <p v-if="empty" class="viz-empty">{{ empty }}</p>
    <template v-else>
      <VizLegend :items="legend" :shape="legendShape" />
      <slot />
      <details v-if="table" class="viz-table">
        <summary>Show the numbers</summary>
        <div class="vg-table-wrap">
          <table class="vg-table">
            <thead>
              <tr><th v-for="h in table.head" :key="h" scope="col">{{ h }}</th></tr>
            </thead>
            <tbody>
              <tr v-for="(r, i) in table.rows" :key="i">
                <template v-for="(c, j) in r" :key="j">
                  <th v-if="j === 0" scope="row">{{ c }}</th>
                  <td v-else>{{ c }}</td>
                </template>
              </tr>
            </tbody>
          </table>
        </div>
      </details>
    </template>
  </section>
</template>

<style scoped>
.viz-card { display: flex; flex-direction: column; gap: 12px; }
.card-head { display: flex; justify-content: space-between; align-items: baseline; gap: 12px; flex-wrap: wrap; }
.card-head h3 { margin: 0; font-size: 14px; font-weight: 700; color: var(--vg-text-primary); }
.card-sub { font-size: 12px; color: var(--vg-text-muted); }
.viz-empty { margin: 0; font-size: 13px; color: var(--vg-text-muted); }
</style>

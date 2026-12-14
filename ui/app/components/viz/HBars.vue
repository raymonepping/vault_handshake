<!-- Horizontal bars, one row per item, stacked when there are several series:
     rows [{ label, values: { key: n } }]. A single series is plain bars. -->
<script setup lang="ts">
const props = defineProps<{ rows: { label: string; values: Record<string, number> }[]; series: VizSeries[]; unit?: string }>();
const tip = ref<VizTipData | null>(null);
const unit = computed(() => props.unit ?? '');
const totals = computed(() => props.rows.map((r) => props.series.reduce((a, s) => a + (r.values[s.key] || 0), 0)));
const max = computed(() => Math.max(...totals.value, 1));
const show = (i: number) => {
  const r = props.rows[i]!;
  tip.value = { x: 50, title: r.label, rows: props.series.map((s) => ({ label: s.label, value: `${fmt(r.values[s.key] || 0, 1)}${unit.value}`, color: s.color })) };
};
const said = (r: { label: string; values: Record<string, number> }) => `${r.label}: ${props.series.map((s) => `${s.label} ${r.values[s.key] || 0}${unit.value}`).join(', ')}`;
</script>

<template>
  <div class="viz-wrap" @pointerleave="tip = null">
    <ul class="viz-hbars">
      <li v-for="(r, i) in rows" :key="r.label" tabindex="0" :aria-label="said(r)" @pointerenter="show(i)" @focus="show(i)" @blur="tip = null">
        <span class="viz-hbars__label">{{ r.label }}</span>
        <span class="viz-hbars__track">
          <span class="viz-hbars__bar" :style="{ width: `${(totals[i]! / max) * 100}%` }">
            <span v-for="s in series.filter((x) => (r.values[x.key] || 0) > 0)" :key="s.key" class="viz-hbars__seg" :style="{ flexGrow: r.values[s.key], background: s.color }" />
          </span>
          <span class="viz-hbars__value">{{ fmt(totals[i], 1) }}{{ unit }}</span>
        </span>
      </li>
    </ul>
    <VizTip :tip="tip" />
  </div>
</template>

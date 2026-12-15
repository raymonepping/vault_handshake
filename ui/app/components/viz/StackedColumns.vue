<!-- Stacked columns over time: data [{ label, values: { key: n } }], series in
     stack order. Thin columns, 4px rounded data end, 2px gap between
     segments; a tooltip on hover and on keyboard focus. -->
<script setup lang="ts">
const props = defineProps<{ data: { label: string; values: Record<string, number> }[]; series: VizSeries[]; label: string }>();
const { el, width: W } = useWidth();
const tip = ref<VizTipData | null>(null);
const H = 200, L = 34, R = 6, T = 10, B = 22;
const pw = computed(() => W.value - L - R);
const ph = H - T - B;
const totals = computed(() => props.data.map((d) => props.series.reduce((a, s) => a + (d.values[s.key] || 0), 0)));
const scale = computed(() => ticks(Math.max(...totals.value, 0)));
const band = computed(() => pw.value / Math.max(props.data.length, 1));
const cw = computed(() => Math.max(2, Math.min(24, band.value * 0.62)));
const y = (v: number) => T + ph - (v / scale.value.top) * ph;
const xLabels = computed(() => new Set([0, Math.floor((props.data.length - 1) / 2), props.data.length - 1]));
const cols = computed(() =>
  props.data.map((d, i) => {
    const x = L + band.value * i + (band.value - cw.value) / 2;
    let acc = 0;
    const segs = props.series.filter((s) => (d.values[s.key] || 0) > 0);
    return {
      d,
      i,
      marks: segs.map((s, k) => {
        const v = d.values[s.key]!;
        const y0 = y(acc + v);
        const h = Math.max(y(acc) - y0 - (k > 0 ? 2 : 0), 1);
        acc += v;
        return { key: s.key, color: s.color, last: k === segs.length - 1, x, y0, h };
      }),
    };
  }),
);
const show = (i: number) => {
  const d = props.data[i]!;
  tip.value = { x: ((L + band.value * i + band.value / 2) / W.value) * 100, title: d.label, rows: props.series.map((s) => ({ label: s.label, value: fmt(d.values[s.key] || 0), color: s.color })) };
};
const said = (d: { label: string; values: Record<string, number> }) => `${d.label}: ${props.series.map((s) => `${s.label} ${d.values[s.key] || 0}`).join(', ')}`;
</script>

<template>
  <div ref="el" class="viz-wrap" @pointerleave="tip = null">
    <svg :viewBox="`0 0 ${W} ${H}`" :width="W" :height="H" role="group" :aria-label="label">
      <g class="viz-grid">
        <g v-for="v in scale.list" :key="v">
          <line :x1="L" :x2="W - R" :y1="y(v)" :y2="y(v)" />
          <text :x="L - 6" :y="y(v) + 4" text-anchor="end">{{ fmt(v) }}</text>
        </g>
      </g>
      <g v-for="c in cols" :key="c.d.label" class="viz-col" role="img" tabindex="0" :aria-label="said(c.d)" @pointerenter="show(c.i)" @focus="show(c.i)" @blur="tip = null">
        <rect class="viz-hit" :x="L + band * c.i" :y="T" :width="band" :height="ph" />
        <template v-for="m in c.marks" :key="m.key">
          <path v-if="m.last" :d="roundTop(m.x, m.y0, cw, m.h, 4)" :fill="m.color" />
          <rect v-else :x="m.x" :y="m.y0" :width="cw" :height="m.h" :fill="m.color" />
        </template>
        <text v-if="xLabels.has(c.i)" class="viz-axis-x" :x="L + band * c.i + band / 2" :y="H - 6" text-anchor="middle">{{ c.d.label }}</text>
      </g>
      <line class="viz-base" :x1="L" :x2="W - R" :y1="T + ph" :y2="T + ph" />
    </svg>
    <VizTip :tip="tip" />
  </div>
</template>

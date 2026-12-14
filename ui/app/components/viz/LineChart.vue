<!-- Lines over time: series [{ key, label, color, points: [{ t, v }] }]; a null
     v breaks the line. 2px lines, a ringed dot at each line's end; crosshair
     and tooltip on hover, arrow keys when focused. -->
<script setup lang="ts">
type Point = { t: number; v: number | null | undefined };
const props = defineProps<{ series: (VizSeries & { points: Point[] })[]; label: string; unit?: string; digits?: number }>();
const GAP_MS = 25_000; // no sample for longer than a few 10 s intervals: the lab was down
const { el, width: W } = useWidth();
const idx = ref<number | null>(null);
const H = 190, L = 40, R = 10, T = 10, B = 22;
const pw = computed(() => W.value - L - R);
const ph = H - T - B;
const times = computed(() => [...new Set(props.series.flatMap((s) => s.points.map((p) => p.t)))].sort((a, b) => a - b));
const t0 = computed(() => times.value[0] ?? 0);
const t1 = computed(() => (times.value.at(-1) === t0.value ? t0.value + 1 : (times.value.at(-1) ?? 1)));
const scale = computed(() => ticks(Math.max(...props.series.flatMap((s) => s.points.map((p) => p.v)).filter((v): v is number => v !== null && v !== undefined), 0)));
const x = (t: number) => L + ((t - t0.value) / (t1.value - t0.value)) * pw.value;
const y = (v: number) => T + ph - (v / scale.value.top) * ph;
const path = (pts: Point[]) => {
  let d = '';
  let pen = false;
  let prev = -Infinity;
  for (const p of pts) {
    if (p.t - prev > GAP_MS) pen = false; // no line across the gap
    prev = p.t;
    if (p.v === null || p.v === undefined) {
      pen = false;
      continue;
    }
    d += `${pen ? 'L' : 'M'}${x(p.t).toFixed(1)},${y(p.v).toFixed(1)}`;
    pen = true;
  }
  return d;
};
const lastOf = (pts: Point[]) => [...pts].reverse().find((p) => p.v !== null && p.v !== undefined) as { t: number; v: number } | undefined;
const at = (s: { points: Point[] }, t: number) => s.points.find((p) => p.t === t)?.v;
function pick(e: PointerEvent) {
  const rect = (e.currentTarget as SVGElement).getBoundingClientRect();
  const tx = t0.value + ((((e.clientX - rect.left) / rect.width) * W.value - L) / pw.value) * (t1.value - t0.value);
  let best = 0;
  times.value.forEach((t, i) => {
    if (Math.abs(t - tx) < Math.abs(times.value[best]! - tx)) best = i;
  });
  idx.value = best;
}
function key(e: KeyboardEvent) {
  const n = times.value.length;
  if (e.key === 'ArrowLeft') idx.value = Math.max(0, (idx.value ?? n) - 1);
  if (e.key === 'ArrowRight') idx.value = Math.min(n - 1, (idx.value ?? -1) + 1);
}
const cur = computed(() => (idx.value === null ? null : (times.value[idx.value] ?? null)));
const tip = computed<VizTipData | null>(() => {
  const c = cur.value;
  if (c === null) return null;
  return {
    x: (x(c) / W.value) * 100,
    title: clock(c),
    rows: props.series.map((s) => {
      const v = at(s, c);
      return { label: s.label, value: v === undefined || v === null ? '–' : `${fmt(v, props.digits ?? 0)}${props.unit ?? ''}`, color: s.color };
    }),
  };
});
</script>

<template>
  <!-- The wrapper keeps its ref while empty: the width is measured before data arrives. -->
  <div ref="el" class="viz-wrap" @pointerleave="idx = null">
    <svg
      v-if="times.length"
      :viewBox="`0 0 ${W} ${H}`"
      :width="W"
      :height="H"
      role="img"
      :aria-label="label"
      tabindex="0"
      @pointermove="pick"
      @focus="idx = times.length - 1"
      @blur="idx = null"
      @keydown="key"
    >
      <g class="viz-grid">
        <g v-for="v in scale.list" :key="v">
          <line :x1="L" :x2="W - R" :y1="y(v)" :y2="y(v)" />
          <text :x="L - 6" :y="y(v) + 4" text-anchor="end">{{ fmt(v, v < 10 ? 1 : 0) }}</text>
        </g>
        <text :x="L" :y="H - 6">{{ clock(t0) }}</text>
        <text :x="W - R" :y="H - 6" text-anchor="end">{{ clock(t1) }}</text>
      </g>
      <line class="viz-base" :x1="L" :x2="W - R" :y1="T + ph" :y2="T + ph" />
      <path v-for="s in series" :key="s.key" class="viz-line" :d="path(s.points)" :stroke="s.color" />
      <template v-for="s in series" :key="`${s.key}-dot`">
        <circle v-if="lastOf(s.points)" class="viz-dot" :cx="x(lastOf(s.points)!.t)" :cy="y(lastOf(s.points)!.v)" r="4" :fill="s.color" />
      </template>
      <line v-if="cur !== null" class="viz-cross" :x1="x(cur)" :x2="x(cur)" :y1="T" :y2="T + ph" />
    </svg>
    <VizTip :tip="tip" />
  </div>
</template>

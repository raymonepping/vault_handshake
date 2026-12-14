// app/utils/viz.ts: helpers for the Stats page's hand-drawn charts (ported
// from vault_identity's charts.jsx): number and clock formats, clean ticks,
// a column's rounded data end, and the chart's real width.
export const fmt = (n: number | null | undefined, digits = 0): string =>
  n === null || n === undefined || Number.isNaN(n)
    ? '–'
    : Math.abs(n) >= 10_000
      ? new Intl.NumberFormat('en', { notation: 'compact', maximumFractionDigits: 1 }).format(n)
      : n.toLocaleString('en', { maximumFractionDigits: digits, minimumFractionDigits: 0 });

export const clock = (t: string | number) => new Date(t).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false });
export const hhmm = (t: string | number) => new Date(t).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', hour12: false });

// Clean ticks: 0 and three or four steps of 1, 2 or 5 x 10^k.
export function ticks(max: number): { top: number; list: number[] } {
  if (!(max > 0)) return { top: 1, list: [0, 1] };
  const raw = max / 4;
  const mag = 10 ** Math.floor(Math.log10(raw));
  const step = [1, 2, 5, 10].map((m) => m * mag).find((s) => s >= raw)!;
  const top = Math.ceil(max / step) * step;
  const list: number[] = [];
  for (let v = 0; v <= top + step / 2; v += step) list.push(Number(v.toPrecision(6)));
  return { top, list };
}

// A column with rounded top corners (the data end).
export const roundTop = (x: number, y: number, w: number, h: number, r: number) => {
  const rr = Math.min(r, w / 2, h);
  return `M${x},${y + h}V${y + rr}Q${x},${y} ${x + rr},${y}H${x + w - rr}Q${x + w},${y} ${x + w},${y + rr}V${y + h}Z`;
};

export interface VizSeries { key: string; label: string; color: string }
export interface VizTipData { x: number; title: string; rows: { label: string; value: string; color: string }[] }

// The chart's real width in CSS pixels, so the SVG is drawn 1:1 and its text
// keeps its size on a wide card.
export function useWidth(fallback = 640) {
  const el = ref<HTMLElement | null>(null);
  const width = ref(fallback);
  let ro: ResizeObserver | null = null;
  onMounted(() => {
    if (!el.value) return;
    ro = new ResizeObserver(([e]) => (width.value = Math.max(280, Math.round(e!.contentRect.width))));
    ro.observe(el.value);
  });
  onBeforeUnmount(() => ro?.disconnect());
  return { el, width };
}

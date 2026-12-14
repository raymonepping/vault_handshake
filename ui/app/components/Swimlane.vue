<!-- The handshake, step by step (D19). Five lanes, one chip per real event in
     the order the logs recorded it. Live by default; "Replay at human speed"
     re-reveals the same events one by one, and says so. -->
<script setup lang="ts">
const props = defineProps<{ events: HsEvent[]; view: 'eng' | 'exec'; tier: number }>();
const LANES = [
  { id: 'person', name: 'Person', hint: 'who asked' },
  { id: 'keycloak', name: 'Keycloak', hint: 'who they are' },
  { id: 'vault', name: 'Vault', hint: 'what is allowed' },
  { id: 'approvers', name: 'Approvers', hint: 'who said yes' },
  { id: 'postgres', name: 'PostgreSQL', hint: 'what happened' },
] as const;

const replaying = ref(false);
const shown = ref(0);
let timer: ReturnType<typeof setInterval> | null = null;
function replay() {
  stop();
  replaying.value = true;
  shown.value = 0;
  timer = setInterval(() => {
    shown.value += 1;
    if (shown.value >= props.events.length) stop(false);
  }, 900);
}
function stop(reset = true) {
  if (timer) clearInterval(timer);
  timer = null;
  if (reset) replaying.value = false;
}
onBeforeUnmount(() => stop());
const visible = computed(() => (replaying.value ? props.events.slice(0, shown.value) : props.events));
// Follow the newest event, live and in replay, unless someone scrolled back
// to read an earlier one.
const scroller = ref<HTMLElement | null>(null);
let pinned = true;
const onScroll = () => {
  const el = scroller.value;
  if (el) pinned = el.scrollLeft + el.clientWidth >= el.scrollWidth - 40;
};
watch(
  () => visible.value.length,
  async () => {
    await nextTick();
    const el = scroller.value;
    if (el && pinned) el.scrollTo({ left: el.scrollWidth, behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' });
  },
  { immediate: true },
);
const title = (e: HsEvent) => (props.view === 'eng' ? e.title_engineer : e.title_executive);
const elapsed = (e: HsEvent) => {
  const first = props.events[0];
  if (!first) return '';
  const ms = Date.parse(e.at) - Date.parse(first.at);
  return ms < 1000 ? `+${ms} ms` : `+${(ms / 1000).toFixed(1)} s`;
};
</script>

<template>
  <section class="vg-card swim" aria-labelledby="swim-title">
    <div class="swim-head">
      <div>
        <h2 id="swim-title" class="vg-section-title">The handshake, step by step</h2>
        <div class="hs-legend" aria-label="Colour key">
          <span><i class="hs-swatch hs-kind--human" aria-hidden="true" />human decision</span>
          <span><i class="hs-swatch hs-kind--machine" aria-hidden="true" />machine action</span>
          <span><i class="hs-swatch hs-kind--refusal" aria-hidden="true" />refused</span>
          <span><i class="hs-swatch hs-kind--done" aria-hidden="true" />done</span>
        </div>
      </div>
      <div class="swim-actions">
        <button v-if="!replaying" type="button" class="secondary-button" :disabled="!events.length" @click="replay">Replay at human speed</button>
        <button v-else type="button" class="secondary-button" @click="stop()">Back to live</button>
      </div>
    </div>
    <p v-if="replaying" class="inline-notice replay-note" role="status">
      Replay: {{ shown }} of {{ events.length }} events, in the order the logs recorded them. Real events land milliseconds apart; this
      shows them one by one.
    </p>
    <p v-if="!events.length" class="state-empty">
      Nothing on this tier yet. In a terminal: <code class="hs-mono">make tier{{ tier }}</code>, and this fills in as Vault,
      Keycloak and PostgreSQL write their logs.
    </p>
    <div v-else class="swim-body">
      <ol class="lane-names" aria-hidden="true">
        <li v-for="lane in LANES" :key="lane.id" class="lane-name"><strong>{{ lane.name }}</strong><span>{{ lane.hint }}</span></li>
      </ol>
      <div ref="scroller" class="swim-scroll" tabindex="0" role="region" aria-label="Swimlane of events, scrolls sideways" @scroll.passive="onScroll">
        <div class="swim-grid" :style="{ gridTemplateColumns: `repeat(${Math.max(visible.length, 1)}, 200px)` }">
          <div v-for="(lane, r) in LANES" :key="lane.id" class="lane-track" :style="{ gridRow: r + 1, gridColumn: `1 / span ${Math.max(visible.length, 1)}` }" aria-hidden="true" />
          <article
            v-for="(e, i) in visible"
            :key="e.id"
            class="chip hs-kind"
            :class="`hs-kind--${e.kind}`"
            :style="{ gridRow: LANES.findIndex((l) => l.id === e.lane) + 1, gridColumn: i + 1 }"
            :title="title(e)"
            :aria-label="`${LANES.find((l) => l.id === e.lane)?.name}: ${title(e)}`"
          >
            <div class="chip-meta"><span class="hs-num">{{ elapsed(e) }}</span><span>{{ e.actor.startsWith('v-') ? 'db user' : e.actor }}</span></div>
            <p :class="{ 'hs-mono': view === 'eng' }">{{ title(e) }}</p>
            <div class="chip-src">{{ e.source }}</div>
          </article>
        </div>
      </div>
    </div>
  </section>
</template>

<style scoped>
.swim-head { display: flex; justify-content: space-between; gap: 16px; align-items: flex-start; flex-wrap: wrap; margin-bottom: 12px; }
.swim-head h2 { margin: 0 0 6px; }
.replay-note { margin: 0 0 12px; }
/* Lane names sit in their own column beside the scrolling strip (a sticky
   grid item cannot leave its cell); fixed row heights keep the rows aligned. */
.swim-body { display: grid; grid-template-columns: 128px minmax(0, 1fr); gap: 10px; --row: 124px; }
.lane-names { list-style: none; margin: 0; padding: 0; display: grid; grid-auto-rows: var(--row); gap: 8px; }
.swim-scroll { overflow-x: auto; padding-bottom: 6px; border-radius: 10px; }
.swim-scroll:focus-visible { outline: 2px solid var(--vg-focus); outline-offset: 2px; }
.swim-grid { display: grid; grid-auto-rows: var(--row); gap: 8px 10px; align-items: stretch; }
.lane-name { display: flex; flex-direction: column; justify-content: center; padding: 0 8px;
  background: var(--vg-bg-elevated); border-radius: 10px; border: 1px solid var(--vg-border-subtle); }
.lane-name strong { font-size: 14px; color: var(--vg-text-primary); }
.lane-name span { font-size: 12px; color: var(--vg-text-muted); }
.lane-track { border-top: 1px dashed var(--vg-border-strong); align-self: center; height: 0; }
.chip { padding: 8px 10px; display: flex; flex-direction: column; gap: 4px; min-width: 0; }
.chip { overflow: hidden; }
/* The full text is in the chip's title and accessible name. */
.chip p { margin: 0; font-size: 13px; line-height: 1.35; overflow-wrap: anywhere; color: var(--vg-text-primary);
  display: -webkit-box; -webkit-line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden; }
@media (max-width: 640px) { .swim-body { grid-template-columns: 92px minmax(0, 1fr); } .lane-name span { display: none; } }
.chip-meta { display: flex; justify-content: space-between; gap: 8px; font-size: 12px; font-weight: 600; }
.chip-src { font-size: 11px; color: var(--vg-text-muted); }
</style>

<!-- The main screen (input 06's mockup, in Vault daylight glass). -->
<script setup lang="ts">
const view = useView();
const tier = useTier();
const route = useRoute();
const router = useRouter();
const { events } = useEvents();
const { runner, ask, busy, error: askError } = useRunner();
const askAs = computed(() => {
  const who = runner.value?.requester;
  return `Ask as ${(who && state.value?.people?.[who]?.name?.split(' ')[0]) || who || 'the requester'}`;
});

const { data: runs } = usePoll<any[]>(() => '/api/runs', 2000);
const run = computed(() => (runs.value ?? []).filter((r) => r.tier === tier.value).at(-1) ?? null);
const { data: state } = usePoll<any>(() => `/api/state?tier=${tier.value}`, 2000);
const { data: seats } = usePoll<any>(() => (tier.value > 1 && run.value ? `/api/seats/${run.value.run}` : null), 2000);

const TIERS = [
  { n: 1, name: 'Fist bump', sub: 'identity is enough' },
  { n: 2, name: 'Handshake', sub: '1 of 3 says yes' },
  { n: 3, name: 'Secret handshake', sub: '2 of 3 say yes' },
];
const tierInfo = computed(() => state.value?.tiers?.find((t: any) => t.tier === tier.value));

// The events of this tier's latest run: from a moment before it asked until
// a moment after it gave the credential back.
const runEvents = computed(() => {
  const r = run.value;
  if (!r) return [];
  const from = Date.parse(r.at.requested) - 2000;
  const to = r.at.revoked ? Date.parse(r.at.revoked) + 8000 : Infinity;
  return events.value.filter((e) => {
    const t = Date.parse(e.at);
    return t >= from && t <= to && (!e.run || e.run === r.run);
  });
});

// Back from a seat (?seat=) or from the requester's sign-in for an Ask button (?ask=).
const notice = computed(() => (!route.query.said ? '' : route.query.seat ? `Seat: ${route.query.seat}: ${route.query.said}` : String(route.query.said)));
const asked = /^tier([123])$/.exec(String(route.query.ask ?? ''));
if (asked) tier.value = Number(asked[1]);
// Back from an approver seat: show the tier of the run that seat belongs to.
watch(runs, (list) => {
  const r = (list ?? []).find((x) => x.run === route.query.run);
  if (r && r.tier !== tier.value) tier.value = r.tier;
});
function dismiss() {
  router.replace({ query: {} });
}
function onKey(e: KeyboardEvent) {
  const el = e.target as HTMLElement;
  if (['INPUT', 'TEXTAREA', 'SELECT'].includes(el.tagName)) return;
  if (e.key === 'ArrowRight') tier.value = Math.min(3, tier.value + 1);
  if (e.key === 'ArrowLeft') tier.value = Math.max(1, tier.value - 1);
}
onMounted(() => window.addEventListener('keydown', onKey));
onBeforeUnmount(() => window.removeEventListener('keydown', onKey));
</script>

<template>
  <div class="page">
    <section class="vg-hero hero" aria-labelledby="hero-title">
      <div class="hero-text">
        <h1 id="hero-title">Ansible reaches out. Vault decides.</h1>
        <p>{{ state?.company ?? 'Marigold Ferries' }} · everything on this screen comes from the audit stream, PostgreSQL and the run's own record.</p>
      </div>
      <div class="hero-controls">
        <div class="tiers" role="group" aria-label="Tier (left and right arrow keys)">
          <button v-for="t in TIERS" :key="t.n" type="button" class="tier" :aria-pressed="tier === t.n" @click="tier = t.n">
            <strong>{{ t.n }} · {{ t.name }}</strong><span>{{ t.sub }}</span>
          </button>
        </div>
        <div class="views" role="group" aria-label="Wording">
          <button type="button" :aria-pressed="view === 'eng'" @click="view = 'eng'">Engineer</button>
          <button type="button" :aria-pressed="view === 'exec'" @click="view = 'exec'">Executive</button>
        </div>
      </div>
    </section>

    <div v-if="notice" class="inline-notice" role="status">
      <span>{{ notice }}</span>
      <button type="button" class="secondary-button" @click="dismiss">Dismiss</button>
    </div>

    <Swimlane :events="runEvents" :view="view" :tier="tier">
      <template #ask>
        <AskButton :runner="runner" :busy="busy" :action="`tier${tier}`" :label="askAs" :view="view" @ask="ask" />
      </template>
      <template #status>
        <RunnerStatus :runner="runner" :error="askError" :view="view" :action="`tier${tier}`" others />
      </template>
    </Swimlane>

    <div class="grid3">
      <QuorumSeats :seats="seats" :view="view" :tier="tier" :group="tierInfo?.approver_group ?? null" :needed="tierInfo?.approvals ?? 0" />
      <GhostCredential :ghost="state?.ghost ?? null" :tier="tier" :run="run" :quorum-ttl="state?.quorum_ttl ?? 600" />
      <BlastRadius :blast="state?.blast ?? null" />
    </div>

    <RefusedHandshakes :file="state?.refusals ?? null" :stream="events" :view="view">
      <template #ask>
        <AskButton :runner="runner" :busy="busy" action="refusals" label="Run the refusals" :view="view" @ask="ask" />
      </template>
      <template #status>
        <RunnerStatus :runner="runner" :error="askError" :view="view" action="refusals" />
      </template>
    </RefusedHandshakes>
    <ReceiptCard :run="run?.run ?? null" :status="run?.status ?? null" :view="view" />
  </div>
</template>

<style scoped>
.page { display: flex; flex-direction: column; gap: 16px; }
.hero { display: flex; justify-content: space-between; gap: 20px; flex-wrap: wrap; align-items: center; }
.hero h1 { margin: 0 0 6px; font-size: 28px; }
.hero p { margin: 0; color: var(--vg-text-secondary); max-width: 560px; }
.hero-controls { display: flex; flex-direction: column; gap: 10px; align-items: flex-end; }
.tiers { display: flex; gap: 8px; flex-wrap: wrap; }
.tier { display: flex; flex-direction: column; align-items: flex-start; gap: 2px; padding: 8px 12px; border-radius: 10px; cursor: pointer;
  background: var(--vg-bg-surface); color: var(--vg-text-primary); border: 1px solid var(--vg-border-subtle); text-align: left; }
.tier span { font-size: 12px; color: var(--vg-text-secondary); }
.tier[aria-pressed='true'] { background: #ffffff; color: var(--vg-ink); border-color: #ffffff; }
.tier[aria-pressed='true'] span { color: #2f3d50; }
.views { display: inline-flex; border-radius: 10px; overflow: hidden; border: 1px solid var(--vg-border-strong); }
.views button { background: transparent; color: var(--vg-text-primary); padding: 6px 14px; border: 0; cursor: pointer; }
.views button[aria-pressed='true'] { background: #ffffff; color: var(--vg-ink); font-weight: 700; }
.tier:focus-visible, .views button:focus-visible { outline: 2px solid var(--vg-action-bright); outline-offset: 2px; }
.grid3 { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 16px; }
@media (max-width: 1100px) { .grid3 { grid-template-columns: 1fr; } .hero-controls { align-items: flex-start; } }
.inline-notice { display: flex; justify-content: space-between; align-items: center; gap: 12px; }
</style>

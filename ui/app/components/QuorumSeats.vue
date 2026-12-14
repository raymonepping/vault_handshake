<!-- Quorum (D19). Tier 1: identity is enough. Tiers 2 and 3: one seat per
     member of the approver group; a seat lights only when Vault's own request
     lookup lists that person. Pressing a seat opens Keycloak's login page for
     that person: their own token says yes, never the console's. The ring is
     the time left before Vault drops the request. -->
<script setup lang="ts">
interface Seat { person: string; name: string; approved: boolean; is_requester: boolean; kept: boolean }
interface Seats {
  run: string; tier: number; identity: boolean; group: string; needed?: number; requester: string; status: string;
  held_at?: string; expires_at?: string; vault?: { status: number; approved: boolean | null; authorizations: string[]; said: string }; seats?: Seat[];
}
const props = defineProps<{ seats: Seats | null; view: 'eng' | 'exec'; tier: number; group: string | null; needed: number }>();

const now = ref(Date.now());
let t: ReturnType<typeof setInterval> | null = null;
onMounted(() => (t = setInterval(() => (now.value = Date.now()), 1000)));
onBeforeUnmount(() => t && clearInterval(t));

const reached = computed(() => Boolean(props.seats && ['issued', 'changed', 'done'].includes(props.seats.status)));
const left = computed(() => {
  if (!props.seats?.expires_at) return 0;
  return Math.max(0, Math.round((Date.parse(props.seats.expires_at) - now.value) / 1000));
});
// Live while Vault still holds the request: past its TTL Vault has dropped it,
// even if the run file (an older run, a killed run) still says held.
const live = computed(() => Boolean(props.seats && !props.seats.identity && ['held', 'approved'].includes(props.seats.status) && left.value > 0));
const dropped = computed(() => Boolean(props.seats && !props.seats.identity && (props.seats.status === 'expired' || (['held', 'approved'].includes(props.seats.status) && left.value === 0))));
const total = computed(() => {
  if (!props.seats?.expires_at || !props.seats.held_at) return 1;
  return Math.max(1, (Date.parse(props.seats.expires_at) - Date.parse(props.seats.held_at)) / 1000);
});
const C = 2 * Math.PI * 34;
const count = computed(() => props.seats?.seats?.filter((s) => s.approved && !s.is_requester).length ?? 0);
const mmss = (s: number) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
</script>

<template>
  <section class="vg-card quorum" aria-labelledby="quorum-title">
    <h2 id="quorum-title" class="vg-section-title">Quorum</h2>
    <template v-if="tier === 1">
      <p class="big">Identity is enough</p>
      <p class="muted">
        Being in the LDAP group <code class="hs-mono">engineers</code> is the whole handshake. Keycloak puts the group in the token, Vault maps
        it to <code class="hs-mono">hs-tier1</code>. Nobody else has to say yes.
      </p>
    </template>
    <template v-else>
      <div class="q-top">
        <svg
          class="countdown"
          :class="{ 'countdown--reached': reached, 'countdown--idle': !live && !reached }"
          viewBox="0 0 80 80"
          role="img"
          :aria-label="live ? `${mmss(left)} left before Vault drops the request` : reached ? 'Quorum reached' : 'No request waiting'"
        >
          <circle cx="40" cy="40" r="34" class="ring-bg" />
          <circle v-if="live" cx="40" cy="40" r="34" class="ring-fg" :stroke-dasharray="C" :stroke-dashoffset="C * (1 - left / total)" />
          <text v-if="live" x="40" y="45" text-anchor="middle" class="hs-num">{{ mmss(left) }}</text>
          <path v-else-if="reached" class="tick" d="M27 41 l9 9 l18 -20" />
        </svg>
        <div>
          <p class="big hs-num">{{ count }} of {{ needed }} {{ needed === 1 ? 'approval' : 'approvals' }}</p>
          <p class="muted">
            from <code class="hs-mono">{{ group }}</code>
            <template v-if="dropped">; nobody said yes in time, Vault dropped the request.</template>
            <template v-else-if="seats?.status === 'held'">; Vault holds the request.</template>
            <template v-else-if="seats && ['issued', 'changed', 'done'].includes(seats.status)">; the quorum was reached.</template>
          </p>
        </div>
      </div>
      <p v-if="!seats" class="state-empty">No request on this tier yet. <code class="hs-mono">make tier{{ tier }}</code> asks.</p>
      <ul v-else class="seats">
        <li v-for="s in seats.seats" :key="s.person" class="seat" :class="{ 'seat--yes': s.approved }">
          <span class="avatar" aria-hidden="true">{{ s.name.slice(0, 1) }}</span>
          <span class="who"><strong>{{ s.name }}</strong><span class="hs-mono">{{ s.person }}</span></span>
          <span v-if="s.approved" class="yes hs-kind hs-kind--human">{{ s.is_requester ? 'own yes, not counted' : 'said yes' }}</span>
          <a v-else-if="live" class="primary-button seat-btn" :href="`/api/seats/${seats.run}/${s.person}/login`">
            Sign in as {{ s.name.split(' ')[0] }} to approve
          </a>
          <span v-else class="vg-pill">{{ dropped ? 'too late' : seats.status === 'done' ? 'not needed' : 'waiting' }}</span>
        </li>
      </ul>
      <p v-if="seats?.vault && view === 'eng'" class="vault-said hs-mono">
        sys/control-group/request: {{ seats.vault.status }}, approved={{ String(seats.vault.approved) }}, authorizations=[{{
          seats.vault.authorizations.join(', ')
        }}]{{ seats.vault.said ? `, ${seats.vault.said}` : '' }}
      </p>
    </template>
  </section>
</template>

<style scoped>
.big { font-size: 22px; font-weight: 700; margin: 4px 0; color: var(--vg-text-primary); }
.muted { color: var(--vg-text-secondary); margin: 0 0 10px; }
.q-top { display: flex; gap: 14px; align-items: center; margin-bottom: 10px; }
/* not .ring: Tailwind has a ring utility of that name */
.countdown { width: 84px; height: 84px; flex-shrink: 0; }
.ring-bg { fill: none; stroke: var(--vg-border-subtle); stroke-width: 7; }
/* Reached: the ring closes in the done colour with a tick; idle: dashed. */
.countdown--reached .ring-bg { stroke: var(--hs-done); fill: color-mix(in srgb, var(--vg-hue-green) 10%, transparent); }
.countdown--idle .ring-bg { stroke: var(--vg-border-strong); stroke-width: 2; stroke-dasharray: 4 5; }
.tick { fill: none; stroke: var(--hs-done); stroke-width: 6; stroke-linecap: round; stroke-linejoin: round; }
.ring-fg { fill: none; stroke: var(--hs-human); stroke-width: 7; stroke-linecap: round; transform: rotate(-90deg); transform-origin: 40px 40px; transition: stroke-dashoffset 1s linear; }
.countdown text { font-size: 15px; font-weight: 700; fill: var(--vg-text-primary); }
.seats { list-style: none; padding: 0; margin: 0; display: flex; flex-direction: column; gap: 8px; }
.seat { display: grid; grid-template-columns: 36px 1fr auto; gap: 10px; align-items: center; padding: 8px 10px; border-radius: 10px; border: 1px solid var(--vg-border-subtle); background: var(--vg-bg-surface); }
.seat--yes { border-color: color-mix(in srgb, var(--vg-hue-amber) 40%, transparent); background: color-mix(in srgb, var(--vg-hue-amber) 10%, transparent); }
.avatar { width: 36px; height: 36px; border-radius: 50%; display: grid; place-items: center; font-weight: 700; color: var(--vg-text-primary); background: var(--vg-well); }
.seat--yes .avatar { color: var(--hs-human); }
.who { display: flex; flex-direction: column; min-width: 0; }
.who span { font-size: 12px; color: var(--vg-text-muted); }
.yes { font-size: 12px; font-weight: 700; padding: 3px 10px; border-radius: 100px; }
.seat-btn { font-size: 13px; padding: 6px 10px; text-decoration: none; white-space: nowrap; }
@media (max-width: 520px) {
  .seat { grid-template-columns: 36px 1fr; }
  .seat > :last-child { grid-column: 1 / -1; justify-self: start; }
}
.vault-said { margin: 10px 0 0; font-size: 12px; color: var(--vg-text-muted); overflow-wrap: anywhere; }
</style>

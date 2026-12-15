<!-- The ghost credential (D19): the short-lived PostgreSQL user, read from
     pg_roles, and its lease from Vault's lease lookup. "Not issued" while a
     held request waits: no user exists until the unwrap (probe Q4). The life
     track above it lights each stop from the run file's own timestamps. -->
<script setup lang="ts">
interface Run { status: string; at: Record<string, string | undefined> }
const props = defineProps<{
  ghost: { username: string; group: string; sessions: number; lease: { ttl: number; total: number; expire_time: string } | null } | null;
  tier: number;
  run: Run | null;
  quorumTtl: number;
}>();
const pct = computed(() => (props.ghost?.lease ? Math.max(0, Math.min(100, (props.ghost.lease.ttl / props.ghost.lease.total) * 100)) : 0));

const failed = computed(() => props.run?.status === 'failed');
const intercepted = computed(() => props.run?.status === 'intercepted');
// Expired as recorded, or held past Vault's TTL (a run that was stopped while it waited).
const expired = computed(
  () =>
    props.run?.status === 'expired' ||
    (['held', 'approved'].includes(props.run?.status ?? '') && Boolean(props.run?.at.held) && Date.now() - Date.parse(props.run!.at.held!) > props.quorumTtl * 1000),
);
const stops = computed(() => {
  const all = [
    { key: 'requested', label: 'Asked', kind: 'human' },
    { key: 'held', label: 'Held', kind: 'machine' },
    { key: 'issued', label: 'Issued', kind: 'machine' },
    intercepted.value
      ? { key: 'intercepted', label: 'Intercepted', kind: 'refusal' }
      : expired.value
      ? { key: 'expired', label: 'Expired', kind: 'refusal' }
      : { key: 'revoked', label: failed.value ? 'Failed' : 'Given back', kind: failed.value ? 'refusal' : 'done' },
  ].filter((s) => s.key !== 'held' || props.tier > 1);
  const at = props.run?.at ?? {};
  const start = at.requested ? Date.parse(at.requested) : NaN;
  // A stopped run has no at.expired: past the TTL its Expired stop is reached all the same.
  const reached = all.map((s) => Boolean(at[s.key]) || (s.key === 'expired' && expired.value));
  const last = reached.lastIndexOf(true);
  return all.map((s, i) => ({
    ...s,
    on: reached[i],
    now: i === last && !at.revoked && !at.intercepted && !expired.value,
    t: at[s.key] && i > 0 ? `+${Math.max(0, Math.round((Date.parse(at[s.key]!) - start) / 1000))} s` : '',
  }));
});
const held = computed(() => props.tier > 1 && !expired.value && ['requesting', 'held', 'approved'].includes(props.run?.status ?? ''));
const headline = computed(() => {
  if (props.ghost) return 'live in PostgreSQL';
  if (held.value) return 'not issued';
  if (props.run?.status === 'done') return 'given back';
  if (failed.value) return 'run failed';
  if (expired.value) return 'expired, never issued';
  if (intercepted.value) return 'intercepted, and revoked';
  return 'no credential';
});
</script>

<template>
  <section class="vg-card" aria-labelledby="ghost-title">
    <h2 id="ghost-title" class="vg-section-title">The ghost credential</h2>
    <ol v-if="run" class="life" aria-label="The credential's life, from the run file">
      <li v-for="s in stops" :key="s.key" class="stop" :class="[`stop--${s.kind}`, { 'stop--on': s.on, 'stop--now': s.now }]">
        <i class="dot" aria-hidden="true" />
        <span class="lbl">{{ s.label }}</span>
        <span class="t hs-num">{{ s.t || (!s.on ? 'not yet' : s.key === 'requested' ? 'start' : 'past its TTL') }}</span>
      </li>
    </ol>
    <p class="user" :class="{ 'user--live': ghost }">{{ headline }}</p>
    <dl class="slots" :class="{ 'slots--ghost': !ghost }">
      <div>
        <dt>Database user</dt>
        <dd v-if="ghost" class="hs-mono">{{ ghost.username }}</dd>
        <dd v-else><span class="empty">none</span></dd>
      </div>
      <div>
        <dt>Member of</dt>
        <dd v-if="ghost" class="hs-mono">{{ ghost.group }}</dd>
        <dd v-else><span class="empty">none</span></dd>
      </div>
      <div>
        <dt>Open sessions</dt>
        <dd v-if="ghost" class="hs-num">{{ ghost.sessions }}</dd>
        <dd v-else><span class="empty">none</span></dd>
      </div>
      <div>
        <dt>Lease</dt>
        <dd v-if="ghost?.lease">
          <div class="bar" role="meter" :aria-valuenow="ghost.lease.ttl" aria-valuemin="0" :aria-valuemax="ghost.lease.total" aria-label="Lease time left in seconds">
            <span :style="{ transform: `scaleX(${pct / 100})` }" />
          </div>
          <span class="hs-num">{{ ghost.lease.ttl }} s left</span>
        </dd>
        <dd v-else><span class="empty">none</span></dd>
      </div>
    </dl>
    <p v-if="ghost" class="muted">Dropped from PostgreSQL the moment Ansible revokes the lease.</p>
    <p v-else-if="held" class="muted">No PostgreSQL user exists yet. Vault holds the request as a wrapping token until the quorum is in; the user is created when Ansible collects it.</p>
    <p v-else-if="intercepted" class="muted">Someone else collected the approved handshake first. The run noticed at once and revoked every lease on this tier's path, the other credential included.</p>
    <p v-else-if="expired" class="muted">Nobody said yes within the quorum time. Vault dropped the request; no PostgreSQL user was ever created.</p>
    <p v-else-if="run?.status === 'done'" class="muted">Ansible revoked the lease after the change. Nobody holds a database user for this tier now.</p>
    <p v-else class="muted">Nobody holds a database user for this tier right now.</p>
  </section>
</template>

<style scoped>
/* The life track: one stop per timestamp in the run file. */
.life { list-style: none; margin: 6px 0 14px; padding: 0; display: grid; grid-auto-columns: minmax(0, 1fr); grid-auto-flow: column; }
.stop { position: relative; display: flex; flex-direction: column; align-items: center; gap: 2px; text-align: center; font-size: 12px; }
.stop::before { content: ''; position: absolute; top: 6px; right: 50%; left: -50%; height: 2px; background: var(--vg-border-subtle); }
.stop:first-child::before { display: none; }
.stop--on::before { background: var(--vg-border-strong); }
.dot { position: relative; width: 14px; height: 14px; border-radius: 50%; border: 2px solid var(--vg-border-strong); background: var(--vg-bg-surface); }
.stop--on .dot { border-color: currentColor; background: currentColor; }
.stop--human { color: var(--hs-human); }
.stop--machine { color: var(--hs-machine); }
.stop--done { color: var(--hs-done); }
.stop--refusal { color: var(--hs-refusal); }
.stop:not(.stop--on) { color: var(--vg-text-dim); }
.stop--now .dot { box-shadow: 0 0 0 4px color-mix(in srgb, currentColor 18%, transparent); animation: now 1.6s ease-in-out infinite; }
@keyframes now { 50% { box-shadow: 0 0 0 7px color-mix(in srgb, currentColor 8%, transparent); } }
.lbl { font-weight: 700; margin-top: 4px; }
.t { color: var(--vg-text-muted); }

.user { font-size: 15px; font-weight: 700; margin: 0 0 8px; color: var(--vg-text-primary); }
.user--live { color: var(--hs-machine); }
/* The slots a credential would fill. Empty, they stay dashed outlines: the
   ghost of a user that does not exist. */
.slots { margin: 0 0 10px; display: grid; gap: 0; }
.slots > div { display: grid; grid-template-columns: 112px minmax(0, 1fr); gap: 10px; align-items: center; padding: 7px 0; border-top: 1px solid var(--vg-border-subtle); }
.slots > div:last-child { border-bottom: 1px solid var(--vg-border-subtle); }
dt { font-size: 12px; color: var(--vg-text-muted); }
dd { margin: 0; font-size: 13px; color: var(--vg-text-primary); overflow-wrap: anywhere; min-width: 0; }
.empty { display: inline-block; min-width: 96px; padding: 1px 8px; border: 1px dashed var(--vg-border-strong); border-radius: 6px; font-size: 12px; color: var(--vg-text-dim); }
.muted { color: var(--vg-text-secondary); margin: 0; }
.bar { height: 8px; border-radius: 6px; background: var(--vg-well); overflow: hidden; margin: 2px 0 4px; }
.bar span { display: block; height: 100%; background: var(--hs-machine); transform-origin: left; transition: transform 1s linear; }
</style>

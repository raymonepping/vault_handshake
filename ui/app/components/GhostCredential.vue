<!-- The ghost credential (D19): the short-lived PostgreSQL user, read from
     pg_roles, and its lease from Vault's lease lookup. "Not issued" while a
     held request waits: no user exists until the unwrap (probe Q4). -->
<script setup lang="ts">
const props = defineProps<{
  ghost: { username: string; group: string; sessions: number; lease: { ttl: number; expire_time: string } | null } | null;
  tier: number;
  status: string | null;
  view: 'eng' | 'exec';
}>();
const MAX = 300; // VHS_CRED_TTL: a tier credential's default lifetime
const pct = computed(() => (props.ghost?.lease ? Math.max(0, Math.min(100, (props.ghost.lease.ttl / MAX) * 100)) : 0));
</script>

<template>
  <section class="vg-card" aria-labelledby="ghost-title">
    <h2 id="ghost-title" class="vg-section-title">The ghost credential</h2>
    <template v-if="ghost">
      <p class="user hs-mono">{{ ghost.username }}</p>
      <p class="muted">
        Member of <code class="hs-mono">{{ ghost.group }}</code>, {{ ghost.sessions }} open {{ ghost.sessions === 1 ? 'session' : 'sessions' }}.
      </p>
      <div v-if="ghost.lease" class="bar" role="meter" :aria-valuenow="ghost.lease.ttl" aria-valuemin="0" :aria-valuemax="MAX" aria-label="Lease time left in seconds">
        <span :style="{ transform: `scaleX(${pct / 100})` }" />
      </div>
      <p v-if="ghost.lease" class="muted hs-num">{{ ghost.lease.ttl }} s left on the lease</p>
      <p class="muted">Dropped from PostgreSQL the moment Ansible revokes the lease.</p>
    </template>
    <template v-else-if="tier > 1 && status === 'held'">
      <p class="user">not issued</p>
      <p class="muted">No PostgreSQL user exists yet. Vault holds the request as a wrapping token until the quorum is in; the user is created when Ansible collects it.</p>
    </template>
    <template v-else>
      <p class="user">no credential</p>
      <p class="muted">Nobody holds a database user for this tier right now.</p>
    </template>
  </section>
</template>

<style scoped>
.user { font-size: 15px; font-weight: 700; margin: 4px 0 6px; color: var(--vg-text-primary); overflow-wrap: anywhere; }
.muted { color: var(--vg-text-secondary); margin: 0 0 8px; }
.bar { height: 10px; border-radius: 6px; background: var(--vg-well); overflow: hidden; margin: 8px 0 4px; }
.bar span { display: block; height: 100%; background: var(--hs-machine); transform-origin: left; transition: transform 1s linear; }
</style>

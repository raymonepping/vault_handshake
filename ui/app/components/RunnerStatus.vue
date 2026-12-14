<!-- What the runner on the Mac is doing: the make target, how long, and its
     last line (Engineer view). Each panel shows its own action's run, and for
     ten minutes after it ended; with others, also any other run going. -->
<script setup lang="ts">
const props = defineProps<{ runner: RunnerState | null; error: { action: string; message: string } | null; view: 'eng' | 'exec'; action: string; others?: boolean }>();
const run = computed(() => {
  const r = props.runner?.run;
  if (!r) return null;
  if (r.action !== props.action) return props.others && r.state === 'running' ? r : null;
  return r.state === 'running' || Date.now() - (Date.parse(r.started_at) + r.duration_ms) < 600_000 ? r : null;
});
const err = computed(() => (props.error?.action === props.action ? props.error.message : ''));
const secs = computed(() => Math.round((run.value?.duration_ms ?? 0) / 1000));
const last = computed(() => run.value?.lines.filter((l) => l.trim()).at(-1) ?? '');
const waitsForBrowser = computed(() => run.value?.state === 'running' && run.value.lines.some((l) => l.startsWith('login: your browser opens')));
const said = computed(() => {
  const r = run.value;
  if (!r) return '';
  if (r.state === 'running') return `make ${r.action} is running on the Mac, ${secs.value} s`;
  if (r.state === 'succeeded') return `make ${r.action} finished in ${secs.value} s`;
  if (r.state === 'timed-out') return `make ${r.action} ran too long and was stopped`;
  return `make ${r.action} failed (exit ${r.exit_code ?? 'none'})`;
});
</script>

<template>
  <div v-if="err" class="inline-notice error" role="alert">{{ err }}</div>
  <div v-else-if="run" class="inline-notice status" :class="{ error: ['failed', 'timed-out'].includes(run.state), running: run.state === 'running' }" role="status">
    <span class="line">
      <i v-if="run.state === 'running'" class="vg-live-dot" aria-hidden="true" />
      <strong class="hs-num">{{ said }}</strong>
      <span v-if="waitsForBrowser">: sign in as {{ runner?.requester }} in the browser window that opened.</span>
    </span>
    <code v-if="view === 'eng' && last" class="hs-mono last">{{ last }}</code>
  </div>
</template>

<style scoped>
/* .inline-notice.status: the page's own .inline-notice rule (centred) also
   reaches this slot content. */
.inline-notice.status { display: flex; flex-direction: column; align-items: flex-start; justify-content: flex-start; gap: 4px; margin: 0 0 12px; }
.line { display: inline-flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.last { font-size: 12px; color: var(--vg-text-secondary); overflow-wrap: anywhere; }
.error .last { color: inherit; }
/* A run in flight is a machine action (blue); a finished one is done (green). */
.running { background: color-mix(in srgb, var(--vg-hue-blue) 10%, transparent); color: var(--hs-machine); border-color: color-mix(in srgb, var(--vg-hue-blue) 30%, transparent); }
</style>

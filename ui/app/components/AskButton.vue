<!-- An Ask button: starts make <action> on the Mac through the runner, as the
     requester. Hidden without a runner (the empty states name the make
     target); disabled, with the reason, for anyone but the requester. -->
<script setup lang="ts">
const props = defineProps<{ runner: RunnerState | null; busy: boolean; action: string; label: string; view: 'eng' | 'exec' }>();
defineEmits<{ ask: [action: string] }>();
const why = computed(() => (props.runner && !props.runner.may_ask ? `Only ${props.runner.requester} asks: the run uses their own hand.` : ''));
</script>

<template>
  <span v-if="runner?.available" class="ask">
    <button
      type="button"
      class="primary-button"
      :disabled="busy || !runner.may_ask"
      :title="why || `Runs make ${action} on the Mac`"
      @click="$emit('ask', action)"
    >
      {{ label }}<span v-if="view === 'eng'" class="hs-mono cmd">make {{ action }}</span>
    </button>
    <span v-if="why" class="why">{{ why }}</span>
  </span>
</template>

<style scoped>
.ask { display: inline-flex; align-items: center; gap: 10px; flex-wrap: wrap; }
.cmd { margin-left: 8px; color: color-mix(in srgb, currentColor 78%, transparent); font-size: 12px; }
.why { font-size: 12px; color: var(--vg-text-muted); }
</style>

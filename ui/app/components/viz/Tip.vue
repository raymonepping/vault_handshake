<!-- The tooltip: the value leads, the series name follows. Text only. -->
<script setup lang="ts">
defineProps<{ tip: VizTipData | null }>();
</script>

<template>
  <div v-if="tip" class="viz-tip" :style="{ left: `${tip.x}%`, top: 0 }" role="status">
    <div class="viz-tip__title">{{ tip.title }}</div>
    <div v-for="r in tip.rows" :key="r.label" class="viz-tip__row">
      <span class="viz-key viz-key--line" :style="{ '--c': r.color }" aria-hidden="true" />
      <strong>{{ r.value }}</strong>
      <span>{{ r.label }}</span>
    </div>
  </div>
</template>

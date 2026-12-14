<!-- A legend for two or more series: the mark beside the text, never coloured text. -->
<script setup lang="ts">
defineProps<{ items: (VizSeries & { value?: string | number })[] | undefined; shape?: 'rect' | 'line' }>();
</script>

<template>
  <ul v-if="items && items.length >= 2" class="viz-legend" aria-label="Legend">
    <li v-for="s in items" :key="s.key">
      <span class="viz-key" :class="`viz-key--${shape ?? 'rect'}`" :style="{ '--c': s.color }" aria-hidden="true" />
      {{ s.label }}
      <strong v-if="s.value !== undefined" class="viz-legend__value">{{ s.value }}</strong>
    </li>
  </ul>
</template>

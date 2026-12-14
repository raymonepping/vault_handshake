<!-- Sign-in state first, then the event stream for the whole session. -->
<script setup lang="ts">
onMounted(async () => {
  const me = await loadMe();
  if (me) connectEvents();
});
</script>

<template>
  <NuxtLayout><NuxtPage /></NuxtLayout>
</template>

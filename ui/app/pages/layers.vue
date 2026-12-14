<!-- Who owns what: Terraform's state, Ansible's phases, Make's targets, as
     make layers recorded them. -->
<script setup lang="ts">
const { data: layers, error } = usePoll<any>(() => '/api/layers', 10000);
</script>

<template>
  <div class="page">
    <section class="vg-hero" aria-labelledby="layers-title">
      <h1 id="layers-title">Who owns what</h1>
      <p>{{ layers?.split ?? 'Terraform builds the house. Ansible decorates it. Vault keeps the keys. Make is the front door.' }}</p>
    </section>
    <p v-if="error" class="state-error">{{ error }}</p>
    <div v-else-if="layers" class="cols">
      <section v-for="(items, root) in layers.terraform" :key="root" class="vg-card" :aria-labelledby="`tf-${root}`">
        <h2 :id="`tf-${root}`" class="vg-section-title">Terraform · {{ root }}</h2>
        <ul class="items"><li v-for="i in items" :key="i" class="hs-mono">{{ i }}</li></ul>
      </section>
      <section class="vg-card" aria-labelledby="ansible-title">
        <h2 id="ansible-title" class="vg-section-title">Ansible phases</h2>
        <ul class="items"><li v-for="p in layers.ansible" :key="p" class="hs-mono">{{ p }}</li></ul>
        <h2 class="vg-section-title">Make phases</h2>
        <ul class="items"><li v-for="p in layers.make" :key="p" class="hs-mono">{{ p }}</li></ul>
      </section>
      <section class="vg-card" aria-labelledby="vault-title">
        <h2 id="vault-title" class="vg-section-title">Vault</h2>
        <ul class="items"><li v-for="v in layers.vault" :key="v">{{ v }}</li></ul>
        <p class="muted">Recorded {{ layers.at }}.</p>
      </section>
    </div>
  </div>
</template>

<style scoped>
.page { display: flex; flex-direction: column; gap: 16px; }
.vg-hero h1 { margin: 0 0 6px; }
.vg-hero p { margin: 0; color: var(--vg-text-secondary); }
.cols { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 16px; }
.items { margin: 0 0 12px; padding-left: 18px; color: var(--vg-text-primary); font-size: 13px; line-height: 1.7; overflow-wrap: anywhere; }
.muted { color: var(--vg-text-muted); font-size: 13px; }
</style>

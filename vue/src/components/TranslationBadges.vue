<template>
  <span class="tr-badges" :title="title">
    <template v-if="codes.length">
      <span v-for="c in codes" :key="c" class="tr-chip">{{ c.toUpperCase() }}</span>
    </template>
    <span v-else class="tr-none">—</span>
  </span>
</template>

<script setup>
import { computed } from 'vue'
import { LANGS, translatedLangs } from '../utils/i18nFields.js'

const props = defineProps({
  // One or more stored translation maps (e.g. [nameI18n, descriptionI18n]);
  // a language counts once any of them has it.
  value: { type: [Object, Array], default: null },
})

const codes = computed(() => {
  const maps = Array.isArray(props.value) ? props.value : [props.value]
  const have = new Set(maps.flatMap(m => translatedLangs(m)))
  return LANGS.map(l => l.code).filter(c => have.has(c))
})

const title = computed(() => {
  const missing = LANGS.filter(l => !codes.value.includes(l.code)).map(l => l.label)
  return missing.length ? `Missing: ${missing.join(', ')}` : 'All translations present'
})
</script>

<style scoped>
.tr-badges { display: inline-flex; gap: 4px; flex-wrap: wrap; align-items: center; }
.tr-chip {
  display: inline-block; padding: 1px 6px; border-radius: 5px;
  background: #eef2ff; color: #4338ca; font-size: 10px; font-weight: 700; letter-spacing: .4px;
}
.tr-none { color: #9ca3af; font-size: 13px; }
</style>

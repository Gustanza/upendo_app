<template>
  <fieldset class="tr-fields">
    <legend class="tr-legend">{{ title }}</legend>
    <p class="tr-hint">{{ hint }}</p>
    <div v-for="lang in LANGS" :key="lang.code" class="tr-row">
      <label class="tr-label" :for="`${uid}-${lang.code}`">
        {{ lang.label }} <span class="tr-code">({{ lang.code }})</span>
      </label>
      <textarea
        v-if="multiline"
        :id="`${uid}-${lang.code}`"
        class="tr-input tr-textarea"
        rows="2"
        :value="modelValue?.[lang.code] ?? ''"
        :placeholder="placeholder"
        @input="update(lang.code, $event.target.value)"
      />
      <input
        v-else
        :id="`${uid}-${lang.code}`"
        class="tr-input"
        type="text"
        :value="modelValue?.[lang.code] ?? ''"
        :placeholder="placeholder"
        @input="update(lang.code, $event.target.value)"
      />
    </div>
  </fieldset>
</template>

<script setup>
import { useId } from 'vue'
import { LANGS, emptyI18n } from '../utils/i18nFields.js'

const props = defineProps({
  // { sw, en, fr } strings — see utils/i18nFields.js
  modelValue:  { type: Object, default: () => emptyI18n() },
  title:       { type: String, default: 'Translations (optional)' },
  hint:        { type: String, default: 'Shown to app users using that language. Empty = falls back to the main name.' },
  placeholder: { type: String, default: '' },
  multiline:   { type: Boolean, default: false },
})
const emit = defineEmits(['update:modelValue'])
const uid = useId()

function update(code, value) {
  emit('update:modelValue', { ...emptyI18n(), ...props.modelValue, [code]: value })
}
</script>

<style scoped>
.tr-fields {
  margin: 0;
  padding: 10px 14px 12px;
  border: 1px dashed #e5e7eb;
  border-radius: 10px;
  background: #fafbfc;
  display: flex;
  flex-direction: column;
  gap: 8px;
  min-width: 0;
}
.tr-legend { padding: 0 6px; font-size: 12px; font-weight: 600; color: #374151; }
.tr-hint { margin: 0; font-size: 12px; color: #6b7280; }
.tr-row {
  display: grid;
  grid-template-columns: 110px 1fr;
  align-items: start;
  gap: 10px;
}
.tr-label { font-size: 12px; font-weight: 600; color: #374151; padding-top: 8px; }
.tr-code { font-weight: 400; color: #9ca3af; }
.tr-input {
  border: 1.5px solid #e5e7eb;
  border-radius: 8px;
  padding: 7px 10px;
  font-size: 13px;
  font-family: inherit;
  color: #1a1d2e;
  background: #fff;
  outline: none;
  width: 100%;
  box-sizing: border-box;
  transition: border-color .15s;
}
.tr-input:focus { border-color: #8b2942; }
.tr-textarea { resize: vertical; min-height: 52px; }
</style>

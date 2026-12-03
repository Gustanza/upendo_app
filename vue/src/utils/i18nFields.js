import { deleteField } from 'firebase/firestore'

// Optional per-language translations stored next to a base field, e.g.
//   name: 'Afya', nameI18n: { sw: 'Afya', en: 'Health', fr: 'Santé' }
// The mobile app shows the entry matching the user's UI language and falls
// back to the base field when it's missing.
export const LANGS = [
  { code: 'sw', label: 'Kiswahili' },
  { code: 'en', label: 'English' },
  { code: 'fr', label: 'Français' },
]

export const LANG_CODES = LANGS.map(l => l.code)

/** A blank form value: every language present, all empty strings. */
export function emptyI18n() {
  return Object.fromEntries(LANG_CODES.map(c => [c, '']))
}

/** Form value from a Firestore field — drops unknown codes and non-strings. */
export function i18nFromDoc(value) {
  const out = emptyI18n()
  if (!value || typeof value !== 'object' || Array.isArray(value)) return out
  for (const c of LANG_CODES) {
    if (typeof value[c] === 'string') out[c] = value[c]
  }
  return out
}

/** Trimmed, non-blank known-language values, or null when nothing is left. */
export function cleanI18n(obj) {
  if (!obj || typeof obj !== 'object' || Array.isArray(obj)) return null
  const out = {}
  for (const c of LANG_CODES) {
    const v = obj[c]
    if (typeof v !== 'string') continue
    const t = v.trim()
    if (t) out[c] = t
  }
  return Object.keys(out).length ? out : null
}

/**
 * The part of a Firestore write payload for one translation field.
 * - something to store → { [field]: cleaned }
 * - empty on update    → { [field]: deleteField() } (no stale translations)
 * - empty on create    → {}
 */
export function i18nPayload(fieldName, obj, isUpdate) {
  const cleaned = cleanI18n(obj)
  if (cleaned) return { [fieldName]: cleaned }
  return isUpdate ? { [fieldName]: deleteField() } : {}
}

/** Language codes that have a stored translation (for list badges). */
export function translatedLangs(value) {
  const cleaned = cleanI18n(value)
  return cleaned ? LANG_CODES.filter(c => c in cleaned) : []
}

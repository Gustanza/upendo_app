import { describe, it, expect } from 'vitest'
import { deleteField } from 'firebase/firestore'
import { LANGS, emptyI18n, i18nFromDoc, cleanI18n, i18nPayload, translatedLangs } from './i18nFields.js'

describe('LANGS / emptyI18n', () => {
  it('lists sw, en, fr in order', () => {
    expect(LANGS.map(l => l.code)).toEqual(['sw', 'en', 'fr'])
  })
  it('returns a fresh blank object each time', () => {
    const a = emptyI18n()
    expect(a).toEqual({ sw: '', en: '', fr: '' })
    a.sw = 'x'
    expect(emptyI18n().sw).toBe('')
  })
})

describe('cleanI18n', () => {
  it('trims values', () => {
    expect(cleanI18n({ sw: '  Afya ', en: 'Health\n' })).toEqual({ sw: 'Afya', en: 'Health' })
  })
  it('drops blank and whitespace-only values', () => {
    expect(cleanI18n({ sw: 'Afya', en: '', fr: '   ' })).toEqual({ sw: 'Afya' })
  })
  it('drops unknown language codes', () => {
    expect(cleanI18n({ sw: 'Afya', de: 'Gesundheit', xx: 'y' })).toEqual({ sw: 'Afya' })
  })
  it('drops non-string values', () => {
    expect(cleanI18n({ sw: 5, en: null, fr: { a: 1 } })).toBeNull()
    expect(cleanI18n({ sw: ['a'], en: true, fr: 'Santé' })).toEqual({ fr: 'Santé' })
  })
  it('returns null when nothing is left', () => {
    expect(cleanI18n({ sw: '', en: ' ', fr: '' })).toBeNull()
    expect(cleanI18n({})).toBeNull()
    expect(cleanI18n(null)).toBeNull()
    expect(cleanI18n(undefined)).toBeNull()
    expect(cleanI18n('Afya')).toBeNull()
    expect(cleanI18n(['Afya'])).toBeNull()
  })
})

describe('i18nFromDoc', () => {
  it('handles null / undefined', () => {
    expect(i18nFromDoc(null)).toEqual({ sw: '', en: '', fr: '' })
    expect(i18nFromDoc(undefined)).toEqual({ sw: '', en: '', fr: '' })
  })
  it('handles non-objects', () => {
    expect(i18nFromDoc('Afya')).toEqual({ sw: '', en: '', fr: '' })
    expect(i18nFromDoc(42)).toEqual({ sw: '', en: '', fr: '' })
    expect(i18nFromDoc(['Afya'])).toEqual({ sw: '', en: '', fr: '' })
  })
  it('fills partial values and leaves the rest blank', () => {
    expect(i18nFromDoc({ en: 'Health' })).toEqual({ sw: '', en: 'Health', fr: '' })
  })
  it('ignores junk values and unknown codes', () => {
    expect(i18nFromDoc({ sw: 1, en: null, fr: 'Santé', de: 'Gesundheit' }))
      .toEqual({ sw: '', en: '', fr: 'Santé' })
  })
})

describe('i18nPayload', () => {
  it('create + empty → {}', () => {
    expect(i18nPayload('nameI18n', { sw: '', en: ' ', fr: '' }, false)).toEqual({})
    expect(i18nPayload('nameI18n', null, false)).toEqual({})
  })
  it('create + filled → cleaned map', () => {
    expect(i18nPayload('nameI18n', { sw: ' Afya ', en: '', fr: 'Santé' }, false))
      .toEqual({ nameI18n: { sw: 'Afya', fr: 'Santé' } })
  })
  it('update + empty → deleteField() sentinel', () => {
    const p = i18nPayload('descriptionI18n', emptyI18n(), true)
    expect(Object.keys(p)).toEqual(['descriptionI18n'])
    expect(p.descriptionI18n.isEqual(deleteField())).toBe(true)
  })
  it('update + filled → cleaned map', () => {
    expect(i18nPayload('nameI18n', { en: 'Health ' }, true)).toEqual({ nameI18n: { en: 'Health' } })
  })
})

describe('translatedLangs', () => {
  it('lists codes with non-blank values in LANGS order', () => {
    expect(translatedLangs({ fr: 'Santé', sw: 'Afya', en: ' ' })).toEqual(['sw', 'fr'])
    expect(translatedLangs(undefined)).toEqual([])
  })
})

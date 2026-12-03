import { describe, it, expect } from 'vitest'
import { deleteField } from 'firebase/firestore'
import {
  naturalCompare, sortPostGroups, moveItem, orderUpdates, nextOrder, cleanPostIds,
  buildPostMembership, diffPostIds, buildGroupFields, categoryLabel, filterPosts,
  DEFAULT_ICON, DEFAULT_COLOR,
} from './postGroups.js'

const STAMP = { __stamp: true } // stands in for serverTimestamp()

describe('naturalCompare / sortPostGroups', () => {
  it('compares numbers by value, case-insensitively', () => {
    expect(naturalCompare('2. X', '10. X')).toBeLessThan(0)
    expect(naturalCompare('apple', 'Banana')).toBeLessThan(0)
    expect(naturalCompare('ABC', 'abc')).toBe(0)
  })

  it('ordered groups first ascending, then unordered by natural name, then id', () => {
    const sorted = sortPostGroups([
      { id: 'a', name: '10. Faith' },
      { id: 'b', name: '2. Family' },
      { id: 'c', name: 'Zeta', order: 30 },
      { id: 'd', name: 'Beta', order: 10 },
      { id: 'e', name: 'Alpha', order: 10 },
      { id: 'g', name: 'Same' },
      { id: 'f', name: 'same' },
      { id: 'h', name: 'NaN order', order: NaN },
    ])
    expect(sorted.map(g => g.id)).toEqual(['e', 'd', 'c', 'b', 'a', 'h', 'f', 'g'])
  })

  it('does not mutate its input', () => {
    const input = [{ id: 'b', order: 2 }, { id: 'a', order: 1 }]
    sortPostGroups(input)
    expect(input.map(g => g.id)).toEqual(['b', 'a'])
  })
})

describe('moveItem / orderUpdates / nextOrder', () => {
  it('moves up and down, ignores moves past either end', () => {
    expect(moveItem(['a', 'b', 'c'], 2, -1)).toEqual(['a', 'c', 'b'])
    expect(moveItem(['a', 'b', 'c'], 0, 1)).toEqual(['b', 'a', 'c'])
    expect(moveItem(['a', 'b', 'c'], 0, -1)).toEqual(['a', 'b', 'c'])
    expect(moveItem(['a', 'b', 'c'], 2, 1)).toEqual(['a', 'b', 'c'])
  })

  it('returns a copy', () => {
    const list = ['a', 'b']
    expect(moveItem(list, 0, 1)).not.toBe(list)
    expect(list).toEqual(['a', 'b'])
  })

  it('numbers orders 10, 20, 30', () => {
    expect(orderUpdates(['x', 'y', 'z'])).toEqual([
      { id: 'x', order: 10 }, { id: 'y', order: 20 }, { id: 'z', order: 30 },
    ])
  })

  it('places a new group after the last ordered one', () => {
    expect(nextOrder([])).toBe(10)
    expect(nextOrder([{ order: 10 }, { order: 40 }, {}])).toBe(50)
  })
})

describe('cleanPostIds', () => {
  it('keeps order, drops duplicates, blanks and non-strings', () => {
    expect(cleanPostIds(['b', 'a', 'b', '', '  ', 3, null, 'c'])).toEqual(['b', 'a', 'c'])
    expect(cleanPostIds(undefined)).toEqual([])
  })
})

describe('buildPostMembership', () => {
  const t1 = { seconds: 1 }
  const t2 = { seconds: 2 }

  it('new group: every post is stamped, postIds keep the chosen order', () => {
    expect(buildPostMembership(['p3', 'p1', 'p2'], [], {}, STAMP)).toEqual({
      postIds: ['p3', 'p1', 'p2'],
      postAddedAt: { p3: STAMP, p1: STAMP, p2: STAMP },
    })
  })

  it('edit: kept posts keep their time, new posts are stamped, removed posts are dropped', () => {
    const result = buildPostMembership(
      ['p2', 'pNew', 'p1'],          // reordered, p3 removed, pNew added
      ['p1', 'p2', 'p3'],
      { p1: t1, p2: t2, p3: t1 },
      STAMP,
    )
    expect(result.postIds).toEqual(['p2', 'pNew', 'p1'])
    expect(result.postAddedAt).toEqual({ p2: t2, pNew: STAMP, p1: t1 })
    expect('p3' in result.postAddedAt).toBe(false)
  })

  it('a post already in the group without a stored time is not treated as new', () => {
    expect(buildPostMembership(['legacy', 'p'], ['legacy'], undefined, STAMP).postAddedAt)
      .toEqual({ p: STAMP })
  })

  it('re-adding a removed post stamps it again; duplicates collapse', () => {
    expect(buildPostMembership(['p1', 'p1'], [], { p1: t1 }, STAMP)).toEqual({
      postIds: ['p1'], postAddedAt: { p1: t1 },
    })
    // previousAddedAt is from the stored doc, where a removed post has no entry.
    expect(buildPostMembership(['p9'], ['p1'], { p1: t1 }, STAMP).postAddedAt).toEqual({ p9: STAMP })
  })
})

describe('diffPostIds', () => {
  it('lists added and removed ids', () => {
    expect(diffPostIds(['a', 'b', 'c'], ['c', 'd', 'a'])).toEqual({ added: ['d'], removed: ['b'] })
    expect(diffPostIds(undefined, ['a'])).toEqual({ added: ['a'], removed: [] })
  })
})

describe('buildGroupFields', () => {
  const form = {
    name: '  Ndoa ', nameI18n: { sw: '', en: ' Marriage ', fr: '' },
    description: ' About marriage ', descriptionI18n: { sw: '', en: '', fr: '' },
    iconCode: 0xe87d, colorHex: 0xFF8B2942, coverUrl: '', order: 20, isActive: true,
  }

  it('create: trims, omits empty optional fields', () => {
    expect(buildGroupFields(form, false)).toEqual({
      name: 'Ndoa', nameI18n: { en: 'Marriage' }, description: 'About marriage',
      iconCode: 0xe87d, colorHex: 0xFF8B2942, order: 20, isActive: true,
    })
  })

  it('update: cleared optional fields are deleted', () => {
    const out = buildGroupFields({ ...form, description: '  ' }, true)
    expect(out.description).toEqual(deleteField())
    expect(out.descriptionI18n).toEqual(deleteField())
    expect(out.coverUrl).toEqual(deleteField())
    expect(out.nameI18n).toEqual({ en: 'Marriage' })
  })

  it('blank order = no order: omitted on create, deleted on update — never 0 (which sorts first)', () => {
    const created = buildGroupFields({ name: 'X', order: '' }, false)
    expect('order' in created).toBe(false)
    expect(buildGroupFields({ name: 'X', order: null }, false)).not.toHaveProperty('order')
    expect(buildGroupFields({ name: 'X', order: '' }, true).order).toEqual(deleteField())
    expect(buildGroupFields({ name: 'X', order: undefined }, true).order).toEqual(deleteField())
    expect(buildGroupFields({ name: 'X', order: 0 }, true).order).toBe(0) // an explicit 0 is kept
    // The saved group then sorts after the ordered ones, as in the app.
    expect(sortPostGroups([{ id: 'b', name: 'B' }, { id: 'a', name: 'A', order: 10 }]).map(g => g.id)).toEqual(['a', 'b'])
  })

  it('defaults: icon/colour defaults, inactive only when false', () => {
    const out = buildGroupFields({ name: 'X', order: '', iconCode: undefined, colorHex: null, isActive: undefined }, false)
    expect(out.iconCode).toBe(DEFAULT_ICON)
    expect(out.colorHex).toBe(DEFAULT_COLOR)
    expect(out.isActive).toBe(true)
    expect(buildGroupFields({ name: 'X', isActive: false, order: 7.9 }, false)).toMatchObject({ isActive: false, order: 7 })
  })

  it('keeps a cover URL', () => {
    expect(buildGroupFields({ ...form, coverUrl: ' https://x/y.png ' }, true).coverUrl).toBe('https://x/y.png')
  })
})

describe('categoryLabel / filterPosts', () => {
  const cats = new Map([
    ['main', { name: 'Ndoa' }],
    ['sub', { name: 'Mawasiliano', parentId: 'main' }],
  ])

  it('labels mains, subs and unknown categories', () => {
    expect(categoryLabel('main', cats)).toBe('Ndoa')
    expect(categoryLabel('sub', cats)).toBe('Ndoa › Mawasiliano')
    expect(categoryLabel('gone', cats)).toBe('')
    expect(categoryLabel(undefined, cats)).toBe('')
  })

  it('filters by title or category label, case-insensitively', () => {
    const posts = [
      { id: '1', title: 'Love languages', category_id: 'sub' },
      { id: '2', title: 'Budgeting', category_id: 'main' },
      { id: '3', title: 'Other' },
    ]
    const labelOf = p => categoryLabel(p.category_id, cats)
    expect(filterPosts(posts, 'LOVE', labelOf).map(p => p.id)).toEqual(['1'])
    expect(filterPosts(posts, 'ndoa', labelOf).map(p => p.id)).toEqual(['1', '2'])
    expect(filterPosts(posts, '  ', labelOf)).toBe(posts)
  })
})

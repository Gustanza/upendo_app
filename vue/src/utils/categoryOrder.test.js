import { describe, it, expect } from 'vitest'
import {
  naturalCompare, orderOf, compareByDisplayOrder, sortByDisplayOrder, sortByName,
  moveItem, orderUpdates, parseOrderInput, applyDraftOrder, ORDER_STEP,
  hierarchicalCategoryList,
} from './categoryOrder.js'

const ids = (list) => list.map((c) => c.id)

describe('naturalCompare', () => {
  it('compares digit runs by value', () => {
    expect(naturalCompare('2. Faith', '10. Family')).toBe(-1)
    expect(naturalCompare('10. Family', '2. Faith')).toBe(1)
    expect(naturalCompare('Part 9', 'part 10')).toBe(-1)
    expect(naturalCompare('v1.2', 'v1.10')).toBe(-1)
  })

  it('is case-insensitive and ignores surrounding whitespace', () => {
    expect(naturalCompare('apple', 'APPLE')).toBe(0)
    expect(naturalCompare('  Apple ', 'apple')).toBe(0)
    expect(naturalCompare('apple', 'Banana')).toBe(-1)
  })

  it('ignores leading zeros and handles huge numbers', () => {
    expect(naturalCompare('007', '7')).toBe(0)
    expect(naturalCompare('008', '7')).toBe(1)
    expect(naturalCompare('99999999999999999999999', '100000000000000000000000')).toBe(-1)
  })

  it('sorts a shorter prefix first; tolerates null/undefined', () => {
    expect(naturalCompare('Health', 'Health & Wellness')).toBe(-1)
    expect(naturalCompare('', '')).toBe(0)
    expect(naturalCompare(null, 'a')).toBe(-1)
    expect(naturalCompare(undefined, undefined)).toBe(0)
  })

  it('numbered names with emojis sort by number (client example)', () => {
    const names = [
      '4. 💍 Marriage', '14. 📱 Relationships and Social Media', '6. Parenting', '15. Work',
      '13. School', '24. Self care', '5. Love', '1. Faith',
    ].sort(naturalCompare)
    expect(names.map((n) => n.split('.')[0])).toEqual(['1', '4', '5', '6', '13', '14', '15', '24'])
  })

  it('digits before letters before emoji-led names', () => {
    expect(['💍 Marriage', 'Apple', '3. Three'].sort(naturalCompare)).toEqual(['3. Three', 'Apple', '💍 Marriage'])
  })

  it('is antisymmetric', () => {
    const s = ['a2', 'a10', 'A2b', 'a02', '10', '9', '', 'b', '💍', 'é']
    for (const a of s) for (const b of s) expect(naturalCompare(a, b)).toBe(-naturalCompare(b, a) || 0)
  })
})

describe('orderOf', () => {
  it('accepts finite numbers only', () => {
    expect(orderOf({ order: 10 })).toBe(10)
    expect(orderOf({ order: 2.7 })).toBe(2)
    expect(orderOf({ order: 0 })).toBe(0)
    expect(orderOf({})).toBe(null)
    expect(orderOf({ order: '10' })).toBe(null)
    expect(orderOf({ order: NaN })).toBe(null)
    expect(orderOf({ order: Infinity })).toBe(null)
    expect(orderOf(null)).toBe(null)
  })
})

describe('sortByDisplayOrder', () => {
  it('ordered first (ascending), then unordered by natural name, ties by id', () => {
    const list = [
      { id: 'x', name: '10. Ten' },
      { id: 'y', name: 'Zed', order: 20 },
      { id: 'z', name: 'Alpha', order: 10 },
      { id: 'w', name: '2. Two' },
      { id: 'b', name: 'same', order: 20 },
      { id: 'a', name: 'Same', order: 20 },
    ]
    expect(ids(sortByDisplayOrder(list))).toEqual(['z', 'a', 'b', 'y', 'w', 'x'])
    expect(ids(list)[0]).toBe('x') // input untouched
  })

  it('uses a custom name picker', () => {
    const list = [{ id: 'a', label: 'B' }, { id: 'b', label: 'A' }]
    expect(ids(sortByDisplayOrder(list, (c) => c.label))).toEqual(['b', 'a'])
  })

  it('handles empty / missing input', () => {
    expect(sortByDisplayOrder(undefined)).toEqual([])
    expect(compareByDisplayOrder({ id: 'a', order: 1 }, { id: 'b' })).toBe(-1)
    expect(compareByDisplayOrder({ id: 'a' }, { id: 'b', order: 1 })).toBe(1)
  })

  it('sortByName ignores order', () => {
    expect(ids(sortByName([{ id: 'b', name: '10. B', order: 1 }, { id: 'a', name: '2. A', order: 9 }]))).toEqual(['a', 'b'])
  })
})

describe('moveItem', () => {
  const list = ['a', 'b', 'c', 'd']
  it('moves up and down without mutating', () => {
    expect(moveItem(list, 2, -1)).toEqual(['a', 'c', 'b', 'd'])
    expect(moveItem(list, 0, 1)).toEqual(['b', 'a', 'c', 'd'])
    expect(list).toEqual(['a', 'b', 'c', 'd'])
  })
  it('clamps at the ends and ignores bad indexes', () => {
    expect(moveItem(list, 0, -1)).toEqual(list)
    expect(moveItem(list, 3, 1)).toEqual(list)
    expect(moveItem(list, 9, -1)).toEqual(list)
    expect(moveItem(list, 1, 10)).toEqual(['a', 'c', 'd', 'b'])
  })
})

describe('orderUpdates', () => {
  it('assigns 10, 20, 30 … and returns only changed items', () => {
    const list = [{ id: 'a', order: 10 }, { id: 'b' }, { id: 'c', order: 5 }, { id: 'd', order: 40 }]
    expect(orderUpdates(list)).toEqual([{ id: 'b', order: 20 }, { id: 'c', order: 30 }])
    expect(ORDER_STEP).toBe(10)
  })
  it('an already-saved list writes nothing', () => {
    expect(orderUpdates([{ id: 'a', order: 10 }, { id: 'b', order: 20 }])).toEqual([])
    expect(orderUpdates([])).toEqual([])
  })
})

describe('parseOrderInput', () => {
  it('empty means no order', () => {
    expect(parseOrderInput('')).toBe(null)
    expect(parseOrderInput('   ')).toBe(null)
    expect(parseOrderInput(null)).toBe(null)
    expect(parseOrderInput(undefined)).toBe(null)
  })
  it('numbers and numeric strings → integers', () => {
    expect(parseOrderInput(30)).toBe(30)
    expect(parseOrderInput('30')).toBe(30)
    expect(parseOrderInput(' -5 ')).toBe(-5)
    expect(parseOrderInput('12.9')).toBe(12)
    expect(parseOrderInput(0)).toBe(0)
  })
  it('anything else is invalid (NaN)', () => {
    expect(parseOrderInput('abc')).toBeNaN()
    expect(parseOrderInput('1e3')).toBeNaN()
    expect(parseOrderInput(Infinity)).toBeNaN()
  })
})

describe('applyDraftOrder', () => {
  const live = [{ id: 'a' }, { id: 'b' }, { id: 'c' }]
  it('no draft → live list', () => {
    expect(applyDraftOrder(live, null)).toBe(live)
  })
  it('keeps the draft order, drops deleted, appends new', () => {
    expect(ids(applyDraftOrder(live, ['c', 'gone', 'a']))).toEqual(['c', 'a', 'b'])
  })
})

describe('hierarchicalCategoryList', () => {
  const cats = [
    { id: 'm10', name: '10. Family', groupId: 'g1' },
    { id: 'm2', name: '2. Faith', groupId: 'g1' },
    { id: 'm4', name: '4. 💍 Marriage', groupId: 'g2', order: 20 },
    { id: 'm14', name: '14. 📱 Relationships', groupId: 'g2', order: 10 },
    { id: 'u1', name: 'Ungrouped' },
    { id: 's10', name: '10. Sub', parentId: 'm2' },
    { id: 's2', name: '2. Sub', parentId: 'm2' },
    { id: 's1', name: '1. Sub', parentId: 'm2', order: 50 },
    { id: 'orphan', name: 'Orphan', parentId: 'gone' },
  ]

  it('without groups: mains by natural name (not 10 < 2), each followed by its subs in display order', () => {
    expect(ids(hierarchicalCategoryList(cats))).toEqual([
      'm2', 's1', 's2', 's10', 'm4', 'm10', 'm14', 'u1', 'orphan',
    ])
  })

  it('with groups: group order, then each group\'s mains by display order, then ungrouped', () => {
    const groups = [{ id: 'g1', name: 'B', order: 2 }, { id: 'g2', name: 'A', order: 1 }]
    expect(ids(hierarchicalCategoryList(cats, groups))).toEqual([
      'm14', 'm4', 'm2', 's1', 's2', 's10', 'm10', 'u1', 'orphan',
    ])
  })

  it('handles empty input', () => {
    expect(hierarchicalCategoryList(undefined)).toEqual([])
    expect(hierarchicalCategoryList([], [])).toEqual([])
  })
})

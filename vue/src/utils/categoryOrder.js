// Display order of categories inside one list — the main categories of a
// category group, the ungrouped main categories, or the subcategories of a
// main category. Mirrors the app's lib/utils/category_order.dart so the
// dashboard shows lists exactly as users see them:
//   1. categories WITH a numeric `order` first, ascending;
//   2. then those without one;
//   3. ties by natural, case-insensitive name ("2. X" before "10. X");
//   4. then by id, so the result is deterministic.
// (The dashboard names things by their base `name`; the app uses the
// translation for the user's language, which normally sorts the same way
// because admins number names identically in every language.)

const isDigit = (code) => code >= 48 && code <= 57

/**
 * Natural, case-insensitive comparison: runs of ASCII digits compare by
 * numeric value (leading zeros ignored, no overflow), everything else by
 * UTF-16 code unit after lower-casing. Same results as the Dart version.
 */
export function naturalCompare(a, b) {
  const x = String(a ?? '').trim().toLowerCase()
  const y = String(b ?? '').trim().toLowerCase()
  let i = 0
  let j = 0
  while (i < x.length && j < y.length) {
    const cx = x.charCodeAt(i)
    const cy = y.charCodeAt(j)
    if (isDigit(cx) && isDigit(cy)) {
      let xEnd = i
      while (xEnd < x.length && isDigit(x.charCodeAt(xEnd))) xEnd++
      let yEnd = j
      while (yEnd < y.length && isDigit(y.charCodeAt(yEnd))) yEnd++
      let xStart = i
      while (xStart < xEnd - 1 && x.charCodeAt(xStart) === 48) xStart++
      let yStart = j
      while (yStart < yEnd - 1 && y.charCodeAt(yStart) === 48) yStart++
      const lenDiff = (xEnd - xStart) - (yEnd - yStart)
      if (lenDiff !== 0) return Math.sign(lenDiff)
      for (let k = 0; k < xEnd - xStart; k++) {
        const d = x.charCodeAt(xStart + k) - y.charCodeAt(yStart + k)
        if (d !== 0) return Math.sign(d)
      }
      i = xEnd
      j = yEnd
      continue
    }
    if (cx !== cy) return Math.sign(cx - cy)
    i++
    j++
  }
  return Math.sign((x.length - i) - (y.length - j))
}

/** A Firestore `order` value as a finite integer, or null (missing/invalid). */
export function orderOf(item) {
  const v = item?.order
  return typeof v === 'number' && Number.isFinite(v) ? Math.trunc(v) : null
}

/** Comparator implementing the rule above; `nameOf` picks the shown name. */
export function compareByDisplayOrder(a, b, nameOf = (c) => c?.name ?? '') {
  const oa = orderOf(a)
  const ob = orderOf(b)
  if (oa !== null && ob !== null) {
    if (oa !== ob) return oa < ob ? -1 : 1
  } else if (oa !== null) {
    return -1
  } else if (ob !== null) {
    return 1
  }
  return naturalCompare(nameOf(a), nameOf(b)) || compareIds(a, b)
}

function compareIds(a, b) {
  const ia = String(a?.id ?? '')
  const ib = String(b?.id ?? '')
  return ia < ib ? -1 : ia > ib ? 1 : 0
}

/** A new array of `items` in display order (input untouched). */
export function sortByDisplayOrder(items, nameOf) {
  return [...(items || [])].sort((a, b) => compareByDisplayOrder(a, b, nameOf))
}

/** Natural sort by name only (for lists mixing different parents). */
export function sortByName(items, nameOf = (c) => c?.name ?? '') {
  return [...(items || [])].sort((a, b) => naturalCompare(nameOf(a), nameOf(b)) || compareIds(a, b))
}

/** `items` with the one at `index` moved by `delta` places (clamped). */
export function moveItem(items, index, delta) {
  const list = [...items]
  const to = Math.max(0, Math.min(list.length - 1, index + delta))
  if (index < 0 || index >= list.length || to === index) return list
  const [item] = list.splice(index, 1)
  list.splice(to, 0, item)
  return list
}

export const ORDER_STEP = 10

/**
 * The writes for "Save order": order = 10, 20, 30 … in list order. Only
 * items whose stored order differs are returned ([{ id, order }]), so
 * saving an unchanged list writes nothing.
 */
export function orderUpdates(items, step = ORDER_STEP) {
  const updates = []
  items.forEach((item, i) => {
    const order = (i + 1) * step
    if (orderOf(item) !== order) updates.push({ id: item.id, order })
  })
  return updates
}

/**
 * Parses the form's "Display order" input. Empty → null (no order);
 * otherwise a finite number truncated to an integer, or NaN when invalid.
 */
export function parseOrderInput(value) {
  if (value === null || value === undefined) return null
  if (typeof value === 'number') return Number.isFinite(value) ? Math.trunc(value) : NaN
  const s = String(value).trim()
  if (!s) return null
  if (!/^-?\d+(\.\d+)?$/.test(s)) return NaN
  return Math.trunc(Number(s))
}

/**
 * Reconciles an in-progress reorder (`draftIds`) with the live list:
 * drops ids that no longer exist, appends new items in display order.
 */
export function applyDraftOrder(liveSorted, draftIds) {
  if (!draftIds) return liveSorted
  const byId = new Map(liveSorted.map((c) => [c.id, c]))
  const kept = draftIds.filter((id) => byId.has(id)).map((id) => byId.get(id))
  const keptIds = new Set(kept.map((c) => c.id))
  return [...kept, ...liveSorted.filter((c) => !keptIds.has(c.id))]
}

/**
 * Every category as one list, the way the hierarchy is shown: each main
 * category followed by its subcategories (in display order). With `groups`
 * (categoryGroups docs), mains are listed group by group — groups in their
 * display order, each group's mains in display order — then the ungrouped
 * mains (or mains of an unknown group) in display order. Without `groups`,
 * mains of every group are mixed, so they're sorted by natural name only
 * (their `order` values belong to different lists). Subcategories whose
 * parent no longer exists come last, by name.
 */
export function hierarchicalCategoryList(categories, groups = null) {
  const all = categories || []
  const mains = all.filter((c) => !c.parentId)
  const childrenOf = new Map()
  for (const c of all) {
    if (!c.parentId) continue
    if (!childrenOf.has(c.parentId)) childrenOf.set(c.parentId, [])
    childrenOf.get(c.parentId).push(c)
  }
  let orderedMains
  if (Array.isArray(groups)) {
    const groupIds = new Set(groups.map((g) => g.id))
    orderedMains = []
    for (const g of sortByDisplayOrder(groups)) {
      orderedMains.push(...sortByDisplayOrder(mains.filter((m) => m.groupId === g.id)))
    }
    orderedMains.push(...sortByDisplayOrder(mains.filter((m) => !m.groupId || !groupIds.has(m.groupId))))
  } else {
    orderedMains = sortByName(mains)
  }
  const out = []
  const mainIds = new Set(mains.map((m) => m.id))
  for (const m of orderedMains) {
    out.push(m, ...sortByDisplayOrder(childrenOf.get(m.id) || []))
  }
  out.push(...sortByName(all.filter((c) => c.parentId && !mainIds.has(c.parentId))))
  return out
}

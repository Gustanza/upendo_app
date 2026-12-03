import { deleteField } from 'firebase/firestore'
import { i18nPayload } from './i18nFields.js'
import { naturalCompare, orderOf, sortByDisplayOrder } from './categoryOrder.js'

// Helpers for the Post Groups admin page (postGroups/{id}, "Topic
// Collections" on the app's Home). Pure so they can be unit-tested; the
// Firestore sentinels (serverTimestamp / deleteField) are passed in or
// imported, never created from a live db here.

export const DEFAULT_ICON = 0xe865   // book
export const DEFAULT_COLOR = 0xFF0077C2

// Natural, case-insensitive ("2. X" < "10. X") and the display-order rule
// are shared with categories (categoryOrder.js mirrors the app's
// lib/utils/category_order.dart), so post groups sort exactly as in the app.
export { naturalCompare }

/**
 * Display order, same as the app: groups WITH a numeric `order` first
 * (ascending), then the rest; ties by natural name, then id. Returns a new
 * array.
 */
export function sortPostGroups(groups) {
  return sortByDisplayOrder(groups)
}

/** Copy of `list` with the item at `index` moved by `delta` (clamped). */
export function moveItem(list, index, delta) {
  const to = index + delta
  if (index < 0 || index >= list.length || to < 0 || to >= list.length) return [...list]
  const next = [...list]
  const [item] = next.splice(index, 1)
  next.splice(to, 0, item)
  return next
}

/** `order` values for ids in display order: 10, 20, 30 … (room to insert). */
export function orderUpdates(ids) {
  return ids.map((id, i) => ({ id, order: (i + 1) * 10 }))
}

/** Order for a newly created group: after every existing one. */
export function nextOrder(groups) {
  const orders = groups.map(orderOf).filter(o => o !== null)
  return orders.length ? Math.max(...orders) + 10 : 10
}

/** Ordered, de-duplicated, non-blank string ids. */
export function cleanPostIds(ids) {
  if (!Array.isArray(ids)) return []
  const seen = new Set()
  const out = []
  for (const id of ids) {
    if (typeof id !== 'string' || !id.trim() || seen.has(id)) continue
    seen.add(id)
    out.push(id)
  }
  return out
}

/**
 * The `postIds` / `postAddedAt` part of a save.
 *  - postIds: the selection, in the chosen order.
 *  - postAddedAt: rebuilt as a whole map (so removed posts' entries go away):
 *    posts that were already in the group keep their stored time; posts
 *    newly added get `stamp` (serverTimestamp()). A post that was already in
 *    the group but has no stored time (older data) gets none — it isn't new.
 */
export function buildPostMembership(selectedIds, previousPostIds, previousAddedAt, stamp) {
  const postIds = cleanPostIds(selectedIds)
  const before = new Set(cleanPostIds(previousPostIds))
  const prevAdded = previousAddedAt && typeof previousAddedAt === 'object' ? previousAddedAt : {}
  const postAddedAt = {}
  for (const id of postIds) {
    if (prevAdded[id] != null) postAddedAt[id] = prevAdded[id]
    else if (!before.has(id)) postAddedAt[id] = stamp
  }
  return { postIds, postAddedAt }
}

/** Which ids a save adds and removes (for the summary under the picker). */
export function diffPostIds(previousPostIds, selectedIds) {
  const before = new Set(cleanPostIds(previousPostIds))
  const after = new Set(cleanPostIds(selectedIds))
  return {
    added: [...after].filter(id => !before.has(id)),
    removed: [...before].filter(id => !after.has(id)),
  }
}

/**
 * Firestore payload for the group's own fields (no postIds/timestamps).
 * Optional text fields (description, coverUrl, translations): stored when
 * set; when cleared, deleted on update and omitted on create. `order` is
 * optional the same way (like categories' Display order): a blank order
 * means "no order" — listed after the ordered groups in the app and here —
 * never 0, which would move the group to the top.
 */
export function buildGroupFields(form, isUpdate) {
  const optional = (field, value) => {
    const v = typeof value === 'string' ? value.trim() : ''
    if (v) return { [field]: v }
    return isUpdate ? { [field]: deleteField() } : {}
  }
  const rawOrder = typeof form.order === 'string' ? form.order.trim() : form.order
  const order = Number(rawOrder)
  const hasOrder = rawOrder !== '' && rawOrder != null && Number.isFinite(order)
  return {
    name: String(form.name ?? '').trim(),
    ...i18nPayload('nameI18n', form.nameI18n, isUpdate),
    ...optional('description', form.description),
    ...i18nPayload('descriptionI18n', form.descriptionI18n, isUpdate),
    iconCode: Number.isFinite(form.iconCode) ? form.iconCode : DEFAULT_ICON,
    colorHex: Number.isFinite(form.colorHex) ? form.colorHex : DEFAULT_COLOR,
    ...optional('coverUrl', form.coverUrl),
    ...(hasOrder ? { order: Math.trunc(order) } : (isUpdate ? { order: deleteField() } : {})),
    isActive: form.isActive !== false,
  }
}

/** "Main › Sub" label of a post's category, or '' when unknown. */
export function categoryLabel(categoryId, categoriesById) {
  const c = categoryId ? categoriesById.get(categoryId) : null
  if (!c) return ''
  const parent = c.parentId ? categoriesById.get(c.parentId) : null
  return parent ? `${parent.name ?? ''} › ${c.name ?? ''}` : (c.name ?? '')
}

/** Case-insensitive match of `query` against a post's title and category label. */
export function filterPosts(posts, query, labelOf) {
  const q = (query ?? '').trim().toLowerCase()
  if (!q) return posts
  return posts.filter(p =>
    (p.title ?? '').toLowerCase().includes(q) ||
    (labelOf(p) ?? '').toLowerCase().includes(q))
}

<template>
  <div class="categories-page">
    <div class="page-header">
      <div>
        <p class="subtitle">{{ categories.length }} categor{{ categories.length === 1 ? 'y' : 'ies' }}</p>
      </div>
      <button class="btn-primary" @click="openCreate">+ New Category</button>
    </div>

    <!-- Loading -->
    <div v-if="loading" class="empty-state">Loading…</div>

    <!-- Empty -->
    <div v-else-if="!categories.length" class="empty-state">
      <span class="mi empty-icon">category</span>
      <p>No categories yet. Create your first one!</p>
    </div>

    <!-- Table -->
    <div v-else class="table-card">
      <table class="cat-table">
        <thead>
          <tr>
            <th>Icon</th>
            <th>Name</th>
            <th>Translations</th>
            <th>Parent</th>
            <th>Group</th>
            <th>Order</th>
            <th>Color</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="cat in paginated" :key="cat.id">
            <td>
              <div class="icon-badge" :style="{ background: cssColor(cat.colorHex) }">
                <span class="mi">{{ iconChar(cat.iconCode) }}</span>
              </div>
            </td>
            <td class="cat-name">
              {{ cat.name }}
              <span v-if="cat.isProtected" class="lock-badge mi" title="Password protected">lock</span>
            </td>
            <td><TranslationBadges :value="cat.nameI18n" /></td>
            <td class="cat-parent">{{ parentName(cat) }}</td>
            <td class="cat-parent">{{ groupName(cat) }}</td>
            <td class="cat-parent">{{ orderOf(cat) ?? '—' }}</td>
            <td>
              <span class="color-dot" :style="{ background: cssColor(cat.colorHex) }"></span>
            </td>
            <td class="actions">
              <button class="btn-edit" @click="openEdit(cat)">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                  <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                  <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                </svg>
                Edit
              </button>
              <button class="btn-delete" @click="confirmDelete(cat)">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                  <polyline points="3 6 5 6 21 6"/><path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/>
                  <path d="M10 11v6"/><path d="M14 11v6"/>
                  <path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2"/>
                </svg>
                Delete
              </button>
            </td>
          </tr>
        </tbody>
      </table>

      <!-- Pagination -->
      <div class="pagination">
        <span class="page-info">
          {{ (currentPage - 1) * PAGE_SIZE + 1 }}–{{ Math.min(currentPage * PAGE_SIZE, categories.length) }}
          of {{ categories.length }} categories
        </span>
        <div class="page-btns">
          <button class="page-btn" :disabled="currentPage === 1" @click="currentPage--">‹ Previous</button>
          <button class="page-btn" :disabled="currentPage === totalPages" @click="currentPage++">Next ›</button>
        </div>
      </div>
    </div>

    <!-- Display order of one list (mains of a group / ungrouped mains /
         subcategories of a main) — what the app shows, in the same order. -->
    <div v-if="!loading && categories.length" class="reorder-card">
      <div class="reorder-head">
        <div>
          <h3>Display order</h3>
          <p class="subtitle">
            Pick a list, arrange it with the arrows, then save — stored as 10, 20, 30…
            Items without an order come after ordered ones, sorted by name ("2." before "10.").
          </p>
        </div>
        <select v-model="reorderKey" class="reorder-select">
          <option value="">Choose a list to reorder…</option>
          <optgroup v-if="groups.length" label="Main categories of a group">
            <option v-for="g in groups" :key="g.id" :value="`g:${g.id}`">
              {{ g.name }} ({{ mainsOfGroup(g.id).length }})
            </option>
          </optgroup>
          <option value="u">Main categories without a group ({{ ungroupedMains.length }})</option>
          <optgroup v-if="mainsWithChildren.length" label="Subcategories of">
            <option v-for="m in mainsWithChildren" :key="m.id" :value="`c:${m.id}`">
              {{ m.name }} ({{ childrenOf(m).length }})
            </option>
          </optgroup>
        </select>
      </div>

      <template v-if="reorderKey">
        <p v-if="!reorderList.length" class="reorder-empty">Nothing in this list.</p>
        <ol v-else class="reorder-list">
          <li v-for="(c, i) in reorderList" :key="c.id" class="reorder-row">
            <span class="reorder-pos">{{ i + 1 }}</span>
            <span class="icon-badge small" :style="{ background: cssColor(c.colorHex) }">
              <span class="mi">{{ iconChar(c.iconCode) }}</span>
            </span>
            <span class="reorder-name">{{ c.name }}</span>
            <span class="reorder-order" title="Stored order">{{ orderOf(c) ?? '—' }}</span>
            <button class="arrow-btn" type="button" :disabled="i === 0 || savingOrder" title="Move up" @click="move(i, -1)">
              <span class="mi">arrow_upward</span>
            </button>
            <button class="arrow-btn" type="button" :disabled="i === reorderList.length - 1 || savingOrder" title="Move down" @click="move(i, 1)">
              <span class="mi">arrow_downward</span>
            </button>
          </li>
        </ol>
        <div class="reorder-actions">
          <span v-if="reorderError" class="reorder-error">{{ reorderError }}</span>
          <span v-else-if="reorderSaved" class="reorder-saved">Order saved.</span>
          <span v-else-if="draftIds" class="reorder-hint">Unsaved changes</span>
          <button class="btn-cancel" :disabled="!draftIds || savingOrder" @click="resetDraft">Reset</button>
          <button class="btn-primary" :disabled="!pendingOrderUpdates.length || savingOrder" @click="saveOrder">
            {{ savingOrder ? 'Saving…' : 'Save order' }}
          </button>
        </div>
      </template>
    </div>

    <!-- Delete confirmation -->
    <div v-if="deleteTarget" class="modal-overlay" @click.self="deleteTarget = null">
      <div class="confirm-modal">
        <template v-if="deleteTargetChildren.length">
          <h3>Can't delete "{{ deleteTarget.name }}"</h3>
          <p>
            This category has {{ deleteTargetChildren.length }}
            subcategor{{ deleteTargetChildren.length === 1 ? 'y' : 'ies' }}
            ({{ deleteTargetChildren.map(c => c.name).join(', ') }}).
            Delete or reassign them first.
          </p>
          <div class="confirm-actions">
            <button class="btn-cancel" @click="deleteTarget = null">Close</button>
          </div>
        </template>
        <template v-else>
          <h3>Delete "{{ deleteTarget.name }}"?</h3>
          <p>This will remove the category. Posts linked to it will keep their category ID but the category won't exist anymore.</p>
          <div class="confirm-actions">
            <button class="btn-cancel" @click="deleteTarget = null">Cancel</button>
            <button class="btn-confirm-delete" :disabled="deleting" @click="doDelete">
              {{ deleting ? 'Deleting…' : 'Delete' }}
            </button>
          </div>
        </template>
      </div>
    </div>

    <CategoryFormModal
      v-if="showModal"
      :category="editingCategory"
      :categories="categories"
      :groups="groups"
      @close="showModal = false"
      @saved="onSaved"
    />
  </div>
</template>

<script setup>
import { ref, computed, watch, onMounted, onUnmounted } from 'vue'
import { collection, onSnapshot, deleteDoc, doc, writeBatch, serverTimestamp } from 'firebase/firestore'
import { db } from '../fireconfigs.js'
import { flutterColorToCss, iconChar } from '../utils/iconData.js'
import {
  orderOf, sortByDisplayOrder, moveItem, orderUpdates, applyDraftOrder, hierarchicalCategoryList,
} from '../utils/categoryOrder.js'
import CategoryFormModal from '../components/CategoryFormModal.vue'
import TranslationBadges from '../components/TranslationBadges.vue'

const PAGE_SIZE       = 5
const categories      = ref([])
const groups          = ref([])
const loading         = ref(true)
const currentPage     = ref(1)
const showModal       = ref(false)
const editingCategory = ref(null)
const deleteTarget    = ref(null)
const deleting        = ref(false)

// The table lists categories as the app does: group by group, each main
// followed by its subcategories, in display order (not Firestore order).
const sortedCategories = computed(() => hierarchicalCategoryList(categories.value, groups.value))
const totalPages = computed(() => Math.max(1, Math.ceil(sortedCategories.value.length / PAGE_SIZE)))
const paginated  = computed(() =>
  sortedCategories.value.slice((currentPage.value - 1) * PAGE_SIZE, currentPage.value * PAGE_SIZE)
)

// If a deletion shrinks totalPages below currentPage, clamp back
watch(totalPages, (tp) => { if (currentPage.value > tp) currentPage.value = tp })

let unsub = null
let unsubGroups = null

onMounted(() => {
  unsub = onSnapshot(collection(db, 'categories'), snap => {
    categories.value = snap.docs.map(d => {
      const data = d.data()
      return {
        id: d.id,
        ...data,
        iconCode:    data.iconCode    ?? 0xe2cc,
        colorHex:    data.colorHex    ?? 0xFF1565C0,
        isProtected: data.isProtected ?? false,
      }
    })
    loading.value = false
  })
  // Category groups (top level) — for the Group column and the form's
  // group select. Fails quietly if the new rules aren't deployed yet.
  unsubGroups = onSnapshot(collection(db, 'categoryGroups'), snap => {
    groups.value = snap.docs
      .map(d => ({ id: d.id, ...d.data() }))
      .sort((a, b) => (a.order ?? 0) - (b.order ?? 0) || (a.name || '').localeCompare(b.name || ''))
  }, () => { groups.value = [] })
})

onUnmounted(() => { unsub?.(); unsubGroups?.() })

function cssColor(hex) { return flutterColorToCss(hex) }

function parentName(cat) {
  if (!cat.parentId) return '—'
  const parent = categories.value.find(c => c.id === cat.parentId)
  return parent ? parent.name : '—'
}

// Subcategories show their parent's group (they inherit its place).
function groupName(cat) {
  const main = cat.parentId ? categories.value.find(c => c.id === cat.parentId) : cat
  if (!main?.groupId) return '—'
  return groups.value.find(g => g.id === main.groupId)?.name ?? '—'
}

function childrenOf(cat) {
  return categories.value.filter(c => c.parentId === cat.id)
}

// Live off the same onSnapshot-synced `categories` list the table renders
// from, so this re-evaluates itself if a child is added/removed while the
// confirm dialog is open.
const deleteTargetChildren = computed(() =>
  deleteTarget.value ? childrenOf(deleteTarget.value) : []
)

function openCreate() {
  editingCategory.value = null
  showModal.value = true
}

function openEdit(cat) {
  editingCategory.value = cat
  showModal.value = true
}

function confirmDelete(cat) { deleteTarget.value = cat }

async function doDelete() {
  if (!deleteTarget.value) return
  // Re-check right before deleting (not just when the dialog opened) — the
  // template already hides this button once deleteTargetChildren is
  // non-empty, but that's reactive to the same onSnapshot list this reads,
  // so this is a cheap belt-and-suspenders guard rather than a new read.
  if (childrenOf(deleteTarget.value).length > 0) return
  deleting.value = true
  try {
    await deleteDoc(doc(db, 'categories', deleteTarget.value.id))
    deleteTarget.value = null
  } finally {
    deleting.value = false
  }
}

function onSaved() {
  showModal.value = false
}

// ── Display order ──────────────────────────────────────────────────────
// reorderKey: 'g:<groupId>' (mains of a group), 'u' (ungrouped mains) or
// 'c:<mainId>' (subcategories of a main). While arranging, draftIds holds
// the new order; the live onSnapshot list keeps flowing in underneath, so
// a category added/removed meanwhile is merged in (applyDraftOrder).
const reorderKey   = ref('')
const draftIds     = ref(null)
const savingOrder  = ref(false)
const reorderError = ref(null)
const reorderSaved = ref(false)

const groupIds = computed(() => new Set(groups.value.map(g => g.id)))
const mains = computed(() => categories.value.filter(c => !c.parentId))
function mainsOfGroup(groupId) { return mains.value.filter(c => c.groupId === groupId) }
const ungroupedMains = computed(() =>
  mains.value.filter(c => !c.groupId || !groupIds.value.has(c.groupId))
)
const mainsWithChildren = computed(() =>
  sortByDisplayOrder(mains.value.filter(m => childrenOf(m).length))
)

const reorderSource = computed(() => {
  const key = reorderKey.value
  if (key === 'u') return ungroupedMains.value
  if (key.startsWith('g:')) return mainsOfGroup(key.slice(2))
  if (key.startsWith('c:')) return categories.value.filter(c => c.parentId === key.slice(2))
  return []
})
const reorderList = computed(() => applyDraftOrder(sortByDisplayOrder(reorderSource.value), draftIds.value))
// Saving also "freezes" a list that has no orders yet (as currently shown).
const pendingOrderUpdates = computed(() => orderUpdates(reorderList.value))

watch(reorderKey, () => resetDraft())

function resetDraft() {
  draftIds.value = null
  reorderError.value = null
  reorderSaved.value = false
}

function move(index, delta) {
  draftIds.value = moveItem(reorderList.value, index, delta).map(c => c.id)
  reorderSaved.value = false
  reorderError.value = null
}

async function saveOrder() {
  const updates = pendingOrderUpdates.value
  if (!updates.length) return
  savingOrder.value = true
  reorderError.value = null
  try {
    // update() only touches `order`/`updatedAt` (never nameI18n etc.);
    // a batch holds at most 500 writes.
    for (let i = 0; i < updates.length; i += 450) {
      const batch = writeBatch(db)
      for (const u of updates.slice(i, i + 450)) {
        batch.update(doc(db, 'categories', u.id), { order: u.order, updatedAt: serverTimestamp() })
      }
      await batch.commit()
    }
    draftIds.value = null
    reorderSaved.value = true
  } catch (e) {
    reorderError.value = `Couldn't save the order: ${e.message || e}`
  } finally {
    savingOrder.value = false
  }
}
</script>

<style scoped>
.categories-page {
  display: flex;
  flex-direction: column;
  gap: 20px;
}

.page-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.subtitle { margin: 4px 0 0; font-size: 13px; color: #6b7280; }

.btn-primary {
  padding: 10px 20px;
  background: #8b2942;
  color: #fff;
  border: none;
  border-radius: 9px;
  font-size: 14px;
  font-weight: 600;
  cursor: pointer;
  transition: background .15s;
}
.btn-primary:hover { background: #6e1f33; }

.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 12px;
  padding: 60px 0;
  color: #9ca3af;
  font-size: 14px;
}
.empty-icon {
  font-size: 48px;
  color: #d1d5db;
}

.table-card {
  background: #fff;
  border-radius: 12px;
  border: 1px solid #e8eaf0;
  overflow: hidden;
}

.cat-table {
  width: 100%;
  border-collapse: collapse;
}

.cat-table thead tr {
  background: #f8f9fc;
  border-bottom: 1px solid #e8eaf0;
}

.cat-table th {
  padding: 12px 16px;
  font-size: 11px;
  font-weight: 700;
  color: #6b7280;
  text-transform: uppercase;
  letter-spacing: .6px;
  text-align: left;
}

.cat-table td {
  padding: 14px 16px;
  border-bottom: 1px solid #f3f4f6;
  vertical-align: middle;
}

.cat-table tbody tr:last-child td { border-bottom: none; }
.cat-table tbody tr:hover { background: #fafbff; }

.icon-badge {
  width: 42px;
  height: 42px;
  border-radius: 12px;
  display: flex;
  align-items: center;
  justify-content: center;
}
.icon-badge .mi { color: #fff; font-size: 22px; }

.cat-name {
  font-size: 15px;
  font-weight: 600;
  color: #1a1d2e;
  display: flex;
  align-items: center;
  gap: 8px;
}

.lock-badge {
  font-size: 16px;
  color: #6b7280;
}

.cat-parent {
  font-size: 13px;
  color: #6b7280;
}

.color-dot {
  display: inline-block;
  width: 18px;
  height: 18px;
  border-radius: 50%;
  border: 2px solid rgba(0,0,0,.08);
}

.actions { display: flex; gap: 8px; }

.btn-edit, .btn-delete {
  display: flex;
  align-items: center;
  gap: 5px;
  padding: 6px 12px;
  border-radius: 7px;
  font-size: 13px;
  font-weight: 500;
  cursor: pointer;
  transition: all .12s;
  border: 1.5px solid;
}

.btn-edit {
  border-color: #e5e7eb;
  background: #fff;
  color: #374151;
}
.btn-edit:hover { background: #f3f4f6; border-color: #d1d5db; }
.btn-edit svg { width: 13px; height: 13px; }

.btn-delete {
  border-color: #fecaca;
  background: #fff;
  color: #dc2626;
}
.btn-delete:hover { background: #fee2e2; border-color: #fca5a5; }
.btn-delete svg { width: 13px; height: 13px; }

/* ── Pagination ── */
.pagination {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 12px 16px;
  border-top: 1px solid #e8eaf0;
  background: #fafbff;
}
.page-info { font-size: 13px; color: #6b7280; }
.page-btns { display: flex; gap: 6px; }
.page-btn {
  padding: 6px 14px;
  border: 1.5px solid #e5e7eb;
  border-radius: 7px;
  background: #fff;
  font-size: 13px;
  font-weight: 500;
  color: #374151;
  cursor: pointer;
  transition: all .12s;
}
.page-btn:hover:not(:disabled) { border-color: #8b2942; color: #8b2942; }
.page-btn:disabled { opacity: .4; cursor: not-allowed; }

/* ── Display order ── */
.reorder-card {
  background: #fff;
  border-radius: 12px;
  border: 1px solid #e8eaf0;
  padding: 16px;
  display: flex;
  flex-direction: column;
  gap: 12px;
}
.reorder-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; flex-wrap: wrap; }
.reorder-head h3 { margin: 0; font-size: 15px; color: #1a1d2e; }
.reorder-head .subtitle { max-width: 560px; }
.reorder-select {
  min-width: 260px;
  padding: 9px 12px;
  border: 1.5px solid #e5e7eb;
  border-radius: 8px;
  font-size: 14px;
  background: #fff;
  color: #1a1d2e;
  outline: none;
}
.reorder-select:focus { border-color: #8b2942; }
.reorder-empty { margin: 0; font-size: 13px; color: #9ca3af; }
.reorder-list {
  list-style: none;
  margin: 0;
  padding: 0;
  max-height: 420px;
  overflow-y: auto;
  border: 1px solid #f3f4f6;
  border-radius: 10px;
}
.reorder-row {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 8px 12px;
  border-bottom: 1px solid #f3f4f6;
}
.reorder-row:last-child { border-bottom: none; }
.reorder-pos { width: 24px; text-align: right; font-size: 12px; color: #9ca3af; font-weight: 600; }
.icon-badge.small { width: 30px; height: 30px; border-radius: 9px; }
.icon-badge.small .mi { font-size: 17px; }
.reorder-name { flex: 1; font-size: 14px; font-weight: 600; color: #1a1d2e; }
.reorder-order { font-size: 12px; color: #6b7280; min-width: 32px; text-align: right; }
.arrow-btn {
  width: 30px;
  height: 30px;
  display: flex;
  align-items: center;
  justify-content: center;
  border: 1.5px solid #e5e7eb;
  border-radius: 7px;
  background: #fff;
  color: #374151;
  cursor: pointer;
}
.arrow-btn .mi { font-size: 16px; }
.arrow-btn:hover:not(:disabled) { border-color: #8b2942; color: #8b2942; }
.arrow-btn:disabled { opacity: .35; cursor: not-allowed; }
.reorder-actions { display: flex; justify-content: flex-end; align-items: center; gap: 10px; }
.reorder-hint { font-size: 13px; color: #b45309; margin-right: auto; }
.reorder-saved { font-size: 13px; color: #047857; margin-right: auto; }
.reorder-error { font-size: 13px; color: #c81e1e; margin-right: auto; }
.btn-primary:disabled { opacity: .5; cursor: not-allowed; }
.btn-cancel:disabled { opacity: .5; cursor: not-allowed; }

/* Delete confirmation modal */
.modal-overlay {
  position: fixed;
  inset: 0;
  background: rgba(0,0,0,.45);
  display: flex;
  align-items: center;
  justify-content: center;
  z-index: 1000;
}

.confirm-modal {
  background: #fff;
  border-radius: 14px;
  padding: 28px;
  width: 420px;
  max-width: calc(100vw - 32px);
  box-shadow: 0 20px 60px rgba(0,0,0,.2);
}
.confirm-modal h3 { margin: 0 0 10px; font-size: 17px; color: #1a1d2e; }
.confirm-modal p  { margin: 0 0 22px; font-size: 14px; color: #6b7280; line-height: 1.5; }

.confirm-actions { display: flex; justify-content: flex-end; gap: 10px; }

.btn-cancel {
  padding: 9px 18px;
  border: 1.5px solid #e5e7eb;
  border-radius: 8px;
  background: #fff;
  font-size: 14px;
  font-weight: 500;
  color: #374151;
  cursor: pointer;
}
.btn-cancel:hover { background: #f3f4f6; }

.btn-confirm-delete {
  padding: 9px 18px;
  border: none;
  border-radius: 8px;
  background: #dc2626;
  color: #fff;
  font-size: 14px;
  font-weight: 600;
  cursor: pointer;
}
.btn-confirm-delete:hover:not(:disabled) { background: #b91c1c; }
.btn-confirm-delete:disabled { opacity: .5; cursor: not-allowed; }

.mi {
  font-family: 'Material Icons';
  font-style: normal;
  font-weight: normal;
  line-height: 1;
  display: inline-block;
}
</style>

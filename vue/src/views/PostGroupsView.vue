<template>
  <div class="admin-page">
    <div class="page-header">
      <div>
        <p class="subtitle">
          {{ groups.length }} post group{{ groups.length === 1 ? '' : 's' }} ·
          {{ activeCount }} active
        </p>
        <p class="hint">Curated collections of posts, shown on the app's Home under “Hot Topics” (Makundi ya Mada / Topic Collections). Users see a badge for posts added since their last visit.</p>
      </div>
      <div style="display:flex;gap:8px;align-items:center">
        <template v-if="orderDirty">
          <button class="btn-cancel" :disabled="savingOrder" @click="resetOrder">Undo</button>
          <button class="btn-primary" :disabled="savingOrder" @click="saveOrder">
            {{ savingOrder ? 'Saving…' : 'Save order' }}
          </button>
        </template>
        <button class="btn-primary" @click="openCreate">+ New Post Group</button>
      </div>
    </div>

    <p v-if="error" class="error-banner">{{ error }}</p>

    <div v-if="loading" class="empty-state">Loading…</div>
    <div v-else-if="!groups.length" class="empty-state">
      <span class="mi" style="font-size:48px;color:#d1d5db">collections_bookmark</span>
      <p>No post groups yet. Create one and pick the posts that belong together.</p>
    </div>

    <div v-else class="table-card">
      <table>
        <thead>
          <tr><th>Order</th><th>Cover</th><th>Name</th><th>Translations</th><th>Posts</th><th>Status</th><th></th></tr>
        </thead>
        <tbody>
          <tr v-for="(g, i) in displayGroups" :key="g.id">
            <td>
              <div class="order-cell">
                <button class="btn-sm" :disabled="i === 0 || savingOrder" title="Move up" @click="move(i, -1)">▲</button>
                <button class="btn-sm" :disabled="i === displayGroups.length - 1 || savingOrder" title="Move down" @click="move(i, 1)">▼</button>
                <span class="muted">{{ orderDirty ? '—' : (g.order ?? '—') }}</span>
              </div>
            </td>
            <td>
              <img v-if="g.coverUrl" :src="g.coverUrl" class="cover-thumb" alt="" />
              <div v-else class="icon-badge" :style="{ background: flutterColorToCss(g.colorHex ?? DEFAULT_COLOR) }">
                <span class="mi">{{ iconChar(g.iconCode ?? DEFAULT_ICON) }}</span>
              </div>
            </td>
            <td>
              <strong>{{ g.name }}</strong>
              <div v-if="g.description" class="muted desc">{{ g.description }}</div>
            </td>
            <td>
              <div class="tr-cell">
                <div class="tr-line"><span class="tr-key">Name</span><TranslationBadges :value="g.nameI18n" /></div>
                <div class="tr-line"><span class="tr-key">Desc.</span><TranslationBadges :value="g.descriptionI18n" /></div>
              </div>
            </td>
            <td class="muted">{{ cleanPostIds(g.postIds).length }}</td>
            <td>
              <button
                class="status-badge"
                :class="g.isActive !== false ? 'active' : 'inactive'"
                :disabled="togglingId === g.id"
                :title="g.isActive !== false ? 'Shown in the app — click to hide' : 'Hidden — click to show in the app'"
                @click="toggleActive(g)"
              >
                <span class="status-dot"></span>
                {{ g.isActive !== false ? 'Active' : 'Hidden' }}
              </button>
            </td>
            <td class="actions">
              <button class="btn-sm" @click="openEdit(g)">Edit</button>
              <button class="btn-sm danger" @click="deleteTarget = g">Delete</button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>

    <!-- Create / edit -->
    <div v-if="showModal" class="modal-overlay" @click.self="closeModal">
      <div class="modal wide">
        <div class="modal-header">
          <h2>{{ editing ? 'Edit Post Group' : 'New Post Group' }}</h2>
          <button class="close-btn" @click="closeModal">×</button>
        </div>
        <div class="modal-body">
          <div class="field">
            <label>Name</label>
            <input v-model="form.name" class="text-input" placeholder="e.g. Ndoa yenye furaha" />
          </div>
          <TranslationFields v-model="form.nameI18n" />
          <div class="field">
            <label>Description (optional)</label>
            <textarea v-model="form.description" class="text-input" rows="2" placeholder="Shown on the group screen in the app" />
          </div>
          <TranslationFields
            v-model="form.descriptionI18n"
            multiline
            title="Description translations (optional)"
            hint="Empty = falls back to the description above."
          />
          <div class="field">
            <label>Display order (lower first)</label>
            <input v-model.number="form.order" type="number" class="text-input" />
            <p class="hint">Empty = no order: listed after the ordered groups.</p>
          </div>
          <div class="toggle-row">
            <div>
              <p class="toggle-title">Shown in the app</p>
              <p class="toggle-sub">{{ form.isActive ? 'Visible on Home and in the Topic Collections list' : 'Hidden from app users' }}</p>
            </div>
            <label class="toggle-wrap">
              <input v-model="form.isActive" type="checkbox" class="toggle-input" />
              <div class="toggle-track"><div class="toggle-thumb"></div></div>
            </label>
          </div>
          <div class="field">
            <label>Icon (used when there is no cover image)</label>
            <div style="display:flex;flex-wrap:wrap;gap:6px;max-height:150px;overflow:auto">
              <button
                v-for="icon in MATERIAL_ICONS" :key="icon.code" type="button" class="btn-sm"
                :style="form.iconCode === icon.code ? 'border-color:#8b2942;background:#f8eaed' : ''"
                :title="icon.label" @click="form.iconCode = icon.code"
              ><span class="mi">{{ iconChar(icon.code) }}</span></button>
            </div>
          </div>
          <div class="field">
            <label>Colour</label>
            <div style="display:flex;flex-wrap:wrap;gap:8px">
              <button
                v-for="c in COLOR_OPTIONS" :key="c.value" type="button" :title="c.label"
                :style="{ width: '30px', height: '30px', borderRadius: '50%', cursor: 'pointer',
                          background: flutterColorToCss(c.value),
                          border: form.colorHex === c.value ? '3px solid #1a1d2e' : '3px solid transparent' }"
                @click="form.colorHex = c.value"
              />
            </div>
          </div>
          <div class="field">
            <label>Cover image (optional)</label>
            <FileUploader
              :key="uploaderKey"
              label="cover image"
              accept="image/*"
              hint="PNG, JPG, WEBP — shown on the Home card"
              storage-path="postGroups/covers"
              :current-url="form.coverUrl"
              @uploaded="form.coverUrl = $event"
            />
            <button v-if="form.coverUrl" type="button" class="btn-sm" style="align-self:flex-start" @click="removeCover">Remove cover</button>
          </div>

          <!-- Post picker -->
          <div class="field">
            <label>Posts in this group ({{ form.postIds.length }}) — in the order shown in the app</label>
            <div class="picked-list">
              <p v-if="!form.postIds.length" class="hint" style="margin:6px 0">No posts yet — add some from the list below.</p>
              <div v-for="(id, i) in form.postIds" :key="id" class="picked-row">
                <span class="muted idx">{{ i + 1 }}.</span>
                <div class="picked-text">
                  <template v-if="postsById.has(id)">
                    <span class="post-title">{{ postsById.get(id).title || '(untitled)' }}</span>
                    <span class="muted small">{{ labelOf(postsById.get(id)) }}</span>
                  </template>
                  <span v-else-if="postsLoading" class="muted">Loading… <span class="mono small">{{ id }}</span></span>
                  <!-- Only claim "missing" once the post list really loaded. -->
                  <span v-else-if="postsError || !pickerLoaded" class="muted">Couldn't load post details <span class="mono small">{{ id }}</span></span>
                  <span v-else class="missing">Deleted / missing post <span class="mono small">{{ id }}</span> — not shown in the app</span>
                </div>
                <button class="btn-sm" type="button" :disabled="i === 0" title="Move up" @click="movePost(i, -1)">▲</button>
                <button class="btn-sm" type="button" :disabled="i === form.postIds.length - 1" title="Move down" @click="movePost(i, 1)">▼</button>
                <button class="btn-sm danger" type="button" title="Remove from group" @click="removePost(id)">Remove</button>
              </div>
            </div>
            <p v-if="editing && (changes.added.length || changes.removed.length)" class="hint">
              On save: {{ changes.added.length }} added (marked new for users), {{ changes.removed.length }} removed.
            </p>
          </div>

          <div class="field">
            <label>
              Add posts
              <button class="btn-sm" type="button" style="margin-left:8px" :disabled="postsLoading"
                      title="Reload the post list (e.g. after creating a post in another tab)"
                      @click="loadPickerData(true)">↻ Refresh</button>
            </label>
            <input v-model="postSearch" class="text-input" placeholder="Search posts by title or category…" />
            <p v-if="postsError" class="error-banner">
              Couldn't load posts: {{ postsError }}
              <button class="btn-sm" type="button" @click="loadPickerData(true)">Retry</button>
            </p>
            <div v-else class="picker-list">
              <p v-if="postsLoading" class="hint" style="margin:6px 0">Loading posts…</p>
              <template v-else>
                <div v-for="p in visiblePosts" :key="p.id" class="picker-row">
                  <div class="picked-text">
                    <span class="post-title">{{ p.title || '(untitled)' }}</span>
                    <span class="muted small">{{ labelOf(p) || 'No category' }}</span>
                  </div>
                  <button v-if="selectedSet.has(p.id)" class="btn-sm" type="button" @click="removePost(p.id)">✓ Added</button>
                  <button v-else class="btn-sm success" type="button" @click="addPost(p.id)">+ Add</button>
                </div>
                <p v-if="!filteredPosts.length" class="hint" style="margin:6px 0">No posts match.</p>
                <p v-else-if="filteredPosts.length > visiblePosts.length" class="hint" style="margin:6px 0">
                  Showing {{ visiblePosts.length }} of {{ filteredPosts.length }} — search to narrow down.
                </p>
              </template>
            </div>
          </div>

          <p v-if="saveError" class="error-banner">{{ saveError }}</p>
        </div>
        <div class="modal-footer">
          <button class="btn-cancel" @click="closeModal">Cancel</button>
          <button class="btn-primary" :disabled="saving || !form.name.trim()" @click="save">
            {{ saving ? 'Saving…' : 'Save Group' }}
          </button>
        </div>
      </div>
    </div>

    <!-- Delete -->
    <div v-if="deleteTarget" class="modal-overlay" @click.self="deleteTarget = null">
      <div class="modal" style="width:440px">
        <div class="modal-header"><h2>Delete "{{ deleteTarget.name }}"?</h2></div>
        <div class="modal-body">
          <p class="muted">The group disappears from the app. {{ cleanPostIds(deleteTarget.postIds).length === 1 ? 'Its 1 post is' : `Its ${cleanPostIds(deleteTarget.postIds).length} posts are` }} not deleted — they stay in their categories.</p>
          <p v-if="deleteError" class="error-banner">{{ deleteError }}</p>
        </div>
        <div class="modal-footer">
          <button class="btn-cancel" @click="deleteTarget = null">Cancel</button>
          <button class="btn-danger" :disabled="deleting" @click="doDelete">{{ deleting ? 'Deleting…' : 'Delete' }}</button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup>
import { ref, reactive, computed, watch, onMounted, onUnmounted } from 'vue'
import {
  collection, onSnapshot, getDocs, doc, addDoc, updateDoc, deleteDoc, writeBatch, serverTimestamp,
} from 'firebase/firestore'
import { db } from '../fireconfigs.js'
import { MATERIAL_ICONS, COLOR_OPTIONS, flutterColorToCss, iconChar } from '../utils/iconData.js'
import { emptyI18n, i18nFromDoc } from '../utils/i18nFields.js'
import {
  DEFAULT_ICON, DEFAULT_COLOR, naturalCompare, sortPostGroups, moveItem, orderUpdates, nextOrder,
  cleanPostIds, buildPostMembership, diffPostIds, buildGroupFields, categoryLabel, filterPosts,
} from '../utils/postGroups.js'
import TranslationFields from '../components/TranslationFields.vue'
import TranslationBadges from '../components/TranslationBadges.vue'
import FileUploader from '../components/FileUploader.vue'
import '../styles/admin-page.css'

// Max rows rendered in the "Add posts" list (the rest are reachable by search).
const PICKER_LIMIT = 200

const groups       = ref([])
const loading      = ref(true)
const error        = ref(null)
const showModal    = ref(false)
const editing      = ref(null)
const deleteTarget = ref(null)
const deleting     = ref(false)
const deleteError  = ref(null)
const saving       = ref(false)
const saveError    = ref(null)
const togglingId   = ref(null)
const uploaderKey  = ref(0)

const form = reactive(blankForm())

function blankForm() {
  return {
    name: '', nameI18n: emptyI18n(), description: '', descriptionI18n: emptyI18n(),
    order: 10, isActive: true, iconCode: DEFAULT_ICON, colorHex: DEFAULT_COLOR, coverUrl: '', postIds: [],
  }
}

// ── Group list + reordering ────────────────────────────────────────────
// orderedIds is the list as shown; it follows the snapshot until the admin
// moves something (orderDirty), then stays put until saved or undone.
const orderedIds  = ref([])
const orderDirty  = ref(false)
const savingOrder = ref(false)

let unsubGroups = null
onMounted(() => {
  unsubGroups = onSnapshot(collection(db, 'postGroups'), snap => {
    // 'estimate' so a just-written serverTimestamp isn't null locally.
    groups.value = sortPostGroups(snap.docs.map(d => ({ id: d.id, ...d.data({ serverTimestamps: 'estimate' }) })))
    if (!orderDirty.value) orderedIds.value = groups.value.map(g => g.id)
    loading.value = false
    error.value = null
  }, err => {
    error.value = `Can't read post groups (${err.code}). Deploy the new firestore.rules and make sure your email has a doc in the "admins" collection.`
    loading.value = false
  })
})
onUnmounted(() => { unsubGroups?.() })

const groupsById = computed(() => new Map(groups.value.map(g => [g.id, g])))
const activeCount = computed(() => groups.value.filter(g => g.isActive !== false).length)

// Groups created/deleted elsewhere while reordering are appended/dropped.
const displayGroups = computed(() => {
  const listed = orderedIds.value.filter(id => groupsById.value.has(id))
  const extra = groups.value.filter(g => !listed.includes(g.id)).map(g => g.id)
  return [...listed, ...extra].map(id => groupsById.value.get(id))
})

function move(index, delta) {
  orderedIds.value = moveItem(displayGroups.value.map(g => g.id), index, delta)
  orderDirty.value = true
}

function resetOrder() {
  orderDirty.value = false
  orderedIds.value = groups.value.map(g => g.id)
}

async function saveOrder() {
  savingOrder.value = true
  error.value = null
  try {
    const batch = writeBatch(db)
    for (const { id, order } of orderUpdates(displayGroups.value.map(g => g.id))) {
      batch.update(doc(db, 'postGroups', id), { order, updatedAt: serverTimestamp() })
    }
    await batch.commit()
    orderDirty.value = false
    orderedIds.value = groups.value.map(g => g.id)
  } catch (e) {
    error.value = `Couldn't save the order: ${e.message || e}`
  } finally {
    savingOrder.value = false
  }
}

async function toggleActive(g) {
  togglingId.value = g.id
  error.value = null
  try {
    await updateDoc(doc(db, 'postGroups', g.id), { isActive: g.isActive === false, updatedAt: serverTimestamp() })
  } catch (e) {
    error.value = `Couldn't update "${g.name}": ${e.message || e}`
  } finally {
    togglingId.value = null
  }
}

// ── Post picker data (loaded when the modal opens; reloaded when older than
// PICKER_MAX_AGE_MS, or with the Refresh button, so posts created since the
// page was opened show up without a full reload) ─────────────────────────
const PICKER_MAX_AGE_MS = 60 * 1000
const posts        = ref([])
const categories   = ref(new Map())
const postsLoading = ref(false)
const postsError   = ref(null)
const pickerLoaded = ref(false)
let pickerLoadedAt = 0

async function loadPickerData(force = false) {
  const fresh = pickerLoaded.value && Date.now() - pickerLoadedAt < PICKER_MAX_AGE_MS
  if ((fresh && !force) || postsLoading.value) return
  postsLoading.value = true
  postsError.value = null
  try {
    const [postSnap, catSnap] = await Promise.all([
      getDocs(collection(db, 'posts')),
      getDocs(collection(db, 'categories')),
    ])
    categories.value = new Map(catSnap.docs.map(d => [d.id, d.data()]))
    posts.value = postSnap.docs
      .map(d => {
        const data = d.data()
        return { id: d.id, title: data.title ?? '', category_id: data.category_id ?? '' }
      })
      .sort((a, b) => naturalCompare(a.title, b.title))
    pickerLoaded.value = true
    pickerLoadedAt = Date.now()
  } catch (e) {
    postsError.value = e.message || String(e)
  } finally {
    postsLoading.value = false
  }
}

const postsById = computed(() => new Map(posts.value.map(p => [p.id, p])))
const labelOf = p => categoryLabel(p?.category_id, categories.value)
const postSearch = ref('')
const selectedSet = computed(() => new Set(form.postIds))
const filteredPosts = computed(() => filterPosts(posts.value, postSearch.value, labelOf))
const visiblePosts = computed(() => filteredPosts.value.slice(0, PICKER_LIMIT))
const changes = computed(() => diffPostIds(editing.value?.postIds, form.postIds))

function addPost(id) { if (!selectedSet.value.has(id)) form.postIds = [...form.postIds, id] }
function removePost(id) { form.postIds = form.postIds.filter(x => x !== id) }
function movePost(index, delta) { form.postIds = moveItem(form.postIds, index, delta) }
function removeCover() {
  form.coverUrl = ''
  uploaderKey.value++ // reset the uploader's "uploaded" state
}

// ── Create / edit ──────────────────────────────────────────────────────
function openModal() {
  saveError.value = null
  postSearch.value = ''
  uploaderKey.value++
  showModal.value = true
  loadPickerData()
}

function openCreate() {
  editing.value = null
  Object.assign(form, blankForm(), { order: nextOrder(groups.value) })
  openModal()
}

function openEdit(g) {
  editing.value = g
  Object.assign(form, {
    name: g.name ?? '',
    nameI18n: i18nFromDoc(g.nameI18n),
    description: g.description ?? '',
    descriptionI18n: i18nFromDoc(g.descriptionI18n),
    order: typeof g.order === 'number' ? g.order : '',
    isActive: g.isActive !== false,
    iconCode: g.iconCode ?? DEFAULT_ICON,
    colorHex: g.colorHex ?? DEFAULT_COLOR,
    coverUrl: g.coverUrl ?? '',
    postIds: cleanPostIds(g.postIds),
  })
  openModal()
}

function closeModal() {
  if (saving.value) return
  showModal.value = false
}

// Keep the edited group's snapshot fresh (its postAddedAt is the base for
// the save) if it changes while the modal is open.
watch(groups, () => {
  if (editing.value) editing.value = groupsById.value.get(editing.value.id) ?? editing.value
})

async function save() {
  if (!form.name.trim()) return
  saving.value = true
  saveError.value = null
  try {
    const isUpdate = !!editing.value
    const membership = buildPostMembership(
      form.postIds,
      editing.value?.postIds,
      editing.value?.postAddedAt,
      serverTimestamp(),
    )
    const payload = {
      ...buildGroupFields(form, isUpdate),
      ...membership,
      updatedAt: serverTimestamp(),
    }
    if (isUpdate) {
      await updateDoc(doc(db, 'postGroups', editing.value.id), payload)
    } else {
      await addDoc(collection(db, 'postGroups'), { ...payload, createdAt: serverTimestamp() })
    }
    showModal.value = false
  } catch (e) {
    saveError.value = e.message || String(e)
  } finally {
    saving.value = false
  }
}

async function doDelete() {
  const g = deleteTarget.value
  if (!g) return
  deleting.value = true
  deleteError.value = null
  try {
    await deleteDoc(doc(db, 'postGroups', g.id))
    deleteTarget.value = null
  } catch (e) {
    deleteError.value = e.message || String(e)
  } finally {
    deleting.value = false
  }
}
watch(deleteTarget, () => { deleteError.value = null })
</script>

<style scoped>
.order-cell { display: flex; align-items: center; gap: 4px; }
.order-cell .btn-sm { padding: 2px 7px; font-size: 10px; }
.cover-thumb { width: 56px; height: 40px; object-fit: cover; border-radius: 6px; display: block; }
.desc { font-size: 12px; max-width: 280px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }

.tr-cell { display: flex; flex-direction: column; gap: 4px; }
.tr-line { display: flex; align-items: center; gap: 6px; }
.tr-key  { font-size: 11px; color: #9ca3af; width: 38px; }

.status-badge {
  display: inline-flex; align-items: center; gap: 6px;
  padding: 4px 10px; border-radius: 999px; border: none;
  font-size: 12px; font-weight: 600; cursor: pointer; transition: all .15s;
}
.status-badge.active   { background: #dcfce7; color: #16a34a; }
.status-badge.inactive { background: #fee2e2; color: #dc2626; }
.status-badge:hover    { filter: brightness(0.93); }
.status-badge:disabled { opacity: .6; cursor: default; }
.status-dot { width: 6px; height: 6px; border-radius: 50%; background: currentColor; }

.toggle-row {
  display: flex; align-items: center; justify-content: space-between;
  padding: 14px 16px; background: #f8f9fc; border-radius: 10px; border: 1px solid #e8eaf0;
}
.toggle-title { margin: 0 0 3px; font-size: 14px; font-weight: 600; color: #1a1d2e; }
.toggle-sub   { margin: 0; font-size: 12px; color: #6b7280; }
.toggle-wrap  { position: relative; flex-shrink: 0; cursor: pointer; }
.toggle-input { position: absolute; opacity: 0; width: 0; height: 0; }
.toggle-track {
  width: 44px; height: 24px; border-radius: 12px;
  background: #d1d5db; transition: background .2s; position: relative;
}
.toggle-input:checked ~ .toggle-track { background: #8b2942; }
.toggle-thumb {
  position: absolute; top: 4px; left: 4px; width: 16px; height: 16px;
  border-radius: 50%; background: #fff; box-shadow: 0 1px 3px rgba(0,0,0,.2); transition: transform .2s;
}
.toggle-input:checked ~ .toggle-track .toggle-thumb { transform: translateX(20px); }

.picked-list, .picker-list {
  border: 1.5px solid #e5e7eb; border-radius: 8px; padding: 6px 10px;
  max-height: 260px; overflow: auto;
}
.picked-row, .picker-row {
  display: flex; align-items: center; gap: 6px; padding: 5px 0;
  border-bottom: 1px solid #f3f4f6;
}
.picked-row:last-child, .picker-row:last-child { border-bottom: none; }
.picked-row .btn-sm, .picker-row .btn-sm { padding: 3px 8px; font-size: 11px; flex-shrink: 0; }
.picked-text { flex: 1; min-width: 0; display: flex; flex-direction: column; }
.post-title { font-size: 13px; font-weight: 600; color: #1a1d2e; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.idx { width: 24px; text-align: right; font-size: 12px; flex-shrink: 0; }
.small { font-size: 11px; }
.missing { font-size: 12px; color: #b45309; }
</style>

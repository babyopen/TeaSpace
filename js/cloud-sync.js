/**
 * cloud-sync.js — Tea Space 腾讯云开发 CloudBase v3.0 多门店 B1 架构与角色权限模块
 * ----------------------------------------------------------------------
 * - brand 作用域（brand_<brandId>）：配方 recipe、SOP sopDoc、品牌设置 brand_settings
 * - store 作用域（<storeId>）：库存 inventory、批次 batch、盘点 stocktakeLog、门店设置 store_settings
 * - 角色：brand_owner（总账号）/ owner（店长）/ manager（主管）/ staff（店员）/ viewer（只读）
 */

const CLOUD_DEFAULT_API_URL = 'https://teaspace-prod-d0gb6l2x57ad15e75-1583681022.ap-shanghai.app.tcloudbase.com/api';
const CLOUD_CONFIG_KEY = 'teaspace_cloud_v1';
const CLOUD_ENTITY_MAP = [
  { key: 'recipes', entityType: 'recipe', scope: 'brand', writePerm: 'recipeWrite', originFilter: 'brand' },
  { key: 'recipes', entityType: 'storeRecipe', scope: 'store', writePerm: 'storeRecipeWrite', originFilter: 'store' },
  { key: 'inventory', entityType: 'inventory', scope: 'store', writePerm: 'inventoryWrite' },
  { key: 'batches', entityType: 'batch', scope: 'store', writePerm: 'batchWrite' },
  { key: 'sopDocs', entityType: 'sopDoc', scope: 'brand', writePerm: 'sopWrite', originFilter: 'brand' },
  { key: 'sopDocs', entityType: 'storeSopDoc', scope: 'store', writePerm: 'storeSopWrite', originFilter: 'store' },
  { key: 'materialCatalog', entityType: 'materialCatalog', scope: 'brand', writePerm: 'brandSettingsWrite' },
  { key: 'stocktakeLogs', entityType: 'stocktakeLog', scope: 'store', writePerm: 'stocktakeSubmit' }
];
const CLOUD_ENTITY_SCOPE_MAP = {
  recipe: { scope: 'brand', writePerm: 'recipeWrite' },
  sopDoc: { scope: 'brand', writePerm: 'sopWrite' },
  brand_settings: { scope: 'brand', writePerm: 'brandSettingsWrite' },
  materialCatalog: { scope: 'brand', writePerm: 'brandSettingsWrite' },
  storeRecipe: { scope: 'store', writePerm: 'storeRecipeWrite' },
  storeSopDoc: { scope: 'store', writePerm: 'storeSopWrite' },
  inventory: { scope: 'store', writePerm: 'inventoryWrite' },
  batch: { scope: 'store', writePerm: 'batchWrite' },
  stocktakeLog: { scope: 'store', writePerm: 'stocktakeSubmit' },
  store_settings: { scope: 'store', writePerm: 'storeSettingsManage' }
};

const BRAND_SETTING_KEYS = [
  'recipeCategories',
  'inventoryCategories',
  'prepCategories',
  'ingredientSnippets',
  'stepSnippets'
];
const STORE_SETTING_KEYS = [
  'expiryWarningMinutes',
  'expiryWarningDays',
  'hiddenBrandRecipeIds',
  'hiddenBrandSopIds',
  'printer'
];

let __cloudAutoPushTimer = null;
let __cloudPushInFlight = false;
let __skipCloudAutoPush = false;
let __cloudCachedMembers = [];
let __cloudAuthTab = 'login';

const CLOUD_OFFLINE_GUEST_KEY = 'teaspace_offline_guest';
let __authGateTab = 'login';
let __authGateRequestSeq = 0;

let __cloudConfigCache = null;
let __cloudConfigCacheRaw = undefined;

function loadCloudConfig() {
  const empty = {
    apiUrl: CLOUD_DEFAULT_API_URL,
    token: '',
    user: null,
    brand: null,
    store: null,
    stores: [],
    role: '',
    permissions: [],
    lastStoreId: '',
    lastUsername: '',
    lastEmail: '',
    dataVersion: 0,
    brandRev: 0,
    storeRev: 0,
    lastSyncAt: '',
    autoSync: true,
    pendingPush: false,
    pendingAt: '',
    lastPushError: '',
    conflictVersion: 0,
    clientId: '',
    syncRev: 0,
    syncMode: 'incremental'
  };
  try {
    const raw = localStorage.getItem(CLOUD_CONFIG_KEY);
    if (__cloudConfigCache && raw === __cloudConfigCacheRaw) {
      return { ...__cloudConfigCache };
    }
    const p = raw ? JSON.parse(raw) : {};
    const parsed = {
      ...empty,
      token: String(p.token || '').trim(),
      user: p.user && typeof p.user === 'object' ? p.user : null,
      brand: p.brand && typeof p.brand === 'object' ? p.brand : null,
      store: p.store && typeof p.store === 'object' ? p.store : null,
      stores: Array.isArray(p.stores) ? p.stores : [],
      role: String(p.role || (p.user && p.user.role) || '').trim(),
      permissions: Array.isArray(p.permissions) ? p.permissions : [],
      lastStoreId: String(p.lastStoreId || '').trim(),
      lastUsername: String(p.lastUsername || '').trim(),
      lastEmail: String(p.lastEmail || '').trim(),
      dataVersion: Number.isFinite(Number(p.dataVersion)) ? Number(p.dataVersion) : 0,
      brandRev: Number.isFinite(Number(p.brandRev)) ? Number(p.brandRev) : 0,
      storeRev: Number.isFinite(Number(p.storeRev)) ? Number(p.storeRev) : 0,
      lastSyncAt: String(p.lastSyncAt || ''),
      autoSync: p.autoSync !== false,
      pendingPush: Boolean(p.pendingPush),
      pendingAt: String(p.pendingAt || ''),
      lastPushError: String(p.lastPushError || ''),
      conflictVersion: Number.isFinite(Number(p.conflictVersion)) ? Number(p.conflictVersion) : 0,
      clientId: String(p.clientId || '').trim(),
      syncRev: Number.isFinite(Number(p.syncRev)) ? Number(p.syncRev) : 0,
      syncMode: String(p.syncMode || 'incremental')
    };
    __cloudConfigCache = parsed;
    __cloudConfigCacheRaw = raw;
    return { ...parsed };
  } catch (e) {
    __cloudConfigCache = null;
    __cloudConfigCacheRaw = undefined;
    return empty;
  }
}

function saveCloudConfig(patch) {
  const prev = loadCloudConfig();
  const next = {
    ...prev,
    ...(patch || {}),
    apiUrl: CLOUD_DEFAULT_API_URL
  };
  try {
    const serialized = JSON.stringify(next);
    localStorage.setItem(CLOUD_CONFIG_KEY, serialized);
    __cloudConfigCache = next;
    __cloudConfigCacheRaw = serialized;
  } catch (e) {
    __cloudConfigCache = null;
    __cloudConfigCacheRaw = undefined;
  }
  return { ...next };
}

function getCloudBaselineKey(storeId) {
  const sid = typeof sanitizeStoreIdForKey === 'function'
    ? sanitizeStoreIdForKey(storeId || (typeof getActiveStoreId === 'function' ? getActiveStoreId() : 'guest'))
    : String(storeId || 'guest').replace(/[^A-Za-z0-9_-]/g, '_');
  return `teaspace_cloud_baseline_${sid}_v1`;
}

function getCloudSyncMetaKey(storeId) {
  const sid = typeof sanitizeStoreIdForKey === 'function'
    ? sanitizeStoreIdForKey(storeId || (typeof getActiveStoreId === 'function' ? getActiveStoreId() : 'guest'))
    : String(storeId || 'guest').replace(/[^A-Za-z0-9_-]/g, '_');
  return `teaspace_cloud_meta_${sid}_v1`;
}

function clearCloudBaseline(storeId) {
  try { localStorage.removeItem(getCloudBaselineKey(storeId)); } catch (e) {}
  try { localStorage.removeItem(getCloudConflictsKey(storeId)); } catch (e) {}
}

function persistCurrentCloudMeta(storeId) {
  const sid = typeof sanitizeStoreIdForKey === 'function'
    ? sanitizeStoreIdForKey(storeId || (typeof getActiveStoreId === 'function' ? getActiveStoreId() : 'guest'))
    : 'guest';
  if (!sid || sid === 'guest') return;
  const cfg = loadCloudConfig();
  try {
    localStorage.setItem(getCloudSyncMetaKey(sid), JSON.stringify({
      dataVersion: Number(cfg.dataVersion || 0),
      brandRev: Number(cfg.brandRev || 0),
      storeRev: Number(cfg.storeRev || cfg.syncRev || 0),
      lastSyncAt: String(cfg.lastSyncAt || ''),
      autoSync: cfg.autoSync !== false,
      pendingPush: Boolean(cfg.pendingPush),
      pendingAt: String(cfg.pendingAt || ''),
      lastPushError: String(cfg.lastPushError || ''),
      conflictVersion: Number(cfg.conflictVersion || 0),
      syncRev: Number(cfg.syncRev || 0),
      syncMode: String(cfg.syncMode || '')
    }));
  } catch (e) {}
}

function restoreCloudMeta(storeId) {
  const sid = typeof sanitizeStoreIdForKey === 'function'
    ? sanitizeStoreIdForKey(storeId)
    : 'guest';
  const empty = {
    dataVersion: 0,
    brandRev: 0,
    storeRev: 0,
    lastSyncAt: '',
    autoSync: true,
    pendingPush: false,
    pendingAt: '',
    lastPushError: '',
    conflictVersion: 0,
    syncRev: 0,
    syncMode: ''
  };
  try {
    const raw = localStorage.getItem(getCloudSyncMetaKey(sid));
    if (!raw) return empty;
    const p = JSON.parse(raw) || {};
    return {
      dataVersion: Number.isFinite(Number(p.dataVersion)) ? Number(p.dataVersion) : 0,
      brandRev: Number.isFinite(Number(p.brandRev)) ? Number(p.brandRev) : 0,
      storeRev: Number.isFinite(Number(p.storeRev)) ? Number(p.storeRev) : (Number.isFinite(Number(p.syncRev)) ? Number(p.syncRev) : 0),
      lastSyncAt: String(p.lastSyncAt || ''),
      autoSync: p.autoSync !== false,
      pendingPush: Boolean(p.pendingPush),
      pendingAt: String(p.pendingAt || ''),
      lastPushError: String(p.lastPushError || ''),
      conflictVersion: Number.isFinite(Number(p.conflictVersion)) ? Number(p.conflictVersion) : 0,
      syncRev: Number.isFinite(Number(p.syncRev)) ? Number(p.syncRev) : 0,
      syncMode: String(p.syncMode || '')
    };
  } catch (e) {
    return empty;
  }
}

function getCloudClientId() {
  const cfg = loadCloudConfig();
  if (cfg.clientId) return cfg.clientId;
  const id = `web_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 10)}`;
  saveCloudConfig({ clientId: id });
  return id;
}

function clearCloudSession() {
  const prev = loadCloudConfig();
  __cloudCachedMembers = [];
  if (__cloudAutoPushTimer !== null) {
    clearTimeout(__cloudAutoPushTimer);
    __cloudAutoPushTimer = null;
  }
  if (__userAiPushTimer !== null) {
    clearTimeout(__userAiPushTimer);
    __userAiPushTimer = null;
  }
  return saveCloudConfig({
    apiUrl: CLOUD_DEFAULT_API_URL,
    token: '',
    user: null,
    store: null,
    lastStoreId: prev.lastStoreId || '',
    lastUsername: prev.lastUsername || (prev.user && prev.user.username) || '',
    lastEmail: prev.lastEmail || (prev.user && prev.user.email) || '',
    dataVersion: 0,
    brandRev: 0,
    storeRev: 0,
    lastSyncAt: '',
    pendingPush: false,
    pendingAt: '',
    lastPushError: '',
    conflictVersion: 0,
    syncRev: 0,
    syncMode: ''
  });
}

function isOfflineGuestMode() {
  try {
    return sessionStorage.getItem(CLOUD_OFFLINE_GUEST_KEY) === '1';
  } catch (e) {
    return false;
  }
}

function setOfflineGuestMode(enabled) {
  try {
    if (enabled) sessionStorage.setItem(CLOUD_OFFLINE_GUEST_KEY, '1');
    else sessionStorage.removeItem(CLOUD_OFFLINE_GUEST_KEY);
  } catch (e) {}
}

function resetTransientViewState() {
  if (typeof selectedSizes !== 'undefined') selectedSizes = {};
  if (typeof selectedPrepSizes !== 'undefined') selectedPrepSizes = {};
  if (typeof expandedRecipeId !== 'undefined') expandedRecipeId = null;
  if (typeof expandedKbId !== 'undefined') expandedKbId = null;
  if (typeof filters !== 'undefined') {
    filters = { recipes: '全部', inventory: '全部', expiry: '全部', kb: '全部' };
  }
  if (typeof searchQuery !== 'undefined') {
    searchQuery = '';
    const searchEl = document.getElementById('search-input');
    if (searchEl) searchEl.value = '';
  }
  // 切店时退出盘点模式并清理草稿，防止 A 店 counts 被带到 B 店提交改错库存
  if (typeof cancelInventoryStocktake === 'function') {
    try { cancelInventoryStocktake(); } catch (e) {}
  }
  if (typeof clearStocktakeDraft === 'function') {
    try { clearStocktakeDraft(); } catch (e) {}
  }
}

function switchToStoreSandbox(nextStoreId, initializeEmpty = false) {
  if (__userAiPushTimer !== null) {
    clearTimeout(__userAiPushTimer);
    __userAiPushTimer = null;
  }
  if (__cloudAutoPushTimer !== null) {
    clearTimeout(__cloudAutoPushTimer);
    __cloudAutoPushTimer = null;
  }
  // 本标签内存状态绑定的沙盒（双标签时 localStorage active 已被另一标签改掉，
  // 不能把本标签旧状态写进另一标签的门店沙盒）
  const prevSid = typeof getBoundStoreId === 'function' ? getBoundStoreId() : 'guest';
  const nextSid = typeof sanitizeStoreIdForKey === 'function' ? sanitizeStoreIdForKey(nextStoreId) : 'guest';
  if (prevSid && prevSid !== nextSid) {
    persistCurrentCloudMeta(prevSid);
    __skipCloudAutoPush = true;
    if (typeof saveState === 'function') saveState(prevSid);
    if (typeof saveAiMessages === 'function') saveAiMessages(prevSid);
    __skipCloudAutoPush = false;
  }
  if (typeof setActiveStoreId === 'function') setActiveStoreId(nextSid);
  if (initializeEmpty && typeof createEmptyStoreState === 'function') {
    state = createEmptyStoreState();
    aiMessages = [];
    clearCloudBaseline(nextSid);
    __skipCloudAutoPush = true;
    if (typeof saveState === 'function') saveState(nextSid);
    if (typeof saveAiMessages === 'function') saveAiMessages(nextSid);
    if (typeof saveCustomBg === 'function') saveCustomBg('', nextSid);
    __skipCloudAutoPush = false;
    saveCloudConfig({
      dataVersion: 0,
      lastSyncAt: '',
      pendingPush: false,
      pendingAt: '',
      lastPushError: '',
      conflictVersion: 0,
      syncRev: 0,
      syncMode: ''
    });
  } else {
    state = typeof loadState === 'function' ? loadState(nextSid, nextSid === 'guest') : state;
    aiMessages = typeof loadAiMessages === 'function' ? loadAiMessages(nextSid) : [];
    const meta = restoreCloudMeta(nextSid);
    saveCloudConfig(meta);
    if (typeof readCustomBgFromIDB === 'function' && !(state.settings && state.settings.customBgCleared)) {
      readCustomBgFromIDB(nextSid).then((bg) => {
        if ((typeof getActiveStoreId === 'function' ? getActiveStoreId() : 'guest') === nextSid && bg) {
          state.settings.customBg = bg;
          if (typeof applyTheme === 'function') applyTheme();
        }
      }).catch(() => {});
    }
  }
  resetTransientViewState();
  if (typeof applyTheme === 'function') applyTheme();
}

function hasPendingCloudPush() {
  return Boolean(loadCloudConfig().pendingPush);
}

function isCloudSignedIn() {
  const cfg = loadCloudConfig();
  return Boolean(cfg.token && cfg.user && cfg.store);
}

function hasCloudPermission(permKey) {
  const cfg = loadCloudConfig();
  if (!isCloudSignedIn()) return true; // 离线本地模式不拦截
  const perms = Array.isArray(cfg.permissions) ? cfg.permissions : [];
  if (perms.length > 0) return perms.includes(permKey);
  const role = cfg.role || (cfg.user && cfg.user.role) || 'viewer';
  if (role === 'brand_owner') return true;
  if (role === 'owner') return ['storeManage', 'memberManage', 'storeRecipeWrite', 'storeSopWrite', 'inventoryWrite', 'stocktakeSubmit', 'batchWrite', 'storeSettingsManage', 'printerBind', 'labelPrint', 'dataRead'].includes(permKey);
  if (role === 'manager') return ['inventoryWrite', 'stocktakeSubmit', 'batchWrite', 'labelPrint', 'dataRead'].includes(permKey);
  if (role === 'staff') return ['stocktakeSubmit', 'batchWrite', 'labelPrint', 'dataRead'].includes(permKey);
  return permKey === 'dataRead';
}

function isCloudBrandOwner() {
  const cfg = loadCloudConfig();
  // 品牌级权限不可覆盖授予单店成员，总账号身份只认 role，不认 brandManage 覆盖
  return Boolean(isCloudSignedIn() && (cfg.role === 'brand_owner' || (cfg.user && cfg.user.role === 'brand_owner')));
}

function isCloudOwner() {
  if (!isCloudSignedIn()) return false;
  return hasCloudPermission('storeManage') || isCloudBrandOwner();
}

function getCurrentCloudStoreId() {
  const cfg = loadCloudConfig();
  return String((cfg.store && cfg.store.storeId) || '').trim();
}

function getBoundSandboxStoreId() {
  return typeof getBoundStoreId === 'function' ? getBoundStoreId() : 'guest';
}

// 保存/推送前归属校验：本标签沙盒与云端会话门店不一致时拒绝，提示刷新
function assertCloudSandboxOwnership(silent) {
  if (!isCloudSignedIn()) return true;
  const cloudSid = getCurrentCloudStoreId();
  const boundSid = getBoundSandboxStoreId();
  if (cloudSid && boundSid && cloudSid !== boundSid) {
    if (!silent && typeof showToast === 'function') {
      showToast('检测到门店已在其他窗口切换，本窗口数据归属不一致，请刷新页面后再操作', true);
    }
    return false;
  }
  return true;
}

// STORE_MISMATCH 对齐：把服务端会话切回本标签沙盒门店（本地数据归属不变）
async function alignCloudSessionToLocalStore(localStoreId) {
  const res = await cloudCall('switchStore', { storeId: localStoreId });
  if (!res.ok) return res;
  const cfg = loadCloudConfig();
  saveCloudConfig({
    brand: res.brand || cfg.brand,
    store: res.store,
    stores: Array.isArray(res.stores) ? res.stores : cfg.stores,
    role: res.role || cfg.role,
    permissions: Array.isArray(res.permissions) ? res.permissions : cfg.permissions,
    lastStoreId: localStoreId
  });
  return res;
}

// 对齐到服务端门店：完整切沙盒（不拉取，调用方决定）
async function alignCloudSandboxToServerStore(serverStoreId) {
  const res = await cloudCall('switchStore', { storeId: serverStoreId });
  if (!res.ok) return res;
  const newStoreId = String((res.store && res.store.storeId) || serverStoreId).trim();
  switchToStoreSandbox(newStoreId, false);
  const meta = restoreCloudMeta(newStoreId);
  saveCloudConfig({
    ...meta,
    brand: res.brand || loadCloudConfig().brand,
    store: res.store,
    stores: Array.isArray(res.stores) ? res.stores : loadCloudConfig().stores,
    role: res.role || loadCloudConfig().role,
    permissions: Array.isArray(res.permissions) ? res.permissions : loadCloudConfig().permissions,
    lastStoreId: newStoreId
  });
  if (typeof state !== 'undefined' && state && state.account) {
    state.account.storeName = (res.store && res.store.name) || state.account.storeName;
    state.account.role = getCloudRoleLabel(res.role);
    __skipCloudAutoPush = true;
    if (typeof saveState === 'function') saveState(newStoreId);
    __skipCloudAutoPush = false;
  }
  return res;
}

// ---- guest 离线数据登录后提示导入到当前店（不自动合并）----
let __pendingGuestImportPrompt = false;
function readGuestSandboxCounts() {
  try {
    const raw = localStorage.getItem('teaspace_store_guest_state_v1');
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object') return null;
    const defIds = {};
    ['recipes', 'inventory', 'batches', 'sopDocs', 'materialCatalog', 'stocktakeLogs'].forEach((k) => {
      defIds[k] = new Set(((typeof DEFAULT_STATE !== 'undefined' && DEFAULT_STATE[k]) || []).map((x) => x && x.id));
    });
    const counts = {};
    let total = 0;
    Object.keys(defIds).forEach((k) => {
      const arr = Array.isArray(parsed[k]) ? parsed[k] : [];
      // 只算用户自建（非内置示例 id），避免每次登录都弹示例数据
      counts[k] = arr.filter((x) => x && !defIds[k].has(x.id)).length;
      total += counts[k];
    });
    return total > 0 ? { parsed, counts, total } : null;
  } catch (e) {
    return null;
  }
}
function maybePromptGuestImport() {
  if (!__pendingGuestImportPrompt || !isCloudSignedIn()) return;
  __pendingGuestImportPrompt = false;
  const guest = readGuestSandboxCounts();
  if (!guest) return;
  const cfg = loadCloudConfig();
  const promptKey = `teaspace_guest_import_prompted_${(cfg.user && cfg.user.userId) || ''}_${getCurrentCloudStoreId()}`;
  try {
    if (localStorage.getItem(promptKey)) return;
    localStorage.setItem(promptKey, '1');
  } catch (e) {}
  const storeName = (cfg.store && cfg.store.name) || '当前门店';
  const parts = [];
  if (guest.counts.recipes) parts.push(`配方 ${guest.counts.recipes} 条`);
  if (guest.counts.sopDocs) parts.push(`备料 ${guest.counts.sopDocs} 条`);
  if (guest.counts.inventory) parts.push(`原料 ${guest.counts.inventory} 条`);
  if (guest.counts.batches) parts.push(`效期批次 ${guest.counts.batches} 条`);
  if (guest.counts.stocktakeLogs) parts.push(`盘点记录 ${guest.counts.stocktakeLogs} 条`);
  if (guest.counts.materialCatalog) parts.push(`物料 ${guest.counts.materialCatalog} 条`);
  if (typeof openConfirmDialog !== 'function') return;
  openConfirmDialog({
    title: '导入离线数据？',
    message: `检测到离线模式下有自建数据（${parts.join('、')}）。是否导入到当前门店「${storeName}」？配方/备料将作为本店条目导入，不会自动合并，取消则保留在离线沙盒。`,
    confirmText: '导入到本店',
    cancelText: '暂不导入',
    icon: 'download',
    onConfirm: () => {
      const defIds = {};
      ['recipes', 'inventory', 'batches', 'sopDocs', 'materialCatalog', 'stocktakeLogs'].forEach((k) => {
        defIds[k] = new Set(((typeof DEFAULT_STATE !== 'undefined' && DEFAULT_STATE[k]) || []).map((x) => x && x.id));
      });
      let imported = 0;
      ['recipes', 'sopDocs', 'inventory', 'batches', 'stocktakeLogs'].forEach((k) => {
        if (!Array.isArray(state[k])) state[k] = [];
        const existIds = new Set(state[k].map((x) => x && x.id));
        (Array.isArray(guest.parsed[k]) ? guest.parsed[k] : []).forEach((item) => {
          if (!item || defIds[k].has(item.id) || existIds.has(item.id)) return;
          const copy = JSON.parse(JSON.stringify(item));
          if (k === 'recipes' || k === 'sopDocs') copy.origin = 'store';
          state[k].unshift(copy);
          imported += 1;
        });
      });
      if (hasCloudPermission('brandSettingsWrite') && Array.isArray(guest.parsed.materialCatalog)) {
        if (!Array.isArray(state.materialCatalog)) state.materialCatalog = [];
        const existIds = new Set(state.materialCatalog.map((x) => x && x.id));
        guest.parsed.materialCatalog.forEach((item) => {
          if (!item || defIds.materialCatalog.has(item.id) || existIds.has(item.id)) return;
          state.materialCatalog.unshift(JSON.parse(JSON.stringify(item)));
          imported += 1;
        });
      }
      if (imported > 0) {
        saveState();
        if (typeof render === 'function') render();
        if (typeof showToast === 'function') showToast(`已导入 ${imported} 条离线数据到「${storeName}」，将自动同步`);
      } else if (typeof showToast === 'function') {
        showToast('离线数据与本店已有条目重复，未导入');
      }
    }
  });
}

// 已按方案 A 移除全局顶部门店栏；切店入口仅在「我的」页多店时显示，保留空函数兼容旧调用
function renderCurrentStoreBar() {}

// 总部数据编辑提示：保存后全品牌门店生效
function renderBrandScopeHintHtml(kindLabel) {
  if (!isCloudSignedIn()) return '';
  return `<div class="variant-editor-card text-[12px] leading-relaxed" style="color: #B45309;">
    <p class="font-semibold">总部${escapeHtml(kindLabel || '数据')} · 全店生效</p>
    <p>这是品牌总部条目，保存后将同步到全品牌所有门店；如只想改本店，请新建本店条目或在本店隐藏总部条目。</p>
  </div>`;
}
function renderStoreScopeHintHtml(kindLabel) {
  if (!isCloudSignedIn()) return '';
  const cfg = loadCloudConfig();
  const storeName = (cfg.store && cfg.store.name) || '当前门店';
  return `<p class="text-[11.5px] leading-relaxed" style="color: var(--muted);">本店${escapeHtml(kindLabel || '条目')}，仅在「${escapeHtml(storeName)}」生效，不影响其他门店。</p>`;
}

function isCloudReadOnly() {
  if (!isCloudSignedIn()) return false;
  return !hasCloudPermission('recipeWrite')
    && !hasCloudPermission('sopWrite')
    && !hasCloudPermission('storeRecipeWrite')
    && !hasCloudPermission('storeSopWrite')
    && !hasCloudPermission('inventoryWrite')
    && !hasCloudPermission('batchWrite')
    && !hasCloudPermission('stocktakeSubmit')
    && !hasCloudPermission('storeSettingsManage');
}

function getCloudRoleLabel(role) {
  const map = {
    brand_owner: '总账号',
    owner: '店长',
    manager: '主管',
    staff: '店员',
    viewer: '只读'
  };
  return map[String(role || '')] || '只读';
}

function guardCloudWritable(actionDesc, permKey) {
  if (!isCloudSignedIn()) return true;
  if (permKey ? hasCloudPermission(permKey) : !isCloudReadOnly()) return true;
  if (typeof showToast === 'function') {
    showToast(`当前账号（${getCloudRoleLabel(loadCloudConfig().role)}）无权${actionDesc || '执行此操作'}`);
  }
  return false;
}

function applyReadOnlyChrome() {
  const ro = isCloudReadOnly();
  if (document.body) {
    document.body.classList.toggle('is-readonly-mode', ro);
  }
  const addBtn = document.getElementById('add-btn');
  if (addBtn) {
    addBtn.classList.toggle('hidden', ro);
  }
}

function formatCloudTime(iso) {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return String(iso);
  const pad = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

async function cloudCall(action, body = {}, opts = {}) {
  const cfg = loadCloudConfig();
  const url = String(opts.apiUrl || cfg.apiUrl || CLOUD_DEFAULT_API_URL).trim();
  if (!/^https:\/\//i.test(url)) {
    return { ok: false, error: '默认云端接口地址配置无效，请检查 js/cloud-sync.js 中的 CLOUD_DEFAULT_API_URL' };
  }
  const headers = { 'Content-Type': 'application/json' };
  const token = opts.token !== undefined ? opts.token : cfg.token;
  if (token) headers.Authorization = `Bearer ${token}`;
  const reqPayload = { action, ...(body || {}) };
  if (token && !reqPayload.token) {
    // 同时写入 JSON body，避免云网关剥离 Authorization 请求头导致返回「请先登录」
    reqPayload.token = token;
  }
  try {
    const resp = await fetch(url, {
      method: 'POST',
      headers,
      body: JSON.stringify(reqPayload)
    });
    const text = await resp.text();
    let json = null;
    try { json = text ? JSON.parse(text) : {}; } catch (e) {}
    if (!json || typeof json !== 'object') {
      return { ok: false, status: resp.status, error: `云端返回异常（HTTP ${resp.status}）` };
    }
    if (!resp.ok || json.ok === false) {
      return {
        ...json,
        ok: false,
        status: resp.status,
        code: json.code || '',
        serverStoreId: json.serverStoreId || '',
        currentVersion: json.currentVersion,
        error: json.error || `请求失败（HTTP ${resp.status}）`
      };
    }
    return { ...json, ok: true, status: resp.status };
  } catch (err) {
    const rawMsg = (err && err.message) || String(err);
    const isFileProtocol = typeof window !== 'undefined' && window.location && window.location.protocol === 'file:';
    if (isFileProtocol && /failed to fetch/i.test(rawMsg)) {
      return {
        ok: false,
        error: '当前通过本地文件（file://）直接打开，云端网关拦截了跨域请求（Origin: null）。请改用本地服务（如在项目目录运行 python3 -m http.server 8080 后访问 http://localhost:8080）或线上 HTTPS 地址登录。'
      };
    }
    return { ok: false, error: `网络请求失败：${rawMsg}` };
  }
}

async function cloudRegisterOwner({ apiUrl, brandName, storeName, username, password, displayName, deferHideAuthGate = false }) {
  const res = await cloudCall('registerOwner', { brandName: brandName || storeName, storeName, username, password, displayName }, { apiUrl, token: '' });
  if (res.ok) {
    if (getBoundSandboxStoreId() === 'guest' && readGuestSandboxCounts()) __pendingGuestImportPrompt = true;
    const newStoreId = String((res.store && res.store.storeId) || '').trim();
    switchToStoreSandbox(newStoreId, true);
    setOfflineGuestMode(false);
    hideCloudOfflineBanner();
    const role = res.role || (res.user && res.user.role) || 'brand_owner';
    saveCloudConfig({
      apiUrl: CLOUD_DEFAULT_API_URL,
      token: res.token,
      user: res.user,
      brand: res.brand || null,
      store: res.store,
      stores: Array.isArray(res.stores) ? res.stores : (res.store ? [res.store] : []),
      role,
      permissions: Array.isArray(res.permissions) ? res.permissions : [],
      lastStoreId: newStoreId,
      dataVersion: 0,
      brandRev: 0,
      storeRev: 0,
      syncRev: 0,
      syncMode: 'incremental',
      lastSyncAt: '',
      pendingPush: false,
      pendingAt: '',
      lastPushError: '',
      conflictVersion: 0
    });
    state.account.storeName = (res.store && res.store.name) || storeName || '';
    state.account.userName = (res.user && res.user.displayName) || displayName || '品牌主';
    state.account.role = getCloudRoleLabel(role);
    state.account.phone = '';
    state.account.avatar = '';
    state.account.loggedIn = true;
    __skipCloudAutoPush = true;
    saveState(newStoreId);
    __skipCloudAutoPush = false;
    if (!deferHideAuthGate) hideAuthGate();
    setTimeout(() => maybePromptGuestImport(), 600);
  }
  return res;
}

function isValidEmailAddress(raw) {
  const email = String(raw || '').trim().toLowerCase();
  return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email) && email.length <= 120;
}

function getUserBgFileIdKey(userId) {
  const uid = String(userId || '').trim().replace(/[^A-Za-z0-9_-]/g, '_');
  return uid ? `teaspace_user_bg_fid_${uid}` : '';
}

function getCachedUserBgFileId(userId) {
  const key = getUserBgFileIdKey(userId);
  if (!key) return '';
  try { return String(localStorage.getItem(key) || '').trim(); } catch (e) { return ''; }
}

function setCachedUserBgFileId(userId, fileId) {
  const key = getUserBgFileIdKey(userId);
  if (!key) return;
  try {
    const clean = String(fileId || '').trim();
    if (clean) localStorage.setItem(key, clean);
    else localStorage.removeItem(key);
  } catch (e) {}
}

let __skipAiMessagesCloudPush = false;
let __userAiPushTimer = null;

function sanitizeBgDataUrl(raw) {
  const s = String(raw || '').trim();
  if (!s || s.length > 3 * 1024 * 1024) return '';
  return /^data:image\/(png|jpe?g|webp);base64,/i.test(s) ? s : '';
}

function downloadRemoteBgAsDataUrl(url) {
  return fetch(url, { method: 'GET', mode: 'cors' })
    .then((resp) => {
      if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
      return resp.blob();
    })
    .then((blob) => new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(String(reader.result || ''));
      reader.onerror = () => reject(reader.error || new Error('read failed'));
      reader.readAsDataURL(blob);
    }));
}

function getPendingUserSyncKey(userId) {
  const uid = String(userId || '').trim().replace(/[^A-Za-z0-9_-]/g, '_');
  return uid ? `teaspace_user_pending_sync_${uid}` : '';
}

function getCurrentCloudUserId() {
  const cfg = loadCloudConfig();
  return String((cfg.user && cfg.user.userId) || '').trim();
}

function loadPendingUserSyncFields(userId) {
  const key = getPendingUserSyncKey(userId !== undefined ? userId : getCurrentCloudUserId());
  if (!key) return new Set();
  try {
    const raw = localStorage.getItem(key);
    const arr = raw ? JSON.parse(raw) : [];
    return new Set(Array.isArray(arr) ? arr.filter(x => typeof x === 'string' && x) : []);
  } catch (e) {
    return new Set();
  }
}

function savePendingUserSyncFields(userId, fieldsSet) {
  const key = getPendingUserSyncKey(userId !== undefined ? userId : getCurrentCloudUserId());
  if (!key) return;
  try {
    const arr = Array.from(fieldsSet || []);
    if (arr.length === 0) localStorage.removeItem(key);
    else localStorage.setItem(key, JSON.stringify(arr));
  } catch (e) {}
}

const __userSyncSeq = {};

function markUserSyncPending(field) {
  if (!field || !isCloudSignedIn()) return;
  const uid = getCurrentCloudUserId();
  if (!uid) return;
  const k = String(field);
  __userSyncSeq[k] = (__userSyncSeq[k] || 0) + 1;
  const fields = loadPendingUserSyncFields(uid);
  fields.add(k);
  savePendingUserSyncFields(uid, fields);
}

function clearUserSyncPending(field, reqSeq) {
  if (!field) return;
  const k = String(field);
  if (reqSeq !== undefined && reqSeq !== (__userSyncSeq[k] || 0)) return;
  const uid = getCurrentCloudUserId();
  if (!uid) return;
  const fields = loadPendingUserSyncFields(uid);
  if (fields.delete(k)) {
    savePendingUserSyncFields(uid, fields);
  }
}

function isUserSyncPending(field, userId) {
  const uid = userId !== undefined ? String(userId || '').trim() : getCurrentCloudUserId();
  if (!uid) return false;
  return loadPendingUserSyncFields(uid).has(String(field));
}

function hasPendingUserSync() {
  if (!isCloudSignedIn()) return false;
  return loadPendingUserSyncFields(getCurrentCloudUserId()).size > 0;
}

let __userSyncFlushInFlight = false;
async function flushPendingUserSyncFields(opts = {}) {
  if (!isCloudSignedIn() || __userSyncFlushInFlight) return { ok: true, skipped: true };
  const uid = getCurrentCloudUserId();
  const pending = loadPendingUserSyncFields(uid);
  if (pending.size === 0) return { ok: true, skipped: true };
  __userSyncFlushInFlight = true;
  let allOk = true;
  try {
    if (pending.has('profile') && typeof state !== 'undefined' && state && state.account) {
      const res = await cloudUpdateProfile({
        displayName: state.account.userName,
        phone: state.account.phone,
        avatar: state.account.avatar
      });
      if (!res.ok) allOk = false;
    }
    if (pending.has('customBg') && typeof state !== 'undefined' && state && state.settings) {
      const cleared = state.settings.customBgCleared === true;
      let bgData = cleared ? '' : (state.settings.customBg || '');
      if (!cleared && !bgData) {
        try {
          const bgPromise = (typeof __earlyBgPromise !== 'undefined' && __earlyBgPromise)
            ? __earlyBgPromise
            : (typeof readCustomBgFromIDB === 'function' ? readCustomBgFromIDB() : Promise.resolve(''));
          bgData = await bgPromise;
        } catch (e) {
          bgData = '';
        }
      }
      if (cleared || bgData) {
        const res = await cloudUploadUserBg(cleared ? '' : bgData, cleared);
        if (!res.ok) allOk = false;
      }
    }
    const prefsPatch = {};
    if (pending.has('themeMode') && typeof state !== 'undefined' && state && state.settings) {
      prefsPatch.themeMode = state.settings.themeMode || 'auto';
    }
    if (pending.has('accentColor') && typeof state !== 'undefined' && state && state.settings) {
      prefsPatch.accentColor = state.settings.accentColor || '';
    }
    if (pending.has('aiConfig') && typeof state !== 'undefined' && state && state.settings) {
      prefsPatch.aiConfig = state.settings.ai;
    }
    if (Object.keys(prefsPatch).length > 0) {
      const res = await cloudUpdateUserPrefs(prefsPatch);
      if (!res.ok) allOk = false;
    }
    if (pending.has('aiMessages')) {
      const res = await cloudPushUserAiMessages(typeof aiMessages !== 'undefined' ? aiMessages : []);
      if (!res.ok) allOk = false;
    }
    return { ok: allOk };
  } finally {
    __userSyncFlushInFlight = false;
  }
}

function applySelfUserPayload(user) {
  if (!user || typeof user !== 'object') return;
  const userId = String(user.userId || '').trim();
  const profilePending = isUserSyncPending('profile', userId);
  const themePending = isUserSyncPending('themeMode', userId);
  const accentPending = isUserSyncPending('accentColor', userId);
  const bgPending = isUserSyncPending('customBg', userId);
  const aiConfigPending = isUserSyncPending('aiConfig', userId);
  let changed = false;

  if (typeof state !== 'undefined' && state && state.account) {
    if (!profilePending) {
      const nextName = String(user.displayName || user.username || '').trim();
      if (nextName && nextName !== state.account.userName) {
        state.account.userName = nextName;
        changed = true;
      }
      if (typeof user.phone === 'string' && user.phone !== state.account.phone) {
        state.account.phone = user.phone;
        changed = true;
      }
      if (typeof user.avatar === 'string') {
        const cleanAv = typeof sanitizeAvatarDataUrl === 'function' ? sanitizeAvatarDataUrl(user.avatar) : user.avatar;
        if (cleanAv !== state.account.avatar) {
          state.account.avatar = cleanAv;
          changed = true;
        }
      }
    }
    if (user.role) {
      const nextRole = getCloudRoleLabel(user.role);
      if (state.account.role !== nextRole) {
        state.account.role = nextRole;
        changed = true;
      }
    }
  }

  if (user.prefs && typeof user.prefs === 'object' && typeof state !== 'undefined' && state && state.settings) {
    const p = user.prefs;
    if (!themePending && (p.themeMode === 'auto' || p.themeMode === 'light' || p.themeMode === 'dark')) {
      if (state.settings.themeMode !== p.themeMode) {
        state.settings.themeMode = p.themeMode;
        changed = true;
      }
    }
    if (!accentPending && typeof p.accentColor === 'string') {
      const cleanAccent = typeof sanitizeAccentColor === 'function' ? sanitizeAccentColor(p.accentColor) : p.accentColor;
      if (state.settings.accentColor !== cleanAccent) {
        state.settings.accentColor = cleanAccent;
        changed = true;
      }
    }
    if (!bgPending && typeof p.customBgFileId === 'string') {
      const remoteFid = p.customBgFileId.trim();
      const cachedFid = getCachedUserBgFileId(userId);
      const seqAtStart = window.__customBgMutationSeq || 0;
      if (!remoteFid) {
        if (cachedFid) {
          setCachedUserBgFileId(userId, '');
          state.settings.customBg = '';
          state.settings.customBgCleared = true;
          if (typeof saveCustomBg === 'function') saveCustomBg('');
          changed = true;
        }
      } else if (remoteFid !== cachedFid && p.customBgUrl) {
        downloadRemoteBgAsDataUrl(p.customBgUrl).then((dataUrl) => {
          if ((window.__customBgMutationSeq || 0) !== seqAtStart) return;
          if (isUserSyncPending('customBg', userId)) return;
          const safe = sanitizeBgDataUrl(dataUrl);
          if (!safe) return;
          state.settings.customBg = safe;
          state.settings.customBgCleared = false;
          setCachedUserBgFileId(userId, remoteFid);
          if (typeof saveCustomBg === 'function') saveCustomBg(safe);
          __skipCloudAutoPush = true;
          if (typeof saveState === 'function') saveState();
          __skipCloudAutoPush = false;
          if (typeof applyTheme === 'function') applyTheme();
          if (typeof activeTab !== 'undefined' && activeTab === 'profile' && typeof renderProfile === 'function') {
            renderProfile();
            if (typeof refreshIcons === 'function') refreshIcons();
          }
        }).catch(() => {});
      }
    }
  }

  if (!aiConfigPending && user.aiConfig && typeof user.aiConfig === 'object' && typeof state !== 'undefined' && state && state.settings) {
    const curAi = state.settings.ai && typeof state.settings.ai === 'object' ? state.settings.ai : {};
    const mergedAi = typeof sanitizeAiSettings === 'function'
      ? sanitizeAiSettings({ ...curAi, ...user.aiConfig })
      : { ...curAi, ...user.aiConfig };
    if (JSON.stringify(mergedAi) !== JSON.stringify(curAi)) {
      state.settings.ai = mergedAi;
      changed = true;
    }
  }

  if (changed) {
    __skipCloudAutoPush = true;
    if (typeof saveState === 'function') saveState();
    __skipCloudAutoPush = false;
    if (typeof applyTheme === 'function') applyTheme();
  }
}

async function cloudUpdateProfile({ displayName, phone, avatar } = {}) {
  if (!isCloudSignedIn()) return { ok: false, skipped: true };
  const reqSeq = __userSyncSeq.profile || 0;
  const body = {};
  if (displayName !== undefined) body.displayName = String(displayName || '').trim();
  if (phone !== undefined) body.phone = String(phone || '').trim();
  if (avatar !== undefined) body.avatar = String(avatar || '');
  const res = await cloudCall('updateProfile', body);
  if (res.ok) {
    clearUserSyncPending('profile', reqSeq);
    if (res.user) saveCloudConfig({ user: res.user });
  }
  return res;
}

async function cloudUploadUserBg(dataUrl, clear = false) {
  if (!isCloudSignedIn()) return { ok: false, skipped: true };
  const reqSeq = __userSyncSeq.customBg || 0;
  const cfg = loadCloudConfig();
  const userId = String((cfg.user && cfg.user.userId) || '').trim();
  const res = await cloudCall('uploadUserBg', clear ? { clear: true } : { dataUrl: String(dataUrl || '') });
  if (res.ok) {
    clearUserSyncPending('customBg', reqSeq);
    const nextFid = String(res.customBgFileId || '').trim();
    setCachedUserBgFileId(userId, nextFid);
    const nextUser = {
      ...(cfg.user || {}),
      prefs: {
        ...((cfg.user && cfg.user.prefs) || {}),
        ...(res.prefs || {}),
        customBgFileId: nextFid,
        customBgUrl: String(res.customBgUrl || '')
      }
    };
    saveCloudConfig({ user: nextUser });
  }
  return res;
}

async function cloudUpdateUserPrefs(patch = {}) {
  if (!isCloudSignedIn()) return { ok: false, skipped: true };
  const seqMap = {
    themeMode: __userSyncSeq.themeMode || 0,
    accentColor: __userSyncSeq.accentColor || 0,
    aiConfig: __userSyncSeq.aiConfig || 0
  };
  const res = await cloudCall('updateUserPrefs', patch);
  if (res.ok) {
    ['themeMode', 'accentColor', 'aiConfig'].forEach((k) => {
      if (Object.prototype.hasOwnProperty.call(patch, k)) {
        clearUserSyncPending(k, seqMap[k]);
      }
    });
    if (res.user) saveCloudConfig({ user: res.user });
  }
  return res;
}

async function cloudPullUserAiMessages() {
  if (!isCloudSignedIn()) return { ok: false, skipped: true };
  if (isUserSyncPending('aiMessages')) return { ok: true, skipped: true };
  const res = await cloudCall('syncUserAiMessages', { mode: 'pull' });
  if (!res.ok) return res;
  if (isUserSyncPending('aiMessages')) return { ok: true, skipped: true };
  if (Array.isArray(res.messages)) {
    const normalized = res.messages
      .filter(m => m && (m.role === 'user' || m.role === 'ai' || typeof m.isUser === 'boolean') && typeof m.text === 'string')
      .map(m => ({
        role: m.role === 'user' || m.isUser ? 'user' : 'ai',
        text: m.text,
        source: m.source || undefined,
        cards: Array.isArray(m.cards) ? m.cards : undefined
      }))
      .slice(-100);
    if (typeof aiMessages !== 'undefined') {
      aiMessages = normalized;
      __skipAiMessagesCloudPush = true;
      if (typeof saveAiMessages === 'function') saveAiMessages();
      __skipAiMessagesCloudPush = false;
      if (typeof activeTab !== 'undefined' && activeTab === 'ai' && typeof renderAi === 'function') {
        renderAi();
        if (typeof refreshIcons === 'function') refreshIcons();
      }
    }
  }
  return res;
}

async function cloudPushUserAiMessages(messages) {
  if (!isCloudSignedIn()) return { ok: false, skipped: true };
  const reqSeq = __userSyncSeq.aiMessages || 0;
  const list = Array.isArray(messages) ? messages : (typeof aiMessages !== 'undefined' ? aiMessages : []);
  const clean = list
    .filter(m => m && !m.pending && (m.role === 'user' || m.role === 'ai') && typeof m.text === 'string')
    .slice(-100)
    .map(m => ({
      role: m.role,
      isUser: m.role === 'user',
      text: String(m.text || '').slice(0, 8000),
      source: m.source ? String(m.source) : undefined,
      cards: Array.isArray(m.cards) ? m.cards : undefined
    }));
  const res = await cloudCall('syncUserAiMessages', { mode: 'push', messages: clean });
  if (res.ok) {
    clearUserSyncPending('aiMessages', reqSeq);
  }
  return res;
}

function scheduleUserAiMessagesPush() {
  if (__skipAiMessagesCloudPush || !isCloudSignedIn()) return;
  markUserSyncPending('aiMessages');
  if (__userAiPushTimer !== null) clearTimeout(__userAiPushTimer);
  __userAiPushTimer = setTimeout(() => {
    __userAiPushTimer = null;
    cloudPushUserAiMessages().catch(() => {});
  }, 1500);
}

function applyCloudAuthSession(res, deferHideAuthGate = false) {
  const newStoreId = String((res.store && res.store.storeId) || '').trim();
  if (getBoundSandboxStoreId() === 'guest' && readGuestSandboxCounts()) {
    __pendingGuestImportPrompt = true;
  }
  switchToStoreSandbox(newStoreId, false);
  setOfflineGuestMode(false);
  hideCloudOfflineBanner();
  const meta = restoreCloudMeta(newStoreId);
  const role = res.role || (res.user && res.user.role) || 'viewer';
  saveCloudConfig({
    ...meta,
    apiUrl: CLOUD_DEFAULT_API_URL,
    token: res.token,
    user: res.user,
    brand: res.brand || null,
    store: res.store,
    stores: Array.isArray(res.stores) ? res.stores : (res.store ? [res.store] : []),
    role,
    permissions: Array.isArray(res.permissions) ? res.permissions : [],
    lastStoreId: newStoreId,
    lastUsername: String((res.user && res.user.username) || '').trim(),
    lastEmail: String((res.user && res.user.email) || '').trim(),
    syncMode: 'incremental',
    brandRev: Number(meta.brandRev || 0),
    storeRev: Number(meta.storeRev || meta.syncRev || 0),
    dataVersion: Math.max(meta.dataVersion || 0, Number((res.store && res.store.dataVersion) || 0))
  });
  state.account.storeName = (res.store && res.store.name) || state.account.storeName;
  state.account.userName = (res.user && res.user.displayName) || (res.user && res.user.username) || state.account.userName;
  state.account.role = getCloudRoleLabel(role);
  state.account.loggedIn = true;
  applySelfUserPayload(res.user);
  __skipCloudAutoPush = true;
  saveState(newStoreId);
  __skipCloudAutoPush = false;
  cloudPullUserAiMessages().catch(() => {});
  if (!deferHideAuthGate) hideAuthGate();
}

async function cloudLogin({ apiUrl, username, password, deferHideAuthGate = false }) {
  const lastStoreId = loadCloudConfig().lastStoreId || '';
  const res = await cloudCall('login', { username, password, ...(lastStoreId ? { storeId: lastStoreId } : {}) }, { apiUrl, token: '' });
  if (res.ok) {
    applyCloudAuthSession(res, deferHideAuthGate);
  }
  return res;
}

async function cloudRefreshSession() {
  const cfg = loadCloudConfig();
  if (!cfg.token) return { ok: false, error: '未登录' };
  const res = await cloudCall('me');
  if (res.ok) {
    const newStoreId = String((res.store && res.store.storeId) || '').trim();
    const role = res.role || (res.user && res.user.role) || cfg.role || 'viewer';
    const boundSid = getBoundSandboxStoreId();
    if (newStoreId && boundSid !== 'guest' && newStoreId !== boundSid) {
      // 服务端会话门店已变（停用/删除/被移出后落其他店，或另一窗口切店）：
      // 走完整切店（切沙盒+恢复该店同步元数据+拉取），不能只改配置串数据
      if (__cloudAutoPushTimer !== null) {
        clearTimeout(__cloudAutoPushTimer);
        __cloudAutoPushTimer = null;
      }
      switchToStoreSandbox(newStoreId, false);
      const meta = restoreCloudMeta(newStoreId);
      saveCloudConfig({
        ...meta,
        user: res.user,
        brand: res.brand || cfg.brand || null,
        store: res.store,
        stores: Array.isArray(res.stores) ? res.stores : cfg.stores,
        role,
        permissions: Array.isArray(res.permissions) ? res.permissions : cfg.permissions,
        lastStoreId: newStoreId
      });
      if (typeof state !== 'undefined' && state && state.account) {
        state.account.storeName = (res.store && res.store.name) || state.account.storeName;
        state.account.role = getCloudRoleLabel(role);
        __skipCloudAutoPush = true;
        saveState(newStoreId);
        __skipCloudAutoPush = false;
      }
      applySelfUserPayload(res.user);
      await cloudIncrementalPull({ preferRemote: true }).catch(() => {});
      if (typeof render === 'function') render();
    } else {
      if (newStoreId && boundSid === 'guest') {
        switchToStoreSandbox(newStoreId, false);
      }
      saveCloudConfig({
        user: res.user,
        brand: res.brand || cfg.brand || null,
        store: res.store,
        stores: Array.isArray(res.stores) ? res.stores : cfg.stores,
        role,
        permissions: Array.isArray(res.permissions) ? res.permissions : cfg.permissions,
        lastStoreId: newStoreId || cfg.lastStoreId || '',
        dataVersion: Number((res.store && res.store.dataVersion) || cfg.dataVersion || 0)
      });
      applySelfUserPayload(res.user);
    }
    cloudPullUserAiMessages().catch(() => {});
    hideCloudOfflineBanner();
    applyReadOnlyChrome();
  } else if (res.status === 401 || res.status === 403) {
    clearCloudSession();
    applyReadOnlyChrome();
  } else {
    return { ...res, offline: true };
  }
  return res;
}

async function cloudLogout() {
  const cfg = loadCloudConfig();
  const currentStoreId = (cfg.store && cfg.store.storeId) || (typeof getActiveStoreId === 'function' ? getActiveStoreId() : 'guest');
  if (currentStoreId && currentStoreId !== 'guest') {
    persistCurrentCloudMeta(currentStoreId);
    __skipCloudAutoPush = true;
    if (typeof saveState === 'function') saveState(currentStoreId);
    if (typeof saveAiMessages === 'function') saveAiMessages(currentStoreId);
    __skipCloudAutoPush = false;
  }
  if (cfg.token) {
    await cloudCall('logout').catch(() => {});
  }
  clearCloudSession();
  // 退出后切回离线 guest 沙盒，原门店本地缓存完整保留
  switchToStoreSandbox('guest', false);
  if (typeof state !== 'undefined' && state && state.account) {
    state.account.loggedIn = false;
    __skipCloudAutoPush = true;
    if (typeof saveState === 'function') saveState('guest');
    __skipCloudAutoPush = false;
  }
  setOfflineGuestMode(false);
  hideCloudOfflineBanner();
  applyReadOnlyChrome();
  showAuthGate('login');
  return { ok: true };
}

async function cloudChangePassword(oldPassword, newPassword) {
  return cloudCall('changePassword', { oldPassword, newPassword });
}

async function cloudSendEmailCode(email, purpose, apiUrl) {
  const opts = {};
  if (apiUrl) opts.apiUrl = apiUrl;
  if (purpose !== 'bind') opts.token = '';
  return cloudCall('sendEmailCode', { email, purpose }, opts);
}

async function cloudBindEmail(email, code) {
  const res = await cloudCall('bindEmail', { email, code });
  if (res.ok && res.user) {
    saveCloudConfig({ user: res.user });
  }
  return res;
}

async function cloudResetPasswordByEmail({ apiUrl, email, code, newPassword }) {
  return cloudCall('resetPasswordByEmail', { email, code, newPassword }, { apiUrl, token: '' });
}

async function cloudLoginByEmailCode({ apiUrl, email, code, deferHideAuthGate = false }) {
  const lastStoreId = loadCloudConfig().lastStoreId || '';
  const res = await cloudCall('loginByEmailCode', { email, code, ...(lastStoreId ? { storeId: lastStoreId } : {}) }, { apiUrl, token: '' });
  if (res.ok) {
    applyCloudAuthSession(res, deferHideAuthGate);
  }
  return res;
}

async function cloudListMyStores() {
  const res = await cloudCall('listMyStores');
  if (res.ok && Array.isArray(res.stores)) {
    saveCloudConfig({ stores: res.stores, brand: res.brand || loadCloudConfig().brand });
  }
  return res;
}

async function cloudCreateStore(name) {
  const res = await cloudCall('createStore', { name });
  if (res.ok && res.store) {
    const cfg = loadCloudConfig();
    saveCloudConfig({ stores: [...(cfg.stores || []), res.store] });
  }
  return res;
}

async function cloudUpdateStoreStatus(storeId, status) {
  return cloudCall('updateStoreStatus', { storeId, status });
}

async function cloudSwitchStore(storeId, opts = {}) {
  const targetStoreId = String(storeId || '').trim();
  if (!targetStoreId) return { ok: false, error: '缺少门店' };
  if (__cloudAutoPushTimer !== null) {
    clearTimeout(__cloudAutoPushTimer);
    __cloudAutoPushTimer = null;
  }
  // 切店先推当前店 pending，避免改动留在旧沙盒被遗忘；推送失败/冲突则取消切换
  if (!opts.skipPendingPush && isCloudSignedIn() && !isCloudReadOnly()
    && targetStoreId !== getCurrentCloudStoreId() && hasPendingCloudPush()) {
    const pushRes = await cloudIncrementalPush();
    if (!pushRes.ok || (Array.isArray(pushRes.conflicts) && pushRes.conflicts.length > 0)) {
      return {
        ok: false,
        error: pushRes.ok
          ? '当前门店有同步冲突，请先在「门店云同步」处理后再切换'
          : `当前门店待同步改动推送失败（${pushRes.error || '网络异常'}），已取消切换`
      };
    }
  }
  const res = await alignCloudSandboxToServerStore(targetStoreId);
  if (!res.ok) return res;
  // brandRev/storeRev 以该店 meta 为准后全量 preferRemote 拉取对齐
  saveCloudConfig({ brandRev: 0, storeRev: 0 });
  if (!opts.skipPull) {
    await cloudIncrementalPull({ preferRemote: true }).catch(() => {});
  }
  applyReadOnlyChrome();
  return res;
}

async function cloudListMembers(storeId) {
  const res = await cloudCall('listMembers', storeId ? { storeId } : {});
  if (res.ok) __cloudCachedMembers = Array.isArray(res.members) ? res.members : [];
  return res;
}

async function cloudListBrandMembers(storeId) {
  const res = await cloudCall('listBrandMembers', storeId ? { storeId } : {});
  if (res.ok) __cloudCachedMembers = Array.isArray(res.members) ? res.members : [];
  return res;
}

async function cloudCreateMember({ username, password, displayName, role, storeId, permissions }) {
  return cloudCall('createMember', {
    username, password, displayName, role,
    storeId: storeId || getCurrentCloudStoreId(),
    permissions
  });
}

async function cloudUpdateMember(patch) {
  const body = { ...(patch || {}) };
  if (!body.storeId) body.storeId = getCurrentCloudStoreId();
  if (body.userId && !body.targetUserId) body.targetUserId = body.userId;
  return cloudCall('updateMember', body);
}

async function cloudAddMembership({ username, userId, storeId, role, permissions }) {
  return cloudCall('addMembership', { username, userId, storeId: storeId || getCurrentCloudStoreId(), role, permissions });
}

async function cloudRemoveMemberFromStore(userId, storeId) {
  return cloudCall('removeMemberFromStore', { userId, storeId: storeId || getCurrentCloudStoreId() });
}

async function cloudTransferMemberStore({ userId, fromStoreId, toStoreId, role }) {
  return cloudCall('transferMemberStore', { userId, fromStoreId, toStoreId, role });
}

async function cloudDisableAccount(userId, active) {
  return cloudCall('disableAccount', { userId, active: Boolean(active) });
}

async function cloudRenameBrand(name) {
  const res = await cloudCall('renameBrand', { name });
  if (res.ok && res.brand) saveCloudConfig({ brand: res.brand });
  return res;
}

async function cloudDeleteStore(storeId, confirmName) {
  return cloudCall('deleteStore', { storeId, confirmName });
}

async function cloudRestoreStore(storeId) {
  return cloudCall('restoreStore', { storeId });
}

async function cloudListDeletedStores() {
  return cloudCall('listDeletedStores');
}

async function cloudListAuditLogs(offset = 0, limit = 50) {
  return cloudCall('listAuditLogs', { offset, limit });
}

async function cloudTransferBrandOwner(toUserId, password) {
  return cloudCall('transferBrandOwner', { toUserId, password });
}

async function cloudDeleteAccount({ mode = 'self', password, confirmBrandName = '' }) {
  const res = await cloudCall('deleteAccount', { mode, password, confirmBrandName });
  if (res.ok) {
    clearCloudSession();
    switchToStoreSandbox('guest', false);
    if (typeof state !== 'undefined' && state && state.account) {
      state.account.loggedIn = false;
      __skipCloudAutoPush = true;
      if (typeof saveState === 'function') saveState('guest');
      __skipCloudAutoPush = false;
    }
    setOfflineGuestMode(false);
    hideCloudOfflineBanner();
    applyReadOnlyChrome();
    showAuthGate('login');
  }
  return res;
}

async function cloudUpdateStoreName(name, storeId) {
  const targetStoreId = storeId || getCurrentCloudStoreId();
  const res = await cloudCall('updateStoreName', { name, storeId: targetStoreId });
  if (res.ok && res.store) {
    const cfg = loadCloudConfig();
    const stores = (cfg.stores || []).map((st) => (st && st.storeId === res.store.storeId ? res.store : st));
    const isCurrent = res.store.storeId === getCurrentCloudStoreId();
    saveCloudConfig({ stores, ...(isCurrent ? { store: res.store } : {}) });
    if (isCurrent) {
      state.account.storeName = res.store.name;
      __skipCloudAutoPush = true;
      saveState();
      __skipCloudAutoPush = false;
    }
  }
  return res;
}

function buildCloudSyncPayload() {
  const clone = JSON.parse(JSON.stringify(state));
  const settings = clone.settings && typeof clone.settings === 'object' ? clone.settings : {};
  const p = settings.printer && typeof settings.printer === 'object' ? settings.printer : {};
  // 仅同步门店业务数据与非敏感打印机参数，绝不上传 user / ukey / bind key / apiKey / customBg
  const safePrinter = {
    enabled: Boolean(p.enabled),
    region: p.region === 'intl' ? 'intl' : 'cn',
    sn: String(p.sn || '').trim(),
    paperWidth: Number.isFinite(Number(p.paperWidth)) ? Number(p.paperWidth) : 40,
    paperHeight: Number.isFinite(Number(p.paperHeight)) ? Number(p.paperHeight) : 30,
    direction: Number(p.direction) === 0 ? 0 : 1,
    copies: Number.isFinite(Number(p.copies)) ? Number(p.copies) : 1
  };
  return {
    recipes: Array.isArray(clone.recipes) ? clone.recipes : [],
    inventory: Array.isArray(clone.inventory) ? clone.inventory : [],
    batches: Array.isArray(clone.batches) ? clone.batches : [],
    sopDocs: Array.isArray(clone.sopDocs) ? clone.sopDocs : [],
    materialCatalog: Array.isArray(clone.materialCatalog) ? clone.materialCatalog : [],
    stocktakeLogs: Array.isArray(clone.stocktakeLogs) ? clone.stocktakeLogs : [],
    settings: {
      expiryWarningMinutes: settings.expiryWarningMinutes,
      expiryWarningDays: settings.expiryWarningDays,
      hiddenBrandRecipeIds: Array.isArray(settings.hiddenBrandRecipeIds) ? settings.hiddenBrandRecipeIds : [],
      hiddenBrandSopIds: Array.isArray(settings.hiddenBrandSopIds) ? settings.hiddenBrandSopIds : [],
      recipeCategories: settings.recipeCategories,
      inventoryCategories: settings.inventoryCategories,
      prepCategories: settings.prepCategories,
      ingredientSnippets: settings.ingredientSnippets,
      stepSnippets: settings.stepSnippets,
      printer: safePrinter
    }
  };
}

function mergeSyncedPrinterSettings(localPrinter, remotePrinter) {
  const lp = localPrinter && typeof localPrinter === 'object' ? localPrinter : {};
  if (!remotePrinter || typeof remotePrinter !== 'object') return sanitizePrinterSettings(lp);
  const nextRegion = remotePrinter.region || lp.region || 'cn';
  const defaultNodeUrl = (typeof FEIE_REGION_URLS !== 'undefined' && FEIE_REGION_URLS[nextRegion]) || undefined;
  const localApiUrl = typeof lp.apiUrl === 'string' ? lp.apiUrl.trim() : '';
  const isCustomApiUrl = Boolean(
    localApiUrl
    && (typeof FEIE_REGION_URLS === 'undefined' || (localApiUrl !== FEIE_REGION_URLS.cn && localApiUrl !== FEIE_REGION_URLS.intl))
  );
  return sanitizePrinterSettings({
    ...lp,
    enabled: typeof remotePrinter.enabled === 'boolean' ? remotePrinter.enabled : lp.enabled,
    region: nextRegion,
    apiUrl: isCustomApiUrl ? localApiUrl : defaultNodeUrl,
    sn: typeof remotePrinter.sn === 'string' ? remotePrinter.sn : lp.sn,
    paperWidth: remotePrinter.paperWidth ?? lp.paperWidth,
    paperHeight: remotePrinter.paperHeight ?? lp.paperHeight,
    direction: remotePrinter.direction ?? lp.direction,
    copies: remotePrinter.copies ?? lp.copies,
    user: lp.user || '',
    ukey: lp.ukey || ''
  });
}

function applyCloudSyncPayload(payload) {
  if (!payload || typeof payload !== 'object') return false;
  const localBg = state.settings && state.settings.customBg ? state.settings.customBg : '';
  const localBgCleared = Boolean(state.settings && state.settings.customBgCleared);
  const localPrinter = state.settings && state.settings.printer ? state.settings.printer : DEFAULT_STATE.settings.printer;
  const localAi = state.settings && state.settings.ai ? state.settings.ai : DEFAULT_STATE.settings.ai;
  const localThemeMode = state.settings && state.settings.themeMode ? state.settings.themeMode : 'auto';
  const localAccent = state.settings && state.settings.accentColor ? state.settings.accentColor : '';
  const remoteSettings = payload.settings && typeof payload.settings === 'object' ? payload.settings : {};
  const mergedRaw = {
    ...state,
    recipes: Array.isArray(payload.recipes) ? payload.recipes : state.recipes,
    inventory: Array.isArray(payload.inventory) ? payload.inventory : state.inventory,
    batches: Array.isArray(payload.batches) ? payload.batches : state.batches,
    sopDocs: Array.isArray(payload.sopDocs) ? payload.sopDocs : state.sopDocs,
    materialCatalog: Array.isArray(payload.materialCatalog) ? payload.materialCatalog : state.materialCatalog,
    stocktakeLogs: Array.isArray(payload.stocktakeLogs) ? payload.stocktakeLogs : state.stocktakeLogs,
    settings: {
      ...(state.settings || {}),
      ...remoteSettings,
      printer: mergeSyncedPrinterSettings(localPrinter, remoteSettings.printer),
      ai: localAi,
      themeMode: localThemeMode,
      accentColor: localAccent,
      customBg: localBg,
      customBgCleared: localBgCleared
    }
  };
  const clean = sanitizeState(mergedRaw);
  if (!clean) return false;
  state = clean;
  __skipCloudAutoPush = true;
  saveState();
  __skipCloudAutoPush = false;
  return true;
}

// 旧接口兼容层：原 pullData/pushData 服务端 action 已不存在，统一走增量同步
async function cloudPullData(opts = {}) {
  const res = await cloudIncrementalPull({ preferRemote: Boolean(opts && opts.preferRemote) });
  return { ...res, hasPayload: Boolean(res && res.count > 0) };
}

async function cloudPushData(opts = {}) {
  if (!isCloudOwner()) {
    return { ok: false, error: '当前为只读账号，仅店长可推送云端数据' };
  }
  return cloudIncrementalPush({ force: Boolean(opts && opts.force) });
}

function loadCloudBaseline(storeId) {
  try {
    const raw = localStorage.getItem(getCloudBaselineKey(storeId));
    if (!raw) return { payload: null, itemRevs: {} };
    const parsed = JSON.parse(raw);
    return {
      payload: parsed && parsed.payload && typeof parsed.payload === 'object' ? parsed.payload : null,
      itemRevs: parsed && parsed.itemRevs && typeof parsed.itemRevs === 'object' ? parsed.itemRevs : {}
    };
  } catch (e) {
    return { payload: null, itemRevs: {} };
  }
}

function mergeCloudBaselinePayload(diskPayload, incomingPayload, diskRevs, incomingRevs) {
  const merged = incomingPayload && typeof incomingPayload === 'object'
    ? JSON.parse(JSON.stringify(incomingPayload))
    : createEmptyCloudBaselinePayload();
  if (!diskPayload || typeof diskPayload !== 'object') return merged;
  CLOUD_ENTITY_MAP.forEach((map) => {
    if (!Array.isArray(merged[map.key])) merged[map.key] = [];
    const diskArr = Array.isArray(diskPayload[map.key]) ? diskPayload[map.key] : [];
    diskArr.forEach((item) => {
      if (!item || !item.id) return;
      const origin = item.origin === 'store' ? 'store' : 'brand';
      if (map.originFilter && origin !== map.originFilter) return;
      const revKey = `${map.entityType}:${item.id}`;
      // 磁盘 rev 更高才用磁盘数据；incoming rev 更高（含已删除）保持 incoming
      if (Number((diskRevs || {})[revKey] || 0) <= Number((incomingRevs || {})[revKey] || 0)) return;
      const idx = merged[map.key].findIndex((x) => {
        if (!x || String(x.id) !== String(item.id)) return false;
        if (!map.originFilter) return true;
        return (x.origin === 'store' ? 'store' : 'brand') === map.originFilter;
      });
      if (idx !== -1) merged[map.key][idx] = item;
      else merged[map.key].push(item);
    });
  });
  const diskSettings = diskPayload.settings && typeof diskPayload.settings === 'object' ? diskPayload.settings : {};
  if (!merged.settings || typeof merged.settings !== 'object') merged.settings = {};
  [['brand_settings', BRAND_SETTING_KEYS], ['store_settings', STORE_SETTING_KEYS]].forEach(([entityType, keys]) => {
    const revKey = `${entityType}:${entityType}`;
    if (Number((diskRevs || {})[revKey] || 0) > Number((incomingRevs || {})[revKey] || 0)) {
      Object.assign(merged.settings, sanitizeScopedSettings(diskSettings, keys));
    }
  });
  return merged;
}

// 基线写回只增不减：与磁盘现有基线合并，itemRevs 逐键取 max，
// payload 中 rev 更高一侧优先，防止旧快照覆盖新基线导致 baseRev 回退。
// preferRemote 全量重建时传 { merge: false }。
function saveCloudBaseline(payload, itemRevs, storeId, opts = {}) {
  try {
    let finalPayload = payload || null;
    let finalRevs = itemRevs && typeof itemRevs === 'object' ? { ...itemRevs } : {};
    if (!opts || opts.merge !== false) {
      const disk = loadCloudBaseline(storeId);
      Object.entries(disk.itemRevs || {}).forEach(([key, rev]) => {
        finalRevs[key] = Math.max(Number(finalRevs[key] || 0), Number(rev || 0));
      });
      if (disk.payload && finalPayload) {
        finalPayload = mergeCloudBaselinePayload(disk.payload, finalPayload, disk.itemRevs, itemRevs || {});
      } else if (disk.payload && !finalPayload) {
        finalPayload = disk.payload;
      }
    }
    localStorage.setItem(getCloudBaselineKey(storeId), JSON.stringify({
      payload: finalPayload,
      itemRevs: finalRevs
    }));
  } catch (e) {}
}

// ---- 同步串行门：push/pull 同一时刻只跑一个，后到触发排队等待 ----
let __cloudSyncGateBusy = false;
let __cloudSyncGateWaiters = 0;
function isCloudSyncBusy() {
  return __cloudSyncGateBusy || __cloudSyncGateWaiters > 0;
}
function notifyCloudSyncBusy() {
  document.querySelectorAll('[data-cloud-sync-busy]').forEach((el) => {
    const busy = isCloudSyncBusy();
    el.classList.toggle('hidden', !busy);
  });
  document.querySelectorAll('[data-cloud-sync-btn]').forEach((el) => {
    el.disabled = isCloudSyncBusy();
    el.classList.toggle('opacity-60', isCloudSyncBusy());
  });
}
async function acquireCloudSyncGate() {
  __cloudSyncGateWaiters += 1;
  notifyCloudSyncBusy();
  try {
    while (__cloudSyncGateBusy) {
      await new Promise((resolve) => setTimeout(resolve, 100));
    }
    __cloudSyncGateBusy = true;
  } finally {
    __cloudSyncGateWaiters = Math.max(0, __cloudSyncGateWaiters - 1);
    notifyCloudSyncBusy();
  }
}
function releaseCloudSyncGate() {
  __cloudSyncGateBusy = false;
  notifyCloudSyncBusy();
}

// 手动同步（与 iOS cloudManualSync 对齐）：先拉后推，存量冲突先自愈，真冲突返回明细数
async function cloudManualSync() {
  const pullRes = await cloudIncrementalPull();
  if (!pullRes.ok) return { ok: false, stage: 'pull', error: pullRes.error || '拉取失败', pull: pullRes };
  if (isCloudReadOnly()) {
    return { ok: true, stage: 'pull', pull: pullRes, conflicts: [] };
  }
  const pushRes = await cloudIncrementalPush();
  if (!pushRes.ok) return { ok: false, stage: 'push', error: pushRes.error || '推送失败', pull: pullRes, push: pushRes, code: pushRes.code, currentVersion: pushRes.currentVersion };
  return { ok: true, pull: pullRes, push: pushRes, conflicts: Array.isArray(pushRes.conflicts) ? pushRes.conflicts : [], appliedCount: pushRes.appliedCount || 0, dataVersion: pushRes.dataVersion || pullRes.dataVersion || 0 };
}

// ---- 冲突明细持久化 ----
function getCloudConflictsKey(storeId) {
  const sid = typeof sanitizeStoreIdForKey === 'function'
    ? sanitizeStoreIdForKey(storeId || (typeof getActiveStoreId === 'function' ? getActiveStoreId() : 'guest'))
    : String(storeId || 'guest').replace(/[^A-Za-z0-9_-]/g, '_');
  return `teaspace_cloud_conflicts_${sid}_v1`;
}
function loadCloudConflictDetails(storeId) {
  try {
    const raw = localStorage.getItem(getCloudConflictsKey(storeId));
    const arr = raw ? JSON.parse(raw) : [];
    return Array.isArray(arr) ? arr : [];
  } catch (e) {
    return [];
  }
}
function persistCloudConflictDetails(details, storeId) {
  try {
    if (!details || details.length === 0) localStorage.removeItem(getCloudConflictsKey(storeId));
    else localStorage.setItem(getCloudConflictsKey(storeId), JSON.stringify(details));
  } catch (e) {}
}
function saveCloudConflictDetails(incoming, storeId) {
  if (!Array.isArray(incoming) || incoming.length === 0) return;
  const byKey = new Map();
  loadCloudConflictDetails(storeId).forEach((d) => {
    if (d && d.entityType && d.itemId) byKey.set(`${d.entityType}:${d.itemId}`, d);
  });
  incoming.forEach((d) => {
    if (d && d.entityType && d.itemId) byKey.set(`${d.entityType}:${d.itemId}`, d);
  });
  persistCloudConflictDetails(Array.from(byKey.values()), storeId);
}
function clearCloudConflictDetails(keys, storeId) {
  if (!keys) {
    persistCloudConflictDetails([], storeId);
    return;
  }
  const keySet = keys instanceof Set ? keys : new Set(keys);
  if (keySet.size === 0) return;
  persistCloudConflictDetails(
    loadCloudConflictDetails(storeId).filter((d) => d && !keySet.has(`${d.entityType}:${d.itemId}`)),
    storeId
  );
}
const CLOUD_ENTITY_LABELS = {
  recipe: '品牌配方', storeRecipe: '门店配方', sopDoc: '品牌SOP', storeSopDoc: '门店SOP',
  materialCatalog: '物料目录', inventory: '原料', batch: '效期批次', stocktakeLog: '盘点记录',
  brand_settings: '品牌设置', store_settings: '门店设置'
};
function cloudConflictSummaryLines(details) {
  const list = Array.isArray(details) ? details : loadCloudConflictDetails();
  return list.slice(0, 12).map((d) => {
    const serverData = d && d.serverItem && d.serverItem.data ? d.serverItem.data : {};
    const localData = d && d.localData ? d.localData : {};
    const name = localData.name || serverData.name || localData.title || serverData.title || (d && d.itemId) || '';
    const baseRevText = (d && d.baseRev !== null && d.baseRev !== undefined)
      ? `本地基于 r${Number(d.baseRev)}` : '本地无基线记录';
    const serverRev = Number((d && d.serverItem && d.serverItem.rev) || 0);
    const deletedNote = d && d.serverItem && d.serverItem.deleted ? '，云端已删除' : '';
    const diffNote = (d && d.localData && serverData && !(d.serverItem && d.serverItem.deleted))
      ? `\n  ${cloudConflictFieldDiffLines(localData, serverData)}` : '';
    return `· ${CLOUD_ENTITY_LABELS[d.entityType] || d.entityType}「${name}」${baseRevText}，云端 r${serverRev}${deletedNote}${diffNote}`;
  });
}

function isUnknownCloudActionError(res) {
  return Boolean(res && !res.ok && /未知的 action/i.test(String(res.error || '')));
}

const SYNCED_SETTING_KEYS = [
  'expiryWarningMinutes',
  'expiryWarningDays',
  'hiddenBrandRecipeIds',
  'hiddenBrandSopIds',
  'recipeCategories',
  'inventoryCategories',
  'prepCategories',
  'ingredientSnippets',
  'stepSnippets',
  'printer'
];

// 跨端语义归一：Web/iOS 对同一条数据的 JSON 表示不完全一致（origin 盖章、
// variants 合成、trim、默认值补齐、updatedAt 缺失补今天），语法级 canonical
// 会把语义等价判成差异，形成假 dirty 并轮流推送冲突。比对前先归一：
// - origin/updatedAt 不参与比对（origin 由 entityType 决定；updatedAt 只是
//   编辑时间戳，内容差异会体现在其他字段）
// - 缺失/null/空字符串/空数组/空对象等价，字符串 trim 后比对
// - favorite/isNew 的 false 与缺失等价
// - variants 只有一条且与顶层 size/ingredients/steps 等价时视为无 variants
//   （存量 Web 合成数据与 iOS 空 variants 收敛）
// iOS canonicalJSON 使用同一套规则。
function normalizeForCloudCompare(val, key) {
  if (key === 'origin' || key === 'updatedAt') return undefined;
  if (val === null || val === undefined) return undefined;
  if (typeof val === 'string') {
    const t = val.trim();
    return t === '' ? undefined : t;
  }
  if (typeof val === 'boolean') {
    if ((key === 'favorite' || key === 'isNew') && val === false) return undefined;
    return val;
  }
  if (typeof val !== 'object') return val;
  if (Array.isArray(val)) {
    const arr = val.map((item) => normalizeForCloudCompare(item)).filter((x) => x !== undefined);
    return arr.length === 0 ? undefined : arr;
  }
  const out = {};
  Object.keys(val).forEach((k) => {
    const nv = normalizeForCloudCompare(val[k], k);
    if (nv !== undefined) out[k] = nv;
  });
  if (Array.isArray(out.variants) && out.variants.length === 1) {
    const v = out.variants[0];
    if (v && typeof v === 'object'
      && (v.size || undefined) === (out.size || undefined)
      && (v.ingredients || undefined) === (out.ingredients || undefined)
      && (v.steps || undefined) === (out.steps || undefined)) {
      delete out.variants;
    }
  }
  return Object.keys(out).length === 0 ? undefined : out;
}

function stableStringify(val) {
  const norm = normalizeForCloudCompare(val);
  const encode = (v) => {
    if (v === null || v === undefined || typeof v !== 'object') {
      return JSON.stringify(v === undefined ? null : v);
    }
    if (Array.isArray(v)) {
      return '[' + v.map((item) => encode(item)).join(',') + ']';
    }
    const keys = Object.keys(v).sort();
    return '{' + keys
      .filter((k) => v[k] !== undefined)
      .map((k) => `${JSON.stringify(k)}:${encode(v[k])}`)
      .join(',') + '}';
  };
  return encode(norm);
}

// 冲突字段级 diff：列出本地与云端语义归一后仍不一致的字段（最多 3 个），
// 帮用户一眼区分假差异与真编辑。
function cloudConflictFieldDiffLines(localData, serverData) {
  const local = normalizeForCloudCompare(localData) || {};
  const server = normalizeForCloudCompare(serverData) || {};
  const keys = Array.from(new Set([...Object.keys(local), ...Object.keys(server)])).sort();
  const fmt = (v) => {
    if (v === undefined) return '（空）';
    const s = typeof v === 'string' ? v : JSON.stringify(v);
    return s.length > 24 ? s.slice(0, 24) + '…' : s;
  };
  const diffs = [];
  keys.forEach((k) => {
    if (stableStringify(local[k]) !== stableStringify(server[k])) {
      diffs.push(`${k}：本地「${fmt(local[k])}」/ 云端「${fmt(server[k])}」`);
    }
  });
  if (diffs.length === 0) return '差异字段：无（语义等价，疑似表示差异）';
  return '差异字段：' + diffs.slice(0, 3).join('；') + (diffs.length > 3 ? ` 等 ${diffs.length} 个` : '');
}

function sanitizeSyncedSettings(raw) {
  if (!raw || typeof raw !== 'object') return {};
  const clean = {};
  SYNCED_SETTING_KEYS.forEach((k) => {
    if (!Object.prototype.hasOwnProperty.call(raw, k) || raw[k] === undefined) return;
    if (k === 'printer' && raw.printer && typeof raw.printer === 'object') {
      const p = raw.printer;
      clean.printer = {
        enabled: Boolean(p.enabled),
        region: p.region === 'intl' ? 'intl' : 'cn',
        sn: String(p.sn || '').trim(),
        paperWidth: Number.isFinite(Number(p.paperWidth)) ? Number(p.paperWidth) : 40,
        paperHeight: Number.isFinite(Number(p.paperHeight)) ? Number(p.paperHeight) : 30,
        direction: Number(p.direction) === 0 ? 0 : 1,
        copies: Number.isFinite(Number(p.copies)) ? Number(p.copies) : 1
      };
    } else {
      clean[k] = raw[k];
    }
  });
  return clean;
}

function sanitizeScopedSettings(raw, keys) {
  if (!raw || typeof raw !== 'object') return {};
  const clean = {};
  (keys || []).forEach((k) => {
    if (!Object.prototype.hasOwnProperty.call(raw, k) || raw[k] === undefined) return;
    if (k === 'printer' && raw.printer && typeof raw.printer === 'object') {
      const p = raw.printer;
      clean.printer = {
        enabled: Boolean(p.enabled),
        region: p.region === 'intl' ? 'intl' : 'cn',
        sn: String(p.sn || '').trim(),
        paperWidth: Number.isFinite(Number(p.paperWidth)) ? Number(p.paperWidth) : 40,
        paperHeight: Number.isFinite(Number(p.paperHeight)) ? Number(p.paperHeight) : 30,
        direction: Number(p.direction) === 0 ? 0 : 1,
        copies: Number.isFinite(Number(p.copies)) ? Number(p.copies) : 1
      };
    } else {
      clean[k] = raw[k];
    }
  });
  return clean;
}

function computeCloudSyncChanges(baselinePayload, currentPayload, itemRevs) {
  const changes = [];
  const base = baselinePayload && typeof baselinePayload === 'object' ? baselinePayload : {};
  const revs = itemRevs && typeof itemRevs === 'object' ? itemRevs : {};

  for (const cfg of CLOUD_ENTITY_MAP) {
    if (isCloudSignedIn() && !hasCloudPermission(cfg.writePerm)) continue;
    const matchOrigin = (it) => {
      if (!cfg.originFilter) return true;
      const o = it && it.origin === 'store' ? 'store' : 'brand';
      return o === cfg.originFilter;
    };
    const prevArr = (Array.isArray(base[cfg.key]) ? base[cfg.key] : []).filter(matchOrigin);
    const curArr = (Array.isArray(currentPayload[cfg.key]) ? currentPayload[cfg.key] : []).filter(matchOrigin);
    const prevMap = new Map();
    const curMap = new Map();
    prevArr.forEach((it) => { if (it && it.id) prevMap.set(String(it.id), it); });
    curArr.forEach((it) => { if (it && it.id) curMap.set(String(it.id), it); });

    curMap.forEach((item, itemId) => {
      const prevItem = prevMap.get(itemId);
      if (!prevItem || stableStringify(prevItem) !== stableStringify(item)) {
        const revKey = `${cfg.entityType}:${itemId}`;
        changes.push({
          scope: cfg.scope,
          entityType: cfg.entityType,
          itemId,
          data: cfg.originFilter ? { ...item, origin: cfg.originFilter } : item,
          deleted: false,
          baseRev: Number.isFinite(Number(revs[revKey])) ? Number(revs[revKey]) : undefined
        });
      }
    });

    prevMap.forEach((_, itemId) => {
      if (!curMap.has(itemId)) {
        const revKey = `${cfg.entityType}:${itemId}`;
        changes.push({
          scope: cfg.scope,
          entityType: cfg.entityType,
          itemId,
          data: null,
          deleted: true,
          baseRev: Number.isFinite(Number(revs[revKey])) ? Number(revs[revKey]) : undefined
        });
      }
    });
  }

  // 分层同步设置：brand_settings（分类/常用语）与 store_settings（打印机/效期预警）
  if (!isCloudSignedIn() || hasCloudPermission('brandSettingsWrite')) {
    const prevBrandSet = base.settings && typeof base.settings === 'object' ? sanitizeScopedSettings(base.settings, BRAND_SETTING_KEYS) : null;
    const curBrandSet = currentPayload.settings && typeof currentPayload.settings === 'object' ? sanitizeScopedSettings(currentPayload.settings, BRAND_SETTING_KEYS) : null;
    if (curBrandSet && Object.keys(curBrandSet).length > 0 && (!prevBrandSet || stableStringify(prevBrandSet) !== stableStringify(curBrandSet))) {
      const revKey = 'brand_settings:brand_settings';
      changes.push({
        scope: 'brand',
        entityType: 'brand_settings',
        itemId: 'brand_settings',
        data: curBrandSet,
        deleted: false,
        baseRev: Number.isFinite(Number(revs[revKey])) ? Number(revs[revKey]) : undefined
      });
    }
  }
  if (!isCloudSignedIn() || hasCloudPermission('storeSettingsManage')) {
    const prevStoreSet = base.settings && typeof base.settings === 'object' ? sanitizeScopedSettings(base.settings, STORE_SETTING_KEYS) : null;
    const curStoreSet = currentPayload.settings && typeof currentPayload.settings === 'object' ? sanitizeScopedSettings(currentPayload.settings, STORE_SETTING_KEYS) : null;
    if (curStoreSet && Object.keys(curStoreSet).length > 0 && (!prevStoreSet || stableStringify(prevStoreSet) !== stableStringify(curStoreSet))) {
      const revKey = 'store_settings:store_settings';
      changes.push({
        scope: 'store',
        entityType: 'store_settings',
        itemId: 'store_settings',
        data: curStoreSet,
        deleted: false,
        baseRev: Number.isFinite(Number(revs[revKey])) ? Number(revs[revKey]) : undefined
      });
    }
  }

  return changes;
}

const CLOUD_SYNC_PULL_BATCH_SIZE = 100;
const CLOUD_SYNC_PUSH_BATCH_SIZE = 25;

function createEmptyCloudBaselinePayload() {
  const empty = {};
  CLOUD_ENTITY_MAP.forEach((m) => { empty[m.key] = []; });
  empty.settings = {};
  return empty;
}

function applyItemToCloudBaseline(baselinePayload, entityType, itemId, deleted, data) {
  if (!baselinePayload || typeof baselinePayload !== 'object') return;
  if (entityType === 'brand_settings' || entityType === 'store_settings' || entityType === 'settings') {
    if (!deleted && data && typeof data === 'object') {
      const allowedKeys = entityType === 'brand_settings'
        ? BRAND_SETTING_KEYS
        : (entityType === 'store_settings' ? STORE_SETTING_KEYS : SYNCED_SETTING_KEYS);
      baselinePayload.settings = {
        ...(baselinePayload.settings && typeof baselinePayload.settings === 'object' ? sanitizeSyncedSettings(baselinePayload.settings) : {}),
        ...sanitizeScopedSettings(data, allowedKeys)
      };
    }
    return;
  }
  const map = CLOUD_ENTITY_MAP.find((m) => m.entityType === entityType);
  if (!map) return;
  if (!Array.isArray(baselinePayload[map.key])) baselinePayload[map.key] = [];
  const arr = baselinePayload[map.key];
  const expectedOrigin = map.originFilter || '';
  const idx = arr.findIndex((x) => {
    if (!x || String(x.id) !== itemId) return false;
    if (!expectedOrigin) return true;
    const o = x.origin === 'store' ? 'store' : 'brand';
    return o === expectedOrigin;
  });
  if (deleted) {
    if (idx !== -1) arr.splice(idx, 1);
  } else if (data && typeof data === 'object') {
    const stamped = expectedOrigin ? { ...data, origin: expectedOrigin } : data;
    if (idx !== -1) arr[idx] = stamped;
    else arr.unshift(stamped);
  }
}

// settings 基线自愈：brand/store_settings 是整包覆盖实体。若基线 itemRevs 缺键
// （存量数据：基线 payload 有 settings 但从未记录 rev），推送必因 baseRev 缺失冲突，
// 拉取又因 dirty 跳过永远补不上 rev、游标越过后死循环。此时用服务端 serverItem
// 补记 rev 并把基线 settings 对齐为服务端版本，本地当前设置保留，下一次推送
// 带着正确 baseRev 正常应用（settings 按 last-write-wins）。仅限缺键场景：
// baseRev 已存在但落后于服务端的是真并发，仍走冲突弹窗，不自动覆盖。
function healSettingsBaselineFromServerItem(baselinePayload, nextRevs, entityType, serverItem) {
  if (entityType !== 'brand_settings' && entityType !== 'store_settings') return false;
  if (!baselinePayload || typeof baselinePayload !== 'object') return false;
  if (!serverItem || serverItem.deleted || !serverItem.data || typeof serverItem.data !== 'object') return false;
  const serverRev = Number(serverItem.rev || 0);
  if (!(serverRev > 0)) return false;
  const keys = entityType === 'brand_settings' ? BRAND_SETTING_KEYS : STORE_SETTING_KEYS;
  if (!baselinePayload.settings || typeof baselinePayload.settings !== 'object') baselinePayload.settings = {};
  // 基线该作用域键先清后填，与服务端版本严格一致，避免残留旧键造成假差异
  keys.forEach((k) => { delete baselinePayload.settings[k]; });
  Object.assign(baselinePayload.settings, sanitizeScopedSettings(serverItem.data, keys));
  const revKey = `${entityType}:${entityType}`;
  nextRevs[revKey] = Math.max(Number(nextRevs[revKey] || 0), serverRev);
  return true;
}


// 存量冲突明细自愈：上一版已记录的 settings 缺基线冲突（明细 baseRev 缺失/0、
// serverItem 带服务端 rev），游标已越过该条、拉取补不到，推送自愈也可能因
// 重试失败没清掉。手动同步（pull/push）开始时先用明细里的 serverItem 补记
// 基线并清除明细，随后推送带正确 baseRev 应用，不再报冲突。
// 明细 baseRev > 0 的是真并发，不动，仍走冲突处理。
function healStoredSettingsConflicts(storeId) {
  const details = loadCloudConflictDetails(storeId);
  if (!details.length) return 0;
  const baseline = loadCloudBaseline(storeId);
  const nextBaseline = baseline.payload && typeof baseline.payload === 'object'
    ? JSON.parse(JSON.stringify(baseline.payload))
    : createEmptyCloudBaselinePayload();
  const nextRevs = { ...(baseline.itemRevs || {}) };
  const healedKeys = new Set();
  details.forEach((d) => {
    if (!d || (d.entityType !== 'brand_settings' && d.entityType !== 'store_settings') || !d.itemId) return;
    if (Number(d.baseRev || 0) !== 0) return;
    if (healSettingsBaselineFromServerItem(nextBaseline, nextRevs, d.entityType, d.serverItem)) {
      healedKeys.add(`${d.entityType}:${d.itemId}`);
    }
  });
  if (!healedKeys.size) return 0;
  saveCloudBaseline(nextBaseline, nextRevs, storeId);
  clearCloudConflictDetails(healedKeys, storeId);
  if (loadCloudConflictDetails(storeId).length === 0 && Number(loadCloudConfig().conflictVersion || 0) > 0) {
    saveCloudConfig({ conflictVersion: 0, lastPushError: '' });
  }
  return healedKeys.size;
}

function applyCloudIncrementalItems(items, itemRevs, baselinePayload, dirtyKeys) {
  if (!Array.isArray(items) || items.length === 0) {
    return { changed: false, itemRevs, baselinePayload, skippedDirtyCount: 0, skippedDirtyDetails: [], appliedKeys: new Set() };
  }
  const nextRevs = { ...(itemRevs || {}) };
  const nextBaseline = baselinePayload && typeof baselinePayload === 'object'
    ? JSON.parse(JSON.stringify(baselinePayload))
    : createEmptyCloudBaselinePayload();
  const dirty = dirtyKeys instanceof Set ? dirtyKeys : new Set();
  let changed = false;
  let skippedDirtyCount = 0;
  const skippedDirtyDetails = [];
  const appliedKeys = new Set();

  const typeToMap = {};
  CLOUD_ENTITY_MAP.forEach((m) => { typeToMap[m.entityType] = m; });

  const localBg = state.settings && state.settings.customBg ? state.settings.customBg : '';
  const localBgCleared = Boolean(state.settings && state.settings.customBgCleared);
  const localPrinter = state.settings && state.settings.printer ? state.settings.printer : DEFAULT_STATE.settings.printer;
  const localAi = state.settings && state.settings.ai ? state.settings.ai : DEFAULT_STATE.settings.ai;
  const localThemeMode = state.settings && state.settings.themeMode ? state.settings.themeMode : 'auto';
  const localAccent = state.settings && state.settings.accentColor ? state.settings.accentColor : '';

  const draft = JSON.parse(JSON.stringify(state));

  for (const row of items) {
    if (!row || typeof row !== 'object') continue;
    const entityType = String(row.entityType || '');
    const itemId = String(row.itemId || '');
    if (!entityType || !itemId) continue;

    const revKey = `${entityType}:${itemId}`;
    if (dirty.has(revKey)) {
      // settings 缺基线 rev 时自愈补记（见 healSettingsBaselineFromServerItem），
      // 不应用云端设置到本地、不记冲突，本地设置下次推送带正确 baseRev 应用
      if ((itemRevs || {})[revKey] === undefined
        && healSettingsBaselineFromServerItem(nextBaseline, nextRevs, entityType, row)) {
        appliedKeys.add(revKey);
        continue;
      }
      // 本地 dirty 条目不应用云端数据，但记录服务端 rev 与 serverItem 到冲突存储，
      // 避免游标越过后基线永远停在旧 rev、重试死循环且无明细可查
      skippedDirtyCount += 1;
      const localMap = CLOUD_ENTITY_MAP.find((m) => m.entityType === entityType);
      let localData = null;
      if (entityType === 'brand_settings' || entityType === 'store_settings') {
        localData = sanitizeScopedSettings(draft.settings || {},
          entityType === 'brand_settings' ? BRAND_SETTING_KEYS : STORE_SETTING_KEYS);
      } else if (localMap && Array.isArray(draft[localMap.key])) {
        localData = draft[localMap.key].find((x) => x && String(x.id) === itemId
          && (!localMap.originFilter || (x.origin === 'store' ? 'store' : 'brand') === localMap.originFilter)) || null;
      }
      skippedDirtyDetails.push({
        entityType,
        itemId,
        baseRev: Number((itemRevs || {})[revKey] || 0),
        serverItem: row,
        localData
      });
      continue;
    }
    appliedKeys.add(revKey);

    nextRevs[revKey] = Number(row.rev || 0);
    applyItemToCloudBaseline(nextBaseline, entityType, itemId, Boolean(row.deleted), row.data);

    if ((entityType === 'brand_settings' || entityType === 'store_settings' || entityType === 'settings') && !row.deleted && row.data && typeof row.data === 'object') {
      const allowedKeys = entityType === 'brand_settings'
        ? BRAND_SETTING_KEYS
        : (entityType === 'store_settings' ? STORE_SETTING_KEYS : SYNCED_SETTING_KEYS);
      const cleanPatch = sanitizeScopedSettings(row.data, allowedKeys);
      draft.settings = {
        ...(draft.settings || {}),
        ...cleanPatch,
        printer: Object.prototype.hasOwnProperty.call(cleanPatch, 'printer')
          ? mergeSyncedPrinterSettings(localPrinter, cleanPatch.printer)
          : (draft.settings && draft.settings.printer ? draft.settings.printer : localPrinter),
        ai: localAi,
        themeMode: localThemeMode,
        accentColor: localAccent,
        customBg: localBg,
        customBgCleared: localBgCleared
      };
      changed = true;
      continue;
    }

    const map = typeToMap[entityType];
    if (!map) continue;
    const key = map.key;
    const expectedOrigin = map.originFilter || '';
    if (!Array.isArray(draft[key])) draft[key] = [];
    const idx = draft[key].findIndex((x) => {
      if (!x || String(x.id) !== itemId) return false;
      if (!expectedOrigin) return true;
      const o = x.origin === 'store' ? 'store' : 'brand';
      return o === expectedOrigin;
    });
    if (row.deleted) {
      if (idx !== -1) {
        draft[key].splice(idx, 1);
        changed = true;
      }
    } else if (row.data && typeof row.data === 'object') {
      const stamped = expectedOrigin ? { ...row.data, origin: expectedOrigin } : row.data;
      if (idx !== -1) {
        draft[key][idx] = stamped;
      } else {
        draft[key].unshift(stamped);
      }
      changed = true;
    }
  }

  if (changed) {
    const clean = sanitizeState(draft);
    if (clean) {
      state = clean;
      __skipCloudAutoPush = true;
      saveState();
      __skipCloudAutoPush = false;
    }
  }
  return { changed, itemRevs: nextRevs, baselinePayload: nextBaseline, skippedDirtyCount, skippedDirtyDetails, appliedKeys };
}

async function cloudIncrementalPull(opts = {}) {
  await acquireCloudSyncGate();
  try {
    return await cloudIncrementalPullInner(opts);
  } finally {
    releaseCloudSyncGate();
  }
}

async function cloudIncrementalPullInner(opts = {}) {
  if (isCloudSignedIn() && !assertCloudSandboxOwnership()) {
    return { ok: false, code: 'STORE_SANDBOX_MISMATCH', error: '本窗口门店归属不一致，请刷新页面后再同步' };
  }
  const preferRemote = Boolean(opts && opts.preferRemote);
  const clientStoreId = getCurrentCloudStoreId();
  if (!preferRemote) healStoredSettingsConflicts();
  const cfg = loadCloudConfig();
  let brandSinceRev = preferRemote ? 0 : Number(cfg.brandRev || 0);
  let brandSinceEntityType = '';
  let brandSinceItemId = '';
  let storeSinceRev = preferRemote ? 0 : Number(cfg.storeRev || cfg.syncRev || 0);
  let storeSinceEntityType = '';
  let storeSinceItemId = '';
  let hasMoreBrand = true;
  let hasMoreStore = true;
  let totalItems = 0;
  let totalSkippedDirty = 0;
  const allSkippedDirtyDetails = [];
  const allAppliedKeys = new Set();
  let currentBrandRev = brandSinceRev;
  let currentStoreRev = storeSinceRev;
  let storeName = cfg.store && cfg.store.name ? cfg.store.name : '';
  let nextRole = cfg.role;
  let nextPermissions = cfg.permissions;
  const baseline = loadCloudBaseline();
  let itemRevs = preferRemote ? {} : { ...(baseline.itemRevs || {}) };
  let nextBaseline = (!preferRemote && baseline.payload && typeof baseline.payload === 'object')
    ? JSON.parse(JSON.stringify(baseline.payload))
    : createEmptyCloudBaselinePayload();
  const dirtyKeys = new Set();
  if (!preferRemote && !isCloudReadOnly() && cfg.pendingPush) {
    const localChanges = computeCloudSyncChanges(baseline.payload, buildCloudSyncPayload(), baseline.itemRevs);
    localChanges.forEach((ch) => {
      if (ch && ch.entityType && ch.itemId) {
        dirtyKeys.add(`${ch.entityType}:${ch.itemId}`);
      }
    });
  }
  let guardPages = 0;

  while ((hasMoreBrand || hasMoreStore) && guardPages < 50) { // 与 iOS 对齐：50 页 × 100 条/作用域
    guardPages += 1;
    const reqBody = {
      storeId: clientStoreId,
      brandSinceRev,
      storeSinceRev,
      limit: CLOUD_SYNC_PULL_BATCH_SIZE
    };
    if (brandSinceItemId) {
      reqBody.brandSinceEntityType = brandSinceEntityType;
      reqBody.brandSinceItemId = brandSinceItemId;
    }
    if (storeSinceItemId) {
      reqBody.storeSinceEntityType = storeSinceEntityType;
      reqBody.storeSinceItemId = storeSinceItemId;
    }
    const res = await cloudCall('syncPull', reqBody);
    if (!res.ok) {
      if (res.code === 'STORE_MISMATCH' && !opts.__mismatchRetried) {
        // 先把服务端会话切回本标签沙盒门店再重试；切不回（已停用/被移出）
        // 则完整切到服务端门店后重新拉取，本地 pending 保留在原沙盒 meta
        const alignRes = await alignCloudSessionToLocalStore(clientStoreId);
        if (alignRes.ok) {
          return cloudIncrementalPullInner({ ...opts, __mismatchRetried: true });
        }
        if (res.serverStoreId) {
          const swRes = await alignCloudSandboxToServerStore(res.serverStoreId);
          if (swRes.ok) {
            return cloudIncrementalPullInner({ preferRemote: true, __mismatchRetried: true });
          }
        }
      }
      return res;
    }
    if (res.storeId && clientStoreId && res.storeId !== clientStoreId) {
      // 拉取响应门店与本地沙盒不一致：拒绝合并，防串店
      return { ok: false, code: 'STORE_MISMATCH', serverStoreId: res.storeId, error: '云端返回门店与本地不一致，已拒绝合并，请刷新后重试' };
    }

    if (res.role) nextRole = res.role;
    if (Array.isArray(res.permissions)) nextPermissions = res.permissions;
    if (res.storeName) storeName = res.storeName;

    const brandItems = Array.isArray(res.brandItems) ? res.brandItems : [];
    const storeItems = Array.isArray(res.storeItems) ? res.storeItems : (Array.isArray(res.items) ? res.items : []);
    const allItems = [...brandItems, ...storeItems];
    totalItems += allItems.length;

    if (allItems.length > 0) {
      const applied = applyCloudIncrementalItems(allItems, itemRevs, nextBaseline, dirtyKeys);
      itemRevs = applied.itemRevs;
      nextBaseline = applied.baselinePayload;
      totalSkippedDirty += applied.skippedDirtyCount;
      (applied.skippedDirtyDetails || []).forEach((d) => allSkippedDirtyDetails.push(d));
      (applied.appliedKeys || []).forEach((k) => allAppliedKeys.add(k));
    }

    currentBrandRev = Math.max(currentBrandRev, Number(res.brandRev || 0));
    currentStoreRev = Math.max(currentStoreRev, Number(res.storeRev || res.currentRev || 0));

    const nb = res.nextBrandCursor || {};
    const nextBrandSince = Number(nb.sinceRev !== undefined ? nb.sinceRev : brandSinceRev);
    const nextBrandET = String(nb.sinceEntityType || brandSinceEntityType);
    const nextBrandID = String(nb.sinceItemId || brandSinceItemId);
    const brandAdvanced = nextBrandSince > brandSinceRev || (nextBrandSince === brandSinceRev && nextBrandID && (nextBrandID !== brandSinceItemId || nextBrandET !== brandSinceEntityType));
    hasMoreBrand = Boolean(res.hasMoreBrand) && brandAdvanced;
    brandSinceRev = nextBrandSince;
    brandSinceEntityType = nextBrandET;
    brandSinceItemId = nextBrandID;

    const ns = res.nextStoreCursor || {};
    const nextStoreSince = Number(ns.sinceRev !== undefined ? ns.sinceRev : (res.nextSinceRev !== undefined ? res.nextSinceRev : storeSinceRev));
    const nextStoreET = String(ns.sinceEntityType || res.nextSinceEntityType || storeSinceEntityType);
    const nextStoreID = String(ns.sinceItemId || res.nextSinceItemId || storeSinceItemId);
    const storeAdvanced = nextStoreSince > storeSinceRev || (nextStoreSince === storeSinceRev && nextStoreID && (nextStoreID !== storeSinceItemId || nextStoreET !== storeSinceEntityType));
    hasMoreStore = Boolean(res.hasMoreStore !== undefined ? res.hasMoreStore : res.hasMore) && storeAdvanced;
    storeSinceRev = nextStoreSince;
    storeSinceEntityType = nextStoreET;
    storeSinceItemId = nextStoreID;
  }

  if (hasMoreBrand || hasMoreStore) {
    return {
      ok: false,
      mode: 'incremental',
      truncated: true,
      dataVersion: currentStoreRev,
      brandRev: currentBrandRev,
      storeRev: currentStoreRev,
      error: `云端数据量较大，本次拉取未完成（品牌 v${currentBrandRev} / 门店 v${currentStoreRev}），请再次拉取`
    };
  }
  if (preferRemote && totalItems === 0) {
    // 空云端保护（P2）：云端无数据时不清空本地，避免错登账号/新品牌误清
    const localPayload = buildCloudSyncPayload();
    const localCount = ['recipes', 'inventory', 'batches', 'sopDocs', 'materialCatalog', 'stocktakeLogs']
      .reduce((n, k) => n + (Array.isArray(localPayload[k]) ? localPayload[k].length : 0), 0);
    if (localCount > 0) {
      return {
        ok: false,
        mode: 'incremental',
        error: '云端暂无数据，已保留本地数据，未执行「采用云端数据」'
      };
    }
  }
  if (preferRemote) {
    applyCloudSyncPayload(nextBaseline);
    clearCloudConflictDetails();
  } else {
    if (allSkippedDirtyDetails.length > 0) saveCloudConflictDetails(allSkippedDirtyDetails);
    clearCloudConflictDetails(allAppliedKeys);
  }
  saveCloudBaseline(nextBaseline, itemRevs, undefined, { merge: !preferRemote });
  const keepPending = dirtyKeys.size > 0;
  saveCloudConfig({
    syncMode: 'incremental',
    brandRev: currentBrandRev,
    storeRev: currentStoreRev,
    syncRev: currentStoreRev,
    dataVersion: currentStoreRev,
    role: nextRole,
    permissions: nextPermissions,
    store: { ...(cfg.store || {}), name: storeName || (cfg.store && cfg.store.name) || '未命名门店', dataVersion: currentStoreRev },
    lastSyncAt: formatCloudTime(new Date().toISOString()),
    pendingPush: keepPending,
    ...(totalSkippedDirty > 0 ? {
      conflictVersion: Math.max(currentBrandRev, currentStoreRev),
      lastPushError: `${totalSkippedDirty} 条记录存在并发冲突`
    } : (keepPending ? {} : {
      pendingAt: '',
      lastPushError: '',
      conflictVersion: 0
    }))
  });
  if (!keepPending && totalSkippedDirty === 0) clearCloudConflictDetails();
  if (!preferRemote) setTimeout(() => maybePromptGuestImport(), 400);
  if (typeof applyReadOnlyChrome === 'function') applyReadOnlyChrome();
  if (!keepPending) hideCloudOfflineBanner();
  return {
    ok: true,
    mode: 'incremental',
    brandRev: currentBrandRev,
    storeRev: currentStoreRev,
    dataVersion: currentStoreRev,
    hasPayload: totalItems > 0 || currentBrandRev > 0 || currentStoreRev > 0,
    count: totalItems,
    skippedDirtyCount: totalSkippedDirty
  };
}

async function cloudIncrementalPush(opts = {}) {
  await acquireCloudSyncGate();
  try {
    return await cloudIncrementalPushInner(opts);
  } finally {
    releaseCloudSyncGate();
  }
}

async function cloudIncrementalPushInner(opts = {}) {
  if (isCloudSignedIn() && !assertCloudSandboxOwnership()) {
    return { ok: false, code: 'STORE_SANDBOX_MISMATCH', error: '本窗口门店归属不一致，请刷新页面后再同步' };
  }
  const force = Boolean(opts && opts.force);
  const clientStoreId = getCurrentCloudStoreId();
  if (isCloudReadOnly()) {
    return { ok: false, error: '当前为只读账号，无权推送数据' };
  }
  __cloudPushInFlight = true;
  try {
    if (!force) healStoredSettingsConflicts();
    const cfg = loadCloudConfig();
    const baseline = loadCloudBaseline();
    const currentPayload = buildCloudSyncPayload();
    const rawChanges = computeCloudSyncChanges(baseline.payload, currentPayload, baseline.itemRevs);
    const changes = force
      ? rawChanges.map((ch) => {
          const copy = { ...ch, force: true };
          delete copy.baseRev;
          return copy;
        })
      : rawChanges;

    // 自动补传熔断：一次自动推送出现 >5 条品牌数据差异，多半是跨端表示
    // 差异或批量规范化，而非真实编辑；不自动推出去制造对端冲突，
    // 保留 pendingPush 等用户手动同步（手动同步不受此限）。
    if (opts && opts.auto && !force) {
      const brandChangeCount = changes.filter((ch) => ch.scope === 'brand' && !ch.deleted).length;
      if (brandChangeCount > 5) {
        saveCloudConfig({
          pendingPush: true,
          lastPushError: `检测到 ${brandChangeCount} 条品牌数据差异，已暂停自动补传，请手动同步确认`
        });
        return { ok: true, mode: 'incremental', skippedAutoBrandBatch: brandChangeCount, appliedCount: 0, conflicts: [], dataVersion: Number(cfg.storeRev || cfg.syncRev || 0) };
      }
    }
    if (changes.length === 0) {
      saveCloudConfig({ pendingPush: false, pendingAt: '', lastPushError: '', conflictVersion: 0 });
      clearCloudConflictDetails();
      hideCloudOfflineBanner();
      return { ok: true, mode: 'incremental', brandRev: Number(cfg.brandRev || 0), storeRev: Number(cfg.storeRev || cfg.syncRev || 0), dataVersion: Number(cfg.storeRev || cfg.syncRev || 0), appliedCount: 0, conflicts: [] };
    }

    const clientId = getCloudClientId();
    const nextRevs = { ...(baseline.itemRevs || {}) };
    const nextBaseline = baseline.payload && typeof baseline.payload === 'object'
      ? JSON.parse(JSON.stringify(baseline.payload))
      : createEmptyCloudBaselinePayload();
    let currentBrandRev = Number(cfg.brandRev || 0);
    let currentStoreRev = Number(cfg.storeRev || cfg.syncRev || 0);
    let totalApplied = 0;
    const allConflicts = [];
    const allRejected = [];
    let lastUpdatedAt = new Date().toISOString();

    for (let offset = 0; offset < changes.length; offset += CLOUD_SYNC_PUSH_BATCH_SIZE) {
      const batch = changes.slice(offset, offset + CLOUD_SYNC_PUSH_BATCH_SIZE);
      const batchByKey = new Map();
      batch.forEach((ch) => {
        if (ch && ch.entityType && ch.itemId) {
          batchByKey.set(`${ch.entityType}:${ch.itemId}`, ch);
        }
      });

      let res = await cloudCall('syncPush', {
        storeId: clientStoreId,
        clientId,
        changes: batch
      });
      // SYNC_BUSY 退避重试：0.7 / 1.5 / 3 秒
      for (const delayMs of [700, 1500, 3000]) {
        if (res.ok || res.code !== 'SYNC_BUSY') break;
        await new Promise((resolve) => setTimeout(resolve, delayMs));
        res = await cloudCall('syncPush', {
          storeId: clientStoreId,
          clientId,
          changes: batch
        });
      }
      if (!res.ok && res.code === 'STORE_MISMATCH' && totalApplied === 0 && !opts.__mismatchRetried) {
        const alignRes = await alignCloudSessionToLocalStore(clientStoreId);
        if (alignRes.ok) {
          return cloudIncrementalPushInner({ ...opts, __mismatchRetried: true });
        }
        if (res.serverStoreId) {
          await alignCloudSandboxToServerStore(res.serverStoreId).catch(() => {});
          if (typeof render === 'function') render();
          return {
            ok: false, code: 'STORE_MISMATCH', serverStoreId: res.serverStoreId,
            error: '当前门店已不可用，已切换到可用门店；原门店待同步改动保留在原沙盒'
          };
        }
      }
      if (res.ok && res.storeId && clientStoreId && res.storeId !== clientStoreId) {
        return { ok: false, code: 'STORE_MISMATCH', serverStoreId: res.storeId, error: '云端返回门店与本地不一致，已停止推送，请刷新后重试' };
      }
      if (!res.ok) {
        if (totalApplied > 0) {
          saveCloudBaseline(nextBaseline, nextRevs);
        }
        if (res.status !== 401 && res.status !== 403) {
          saveCloudConfig({
            syncMode: 'incremental',
            brandRev: currentBrandRev,
            storeRev: currentStoreRev,
            syncRev: currentStoreRev,
            dataVersion: currentStoreRev,
            pendingPush: true,
            pendingAt: cfg.pendingAt || new Date().toISOString(),
            lastPushError: res.error || '网络异常，待稍后自动同步'
          });
          showCloudOfflineBanner('云端暂不可用，本地改动已暂存待同步');
        }
        return res;
      }

      const appliedList = Array.isArray(res.applied) ? res.applied : [];
      appliedList.forEach((a) => {
        if (!a || !a.entityType || !a.itemId) return;
        const revKey = `${a.entityType}:${a.itemId}`;
        nextRevs[revKey] = Number(a.rev || 0);
        const sent = batchByKey.get(revKey);
        applyItemToCloudBaseline(nextBaseline, a.entityType, a.itemId, Boolean(a.deleted), sent ? sent.data : null);
      });

      let conflicts = Array.isArray(res.conflicts) ? res.conflicts : [];
      const rejected = Array.isArray(res.rejected) ? res.rejected : [];
      totalApplied += appliedList.length;
      // settings 缺基线 rev 的冲突自愈：补记服务端 rev/基线后带正确 baseRev 重试一次，
      // 避免存量用户必须手动强制覆盖。游标已越过该条时拉取补不到，只能在推送侧补。
      if (!force && conflicts.length > 0) {
        const healable = [];
        const remaining = [];
        conflicts.forEach((c) => {
          const sent = c && batchByKey.get(`${c.entityType}:${c.itemId}`);
          const healableItem = sent && sent.baseRev === undefined
            && healSettingsBaselineFromServerItem(nextBaseline, nextRevs, c.entityType, c.serverItem);
          if (healableItem) {
            healable.push({ ...sent, baseRev: Number(c.serverItem.rev) });
          } else {
            remaining.push(c);
          }
        });
        if (healable.length > 0) {
          let retryRes = await cloudCall('syncPush', { storeId: clientStoreId, clientId, changes: healable });
          // 自愈重试同样走 SYNC_BUSY 退避，避免繁忙一次就把冲突留给用户处理
          for (const delayMs of [700, 1500, 3000]) {
            if (!retryRes || retryRes.ok || retryRes.code !== 'SYNC_BUSY') break;
            await new Promise((resolve) => setTimeout(resolve, delayMs));
            retryRes = await cloudCall('syncPush', { storeId: clientStoreId, clientId, changes: healable });
          }
          if (retryRes && retryRes.ok) {
            const retryApplied = Array.isArray(retryRes.applied) ? retryRes.applied : [];
            retryApplied.forEach((a) => {
              if (!a || !a.entityType || !a.itemId) return;
              const revKey = `${a.entityType}:${a.itemId}`;
              nextRevs[revKey] = Number(a.rev || 0);
              const sent = batchByKey.get(revKey);
              applyItemToCloudBaseline(nextBaseline, a.entityType, a.itemId, Boolean(a.deleted), sent ? sent.data : null);
            });
            totalApplied += retryApplied.length;
            currentBrandRev = Math.max(currentBrandRev, Number(retryRes.brandRev || 0));
            currentStoreRev = Math.max(currentStoreRev, Number(retryRes.storeRev || retryRes.currentRev || 0));
            conflicts = remaining.concat(Array.isArray(retryRes.conflicts) ? retryRes.conflicts : []);
          } else {
            // 重试失败（网络等）：基线已补记，下次推送自然带正确 baseRev；本次仍报冲突保留待推送
            conflicts = remaining.concat(conflicts.filter((c) => !remaining.includes(c)));
          }
        }
      }
      conflicts.forEach((c) => {
        const detail = { ...c };
        const sent = c && batchByKey.get(`${c.entityType}:${c.itemId}`);
        if (sent && sent.data) detail.localData = sent.data;
        allConflicts.push(detail);
      });
      allRejected.push(...rejected);
      currentBrandRev = Math.max(currentBrandRev, Number(res.brandRev || 0));
      currentStoreRev = Math.max(currentStoreRev, Number(res.storeRev || res.currentRev || 0));
      if (res.updatedAt) lastUpdatedAt = res.updatedAt;
      saveCloudBaseline(nextBaseline, nextRevs);
    }

    const rejectedSummary = allRejected.length > 0
      ? Array.from(new Set(allRejected.map((r) => `${(r && r.entityType) || 'unknown'}:${(r && r.reason) || 'REJECTED'}`))).slice(0, 3).join('、')
      : '';
    const hasIssues = allConflicts.length > 0 || allRejected.length > 0;
    const pushErrParts = [];
    if (allConflicts.length > 0) pushErrParts.push(`${allConflicts.length} 条记录存在并发冲突`);
    if (allRejected.length > 0) pushErrParts.push(`${allRejected.length} 条记录被云端拒绝（${rejectedSummary}）`);
    const pushErrMsg = pushErrParts.join('；');

    saveCloudConfig({
      syncMode: 'incremental',
      brandRev: currentBrandRev,
      storeRev: currentStoreRev,
      syncRev: currentStoreRev,
      dataVersion: currentStoreRev,
      store: { ...(cfg.store || {}), dataVersion: currentStoreRev },
      lastSyncAt: formatCloudTime(lastUpdatedAt),
      pendingPush: hasIssues,
      pendingAt: hasIssues ? (cfg.pendingAt || new Date().toISOString()) : '',
      lastPushError: pushErrMsg,
      conflictVersion: allConflicts.length > 0 ? Math.max(currentBrandRev, currentStoreRev) : 0
    });
    if (allConflicts.length > 0) {
      saveCloudConflictDetails(allConflicts);
    } else {
      clearCloudConflictDetails();
    }
    if (!hasIssues) hideCloudOfflineBanner();
    return {
      ok: true,
      mode: 'incremental',
      brandRev: currentBrandRev,
      storeRev: currentStoreRev,
      dataVersion: currentStoreRev,
      appliedCount: totalApplied,
      conflicts: allConflicts,
      rejected: allRejected,
      error: pushErrMsg
    };
  } finally {
    __cloudPushInFlight = false;
  }
}

function scheduleCloudAutoPush() {
  if (__skipCloudAutoPush) return;
  const cfg = loadCloudConfig();
  if (!isCloudSignedIn() || isCloudReadOnly()) return;
  if (!assertCloudSandboxOwnership()) return;
  // 店长本地改动立即标记为待同步（Outbox），避免离线修改后被启动拉取覆盖
  saveCloudConfig({
    pendingPush: true,
    pendingAt: new Date().toISOString()
  });
  if (!cfg.autoSync) return;
  // 已有冲突未处理时不盲推同一批条目（只标 pendingPush，等用户处理冲突；
  // 手动同步/强制覆盖不受此限）
  if (Number(cfg.conflictVersion || 0) > 0) return;
  if (__cloudAutoPushTimer !== null) clearTimeout(__cloudAutoPushTimer);
  __cloudAutoPushTimer = setTimeout(() => {
    __cloudAutoPushTimer = null;
    cloudIncrementalPush({ auto: true }).then((res) => {
      if (res && res.ok && Array.isArray(res.rejected) && res.rejected.length > 0) {
        if (typeof showToast === 'function') {
          showToast(res.error || `${res.rejected.length} 条记录被云端拒绝，请检查云函数版本或权限`, true);
        }
      } else if (res && res.ok && Array.isArray(res.conflicts) && res.conflicts.length > 0) {
        if (typeof showToast === 'function') {
          showToast(`${res.conflicts.length} 条记录存在云端并发冲突，请在「门店云同步」处理`, true);
        }
      } else if (res && !res.ok && res.code === 'VERSION_CONFLICT') {
        if (typeof showToast === 'function') {
          showToast('云端有更新版本，请在「门店云同步」中处理冲突', true);
        }
      }
    }).catch(() => {});
  }, 1800);
}

let __cloudListenersBound = false;
async function flushPendingCloudPush(opts = {}) {
  const cfg = loadCloudConfig();
  if (!isCloudSignedIn() || isCloudReadOnly() || !hasPendingCloudPush()) {
    return { ok: true, skipped: true };
  }
  if (Number(cfg.conflictVersion || 0) > 0 || (Number(cfg.storeRev || 0) === 0 && Number(cfg.brandRev || 0) === 0 && Number(cfg.syncRev || 0) === 0)) {
    return { ok: true, skipped: true, reason: 'awaiting_pull_or_resolution' };
  }
  const res = await cloudIncrementalPush({ auto: true });
  if (res.ok && res.skippedAutoBrandBatch) {
    if (!opts.silent && typeof showToast === 'function') {
      showToast(`检测到 ${res.skippedAutoBrandBatch} 条品牌数据差异，已暂停自动补传，请手动同步确认`, true);
    }
  } else if (res.ok) {
    if (!opts.silent && typeof showToast === 'function') {
      showToast(`已自动补传本地改动（v${res.dataVersion || 0}）`);
    }
  } else if (res.code === 'VERSION_CONFLICT') {
    if (!opts.silent && typeof showToast === 'function') {
      showToast('检测到云端版本冲突，请在「门店云同步」中处理', true);
    }
  }
  return res;
}

function initCloudSyncListeners() {
  if (__cloudListenersBound || typeof window === 'undefined') return;
  __cloudListenersBound = true;
  const onRecover = () => {
    if (!isCloudSignedIn()) return;
    if (typeof flushPendingUserSyncFields === 'function' && typeof hasPendingUserSync === 'function' && hasPendingUserSync()) {
      flushPendingUserSyncFields({ silent: true }).catch(() => {});
    }
    const cfg = loadCloudConfig();
    const hasSynced = Number(cfg.storeRev || 0) > 0 || Number(cfg.brandRev || 0) > 0 || Number(cfg.syncRev || 0) > 0;
    if (!isCloudReadOnly() && hasPendingCloudPush() && !(Number(cfg.conflictVersion || 0) > 0) && hasSynced) {
      flushPendingCloudPush({ silent: false }).catch(() => {});
    }
  };
  window.addEventListener('online', onRecover);
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') onRecover();
  });
}

const CLOUD_BRAND_SCOPED_PERMS = new Set([
  'brandManage',
  'storeCreate',
  'recipeWrite',
  'sopWrite',
  'brandSettingsWrite'
]);

const CLOUD_ROLE_DEFAULT_PERMS = {
  brand_owner: [
    'brandManage', 'storeCreate', 'storeManage', 'memberManage',
    'recipeWrite', 'sopWrite', 'brandSettingsWrite',
    'storeRecipeWrite', 'storeSopWrite',
    'inventoryWrite', 'stocktakeSubmit', 'batchWrite',
    'storeSettingsManage', 'printerBind', 'labelPrint', 'dataRead'
  ],
  owner: [
    'storeManage', 'memberManage',
    'storeRecipeWrite', 'storeSopWrite',
    'inventoryWrite', 'stocktakeSubmit', 'batchWrite',
    'storeSettingsManage', 'printerBind', 'labelPrint', 'dataRead'
  ],
  manager: ['inventoryWrite', 'stocktakeSubmit', 'batchWrite', 'labelPrint', 'dataRead'],
  staff: ['stocktakeSubmit', 'batchWrite', 'labelPrint', 'dataRead'],
  viewer: ['dataRead']
};

const CLOUD_PERMISSION_META = [
  { key: 'storeRecipeWrite', label: '本店自建配方编辑', group: 'store' },
  { key: 'storeSopWrite', label: '本店自建备料/SOP编辑', group: 'store' },
  { key: 'inventoryWrite', label: '仓库库存修改', group: 'store' },
  { key: 'batchWrite', label: '效期批次修改', group: 'store' },
  { key: 'stocktakeSubmit', label: '提交盘点', group: 'store' },
  { key: 'printerBind', label: '绑定/管理打印机', group: 'store' },
  { key: 'labelPrint', label: '打印标签', group: 'store' },
  { key: 'storeSettingsManage', label: '门店设置（预警/隐藏总部条目）', group: 'store' },
  { key: 'storeManage', label: '修改门店名称', group: 'store' },
  { key: 'memberManage', label: '管理本店成员', group: 'store' },
  { key: 'recipeWrite', label: '总部配方编辑/推送', group: 'brand' },
  { key: 'sopWrite', label: '总部备料/SOP编辑/推送', group: 'brand' },
  { key: 'brandSettingsWrite', label: '品牌分类与总部物料库', group: 'brand' },
  { key: 'storeCreate', label: '新建门店', group: 'brand' },
  { key: 'brandManage', label: '品牌级管理（停用门店等）', group: 'brand' }
];

function computeRoleEffectivePermSet(role, overrides) {
  const set = new Set(CLOUD_ROLE_DEFAULT_PERMS[role] || ['dataRead']);
  const ov = overrides && typeof overrides === 'object' ? overrides : {};
  Object.entries(ov).forEach(([k, v]) => {
    // 存量品牌级覆盖对非总账号不生效（与服务端一致）
    if (v === true && role !== 'brand_owner' && CLOUD_BRAND_SCOPED_PERMS.has(k)) return;
    if (v === true) set.add(k);
    else if (v === false) set.delete(k);
  });
  return set;
}

function openCloudMemberPermissionsModal(userId) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const member = (__cloudCachedMembers || []).find((m) => m && m.userId === userId && !m.isBrandOwner);
  if (!member) {
    if (typeof showToast === 'function') showToast('未找到该成员信息，请先刷新列表');
    return;
  }
  const canBrandAdmin = isCloudBrandOwner();
  const baseDefaults = new Set(CLOUD_ROLE_DEFAULT_PERMS[member.role] || ['dataRead']);
  const effective = computeRoleEffectivePermSet(member.role, member.permissions);
  // 品牌级权限只随总账号角色存在，不可覆盖授予单店成员，弹窗不再展示可勾选项
  const visiblePerms = CLOUD_PERMISSION_META.filter((p) => p.group === 'store');

  form.dataset.mode = 'cloud-member-perms';
  form.dataset.editId = member.userId;
  form.dataset.memberRole = member.role || 'viewer';
  form.dataset.storeId = member.storeId || member.scopeId || getCurrentCloudStoreId();
  title.textContent = `权限设置 · ${member.displayName || member.username}`;

  const renderGroup = (groupKey, groupTitle) => {
    const items = visiblePerms.filter((p) => p.group === groupKey);
    if (items.length === 0) return '';
    return `
      <div class="variant-editor-card space-y-2">
        <p class="text-[12px] font-semibold" style="color: var(--muted);">${groupTitle}</p>
        ${items.map((p) => {
          const checked = effective.has(p.key);
          const isDefault = baseDefaults.has(p.key);
          const disabledBrand = !canBrandAdmin && CLOUD_BRAND_SCOPED_PERMS.has(p.key);
          return `
            <label class="flex items-center justify-between gap-2 py-1.5 border-t cursor-pointer" style="border-color: rgba(120,120,128,0.12);">
              <span class="text-[13px] font-medium">${escapeHtml(p.label)} ${isDefault ? '<span class="text-[10.5px]" style="color: var(--muted);">（角色默认）</span>' : ''}</span>
              <input type="checkbox" name="perm_${p.key}" data-perm-key="${p.key}" ${checked ? 'checked' : ''} ${disabledBrand ? 'disabled' : ''} class="w-4 h-4 accent-blue-600" />
            </label>
          `;
        }).join('')}
      </div>
    `;
  };

  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px] leading-relaxed" style="color: var(--muted);">当前角色：<strong>${getCloudRoleLabel(member.role)}</strong>。勾选或取消勾选会以「个人覆盖」方式保存，未改动的项仍跟随角色默认权限。</p>
    ${renderGroup('store', '门店级权限（仅作用于该门店）')}
    ${canBrandAdmin ? '<div class="variant-editor-card"><p class="text-[12px] leading-relaxed" style="color: var(--muted);">品牌级权限（总部配方/SOP、物料库、新建/停用门店、品牌管理）仅品牌总账号角色拥有，不可通过个人覆盖授予单店成员。如需移交品牌管理，请使用「转移品牌总账号」。</p></div>' : ''}
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">保存权限</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function renderCloudMembersHtml(members, currentUserId) {
  if (!Array.isArray(members) || members.length === 0) {
    return `<p class="text-[12px] text-center py-2" style="color: var(--muted);">暂无成员数据，点击上方「刷新」读取</p>`;
  }
  const cfg = loadCloudConfig();
  const actorIsBrandOwner = isCloudBrandOwner();
  const currentStoreId = getCurrentCloudStoreId();
  const usableStores = (cfg.stores || []).filter((st) => st && !st.deletedAt && st.status !== 'archived');
  const roleOptions = [
    { value: 'owner', label: '店长' },
    { value: 'manager', label: '主管' },
    { value: 'staff', label: '店员' },
    { value: 'viewer', label: '只读' }
  ];
  return members.map((m) => {
    const isSelf = m.userId === currentUserId;
    const isBrandOwner = m.role === 'brand_owner' || m.isBrandOwner;
    const accountActive = m.accountActive !== undefined ? m.accountActive !== false : m.active !== false;
    const membershipActive = m.membershipActive !== false;
    const memberStoreId = m.storeId || m.scopeId || currentStoreId;
    const roleLabel = getCloudRoleLabel(m.role);
    const badgeCls = (isBrandOwner || m.role === 'owner') ? 'num-ok' : '';
    const overrideCount = m.permissions && typeof m.permissions === 'object' ? Object.keys(m.permissions).length : 0;
    // 单店店长不能动同级店长（服务端同样拦截）
    const peerOwnerBlocked = !actorIsBrandOwner && m.role === 'owner' && !isSelf;
    const canManage = !isSelf && !isBrandOwner && !peerOwnerBlocked;
    const selectHtml = canManage
      ? `<select data-action="cloud-change-member-role" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" class="glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--accent-deep); border: 0; outline: none; background: rgba(120,120,128,0.12);">${roleOptions.map(opt => `<option value="${opt.value}" ${m.role === opt.value ? 'selected' : ''}>${opt.label}</option>`).join('')}</select>`
      : '';
    return `
      <div class="flex items-center justify-between gap-2 py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
        <div class="min-w-0 flex-1">
          <div class="flex items-center gap-1.5 flex-wrap">
            <p class="text-[13px] font-semibold truncate">${escapeHtml(m.displayName || m.username)}${isSelf ? '（我）' : ''}</p>
            <span class="glass-chip px-2 py-0.5 rounded-full text-[10.5px] font-semibold ${badgeCls}" ${badgeCls ? '' : 'style="color: var(--muted);"'}>${roleLabel}${isBrandOwner ? ' · 全品牌' : ''}</span>
            ${overrideCount > 0 ? `<span class="glass-chip px-1.5 py-0.5 rounded-full text-[10px] font-semibold" style="color: var(--accent-deep);">已自定义 ${overrideCount} 项</span>` : ''}
            ${!accountActive ? `<span class="status-badge status-danger text-[10px] px-1.5 py-0.5 font-semibold">账号已停用</span>` : ''}
            ${accountActive && !membershipActive && !isBrandOwner ? `<span class="status-badge status-danger text-[10px] px-1.5 py-0.5 font-semibold">本店已停用</span>` : ''}
          </div>
          <p class="text-[11px] truncate mt-0.5" style="color: var(--muted);">账号：${escapeHtml(m.username)}${m.storeName ? ` · ${escapeHtml(m.storeName)}` : ''}${isBrandOwner ? '（总账号常驻，全部门店可见）' : ''}</p>
        </div>
        <div class="flex items-center gap-1.5 shrink-0 flex-wrap justify-end">
          ${selectHtml}
          ${canManage ? `
            <button type="button" data-action="cloud-open-member-perms" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--accent-deep);">权限</button>
            <button type="button" data-action="cloud-toggle-member-active" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" data-next-active="${membershipActive ? '0' : '1'}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold ${membershipActive ? 'num-danger' : 'num-ok'}">${membershipActive ? '本店停用' : '本店启用'}</button>
            ${actorIsBrandOwner && usableStores.length > 1 ? `<button type="button" data-action="cloud-open-transfer-member" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--muted);">调店</button>` : ''}
            <button type="button" data-action="cloud-remove-member-from-store" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" data-username="${escapeHtml(m.username)}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold num-danger">移出本店</button>
            ${actorIsBrandOwner ? `<button type="button" data-action="cloud-toggle-account-active" data-user-id="${escapeHtml(m.userId)}" data-username="${escapeHtml(m.username)}" data-next-active="${accountActive ? '0' : '1'}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold ${accountActive ? 'num-danger' : 'num-ok'}">${accountActive ? '停用账号' : '启用账号'}</button>` : ''}
          ` : ''}
          ${(!isBrandOwner && !peerOwnerBlocked) || isSelf ? `<button type="button" data-action="cloud-reset-member-pwd" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" data-username="${escapeHtml(m.username)}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--muted);">改密</button>` : ''}
        </div>
      </div>
    `;
  }).join('');
}

function openCloudSyncModal(initialTab) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;

  const cfg = loadCloudConfig();
  const signedIn = isCloudSignedIn();
  if (initialTab === 'login' || initialTab === 'register') {
    __cloudAuthTab = initialTab;
  }

  if (!signedIn) {
    if (typeof closeModal === 'function') closeModal();
    showAuthGate(__cloudAuthTab);
    return;
  }

  const canPush = !(typeof isCloudReadOnly === 'function' && isCloudReadOnly());
  const owner = isCloudOwner();
  const user = cfg.user || {};
  const store = cfg.store || {};
  const brandRev = Number(cfg.brandRev || 0);
  const storeRev = Number(cfg.storeRev || cfg.dataVersion || 0);
  form.dataset.mode = 'cloud-settings';
  delete form.dataset.editId;
  title.textContent = '门店云同步';

  form.innerHTML = `
    <div class="variant-editor-card space-y-2">
      <div class="flex items-start justify-between gap-2">
        <div class="min-w-0">
          <div class="flex items-center gap-2 flex-wrap">
            <h3 class="text-[16px] font-bold truncate">${escapeHtml(store.name || '未命名门店')}</h3>
            <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold ${canPush ? 'num-ok' : ''}" ${canPush ? '' : 'style="color: var(--muted);"'}>${getCloudRoleLabel(cfg.role || user.role)}</span>
          </div>
          <p class="text-[12px] mt-0.5" style="color: var(--muted);">账号：${escapeHtml(user.displayName || user.username)}（${escapeHtml(user.username || '')}）</p>
        </div>
        <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold shrink-0" style="color: var(--accent-deep);">品牌 v${brandRev} · 门店 v${storeRev}</span>
      </div>
      ${cfg.lastSyncAt ? `<p class="text-[11.5px]" style="color: var(--muted);">最近同步：${escapeHtml(cfg.lastSyncAt)}</p>` : ''}
      ${canPush && cfg.pendingPush && cfg.conflictVersion > 0 ? (() => { const details = loadCloudConflictDetails(); const lines = cloudConflictSummaryLines(details); return `<div class="space-y-2 pt-1"><p class="text-[11.5px] font-semibold" style="color: #C81E1E;">检测到 ${details.length > 0 ? details.length : ''} 条记录并发冲突：请选择保留哪一端的数据（建议先导出 JSON 备份）。</p>${lines.length > 0 ? `<div class="text-[11.5px] leading-relaxed" style="color: var(--muted);">${lines.map((l) => escapeHtml(l)).join('<br>')}${details.length > lines.length ? `<br>· 其余 ${details.length - lines.length} 条略` : ''}</div>` : ''}<div class="grid grid-cols-3 gap-2"><button type="button" data-action="cloud-conflict-cancel" class="btn-tap glass-chip py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--muted);">取消</button><button type="button" data-action="cloud-resolve-remote" class="btn-tap glass-chip py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--accent-deep);">采用云端数据</button><button type="button" data-action="cloud-resolve-local" class="btn-tap py-1.5 rounded-full text-[12px] font-semibold text-white" style="background: #DC2626;">强制覆盖云端</button></div></div>`; })() : ''}
      ${canPush && cfg.pendingPush && !(cfg.conflictVersion > 0) ? `<p class="text-[11.5px] font-semibold" style="color: #B45309;">有本地改动尚未同步到云端${cfg.lastPushError ? `（${escapeHtml(cfg.lastPushError)}）` : ''}。</p>` : ''}
      ${!canPush ? `<p class="text-[11.5px] font-semibold" style="color: #B45309;">当前账号为只读权限：可查看与拉取最新门店数据，无法修改或推送。</p>` : ''}
    </div>

    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>

    <div class="grid ${canPush ? 'grid-cols-2' : 'grid-cols-1'} gap-2.5">
      <button type="button" data-action="cloud-pull" class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1.5" style="color: var(--accent-deep);">
        <i data-lucide="cloud-download" class="w-4 h-4"></i> 拉取最新数据
      </button>
      ${canPush ? `
        <button type="button" data-action="cloud-push" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13px] font-semibold text-white inline-flex items-center justify-center gap-1.5">
          <i data-lucide="cloud-upload" class="w-4 h-4"></i> ${cfg.pendingPush ? '立即补传' : '推送当前数据'}
        </button>
      ` : ''}
    </div>

    ${canPush ? `
      <div class="flex items-center justify-between px-3.5 py-2.5 rounded-2xl" style="background: rgba(120, 120, 128, 0.12);">
        <div>
          <p class="text-[13.5px] font-semibold">自动同步到云端</p>
          <p class="text-[11px]" style="color: var(--muted);">修改有权限的数据后自动推送</p>
        </div>
        <button type="button" role="switch" aria-checked="${cfg.autoSync ? 'true' : 'false'}" data-action="cloud-toggle-auto-sync" class="ios-switch ${cfg.autoSync ? 'is-on' : ''}">
          <span class="ios-switch-thumb"></span>
        </button>
      </div>

    ` : ''}
    <p class="text-[11.5px] text-center leading-relaxed" style="color: var(--muted);">账号、密码与成员角色管理已统一收口到「我的」页面顶部账号卡片。</p>
  `;

  showModal();
  refreshIcons();
}

function cloudUsableStores() {
  const cfg = loadCloudConfig();
  return (cfg.stores || []).filter((st) => st && st.storeId && !st.deletedAt && st.status !== 'archived');
}

function openCloudCreateMemberModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const currentStoreId = getCurrentCloudStoreId();
  const stores = cloudUsableStores();
  form.dataset.mode = 'cloud-create-member';
  delete form.dataset.editId;
  title.textContent = '新增门店账号';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <div>
      <label class="field-label">所属门店 *</label>
      ${isCloudBrandOwner() && stores.length > 1
        ? renderSelectShell({
            name: 'storeId',
            selected: currentStoreId,
            options: stores.map((st) => ({ value: st.storeId, label: st.name || '未命名门店' }))
          })
        : `<p class="text-[13px] font-semibold px-1 py-1">${escapeHtml((cfg.store && cfg.store.name) || '当前门店')}</p>
           <input type="hidden" name="storeId" value="${escapeHtml(currentStoreId)}" />`}
    </div>
    <div>
      <label class="field-label">显示昵称 *</label>
      <input name="displayName" required placeholder="例如：小茶（早班）" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">登录账号 *</label>
      <input name="username" required autocapitalize="none" placeholder="3-40 位字母、数字或 . _ @ -" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">初始密码（至少 8 位）*</label>
      <input name="password" type="password" required minlength="8" placeholder="请输入初始密码" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">账号权限</label>
      ${renderSelectShell({
        name: 'role',
        selected: 'staff',
        options: [
          { value: 'staff', label: '店员（效期批次、盘点提交、打印标签）' },
          { value: 'manager', label: '主管（库存/效期/盘点读写、打印标签）' },
          { value: 'viewer', label: '只读（仅查看配方 / 仓库 / 效期 / 备料）' },
          { value: 'owner', label: '店长（本店全部管理 + 绑定打印 + 成员管理）' }
        ]
      })}
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">创建账号</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudAddMembershipModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const currentStoreId = getCurrentCloudStoreId();
  const stores = cloudUsableStores();
  form.dataset.mode = 'cloud-add-membership';
  delete form.dataset.editId;
  title.textContent = '已有账号加店';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px] leading-relaxed" style="color: var(--muted);">把品牌内已有账号加入门店，账号密码不变；该成员在其他门店的角色不受影响。</p>
    <div>
      <label class="field-label">登录账号 *</label>
      <input name="username" required autocapitalize="none" placeholder="输入已有账号名" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">加入门店 *</label>
      ${isCloudBrandOwner() && stores.length > 1
        ? renderSelectShell({
            name: 'storeId',
            selected: currentStoreId,
            options: stores.map((st) => ({ value: st.storeId, label: st.name || '未命名门店' }))
          })
        : `<p class="text-[13px] font-semibold px-1 py-1">${escapeHtml((cfg.store && cfg.store.name) || '当前门店')}</p>
           <input type="hidden" name="storeId" value="${escapeHtml(currentStoreId)}" />`}
    </div>
    <div>
      <label class="field-label">在该店的角色</label>
      ${renderSelectShell({
        name: 'role',
        selected: 'staff',
        options: [
          { value: 'staff', label: '店员' },
          { value: 'manager', label: '主管' },
          { value: 'viewer', label: '只读' },
          { value: 'owner', label: '店长' }
        ]
      })}
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">加入门店</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudTransferMemberModal(userId, fromStoreId) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const member = (__cloudCachedMembers || []).find((m) => m && m.userId === userId && !m.isBrandOwner);
  const stores = cloudUsableStores().filter((st) => st.storeId !== fromStoreId);
  if (!member || stores.length === 0) {
    if (typeof showToast === 'function') showToast('暂无可调入的门店', true);
    return;
  }
  form.dataset.mode = 'cloud-transfer-member';
  form.dataset.editId = userId;
  form.dataset.storeId = fromStoreId;
  title.textContent = `调店 · ${member.displayName || member.username}`;
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px] leading-relaxed" style="color: var(--muted);">调店后该成员将离开「${escapeHtml(member.storeName || '原门店')}」，只保留调入门店的成员资格；账号密码不变。</p>
    <div>
      <label class="field-label">调入门店 *</label>
      ${renderSelectShell({
        name: 'toStoreId',
        selected: stores[0].storeId,
        options: stores.map((st) => ({ value: st.storeId, label: st.name || '未命名门店' }))
      })}
    </div>
    <div>
      <label class="field-label">调入后角色</label>
      ${renderSelectShell({
        name: 'role',
        selected: member.role || 'staff',
        options: [
          { value: 'staff', label: '店员' },
          { value: 'manager', label: '主管' },
          { value: 'viewer', label: '只读' },
          { value: 'owner', label: '店长' }
        ]
      })}
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">确认调店</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudRenameBrandModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  form.dataset.mode = 'cloud-rename-brand';
  delete form.dataset.editId;
  title.textContent = '修改品牌名称';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <div>
      <label class="field-label">品牌名称 *</label>
      <input name="name" required maxlength="60" value="${escapeHtml((cfg.brand && cfg.brand.name) || '')}" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">保存</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudRenameStoreModal(storeId, storeName) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-rename-store';
  form.dataset.storeId = storeId || getCurrentCloudStoreId();
  title.textContent = '修改门店名称';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <div>
      <label class="field-label">门店名称 *</label>
      <input name="name" required maxlength="60" value="${escapeHtml(storeName || '')}" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">保存</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudStoreSwitcherModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const currentStoreId = getCurrentCloudStoreId();
  const stores = (cfg.stores || []).filter((st) => st && !st.deletedAt);
  form.dataset.mode = 'cloud-store-switcher';
  delete form.dataset.editId;
  title.textContent = '切换门店';
  form.innerHTML = `
    <p class="text-[12px]" style="color: var(--muted);">${escapeHtml((cfg.brand && cfg.brand.name) || '当前品牌')} · 当前在「${escapeHtml((cfg.store && cfg.store.name) || '')}」</p>
    <div class="variant-editor-card space-y-1">
      ${stores.map((st) => {
        const isCurrent = st.storeId === currentStoreId;
        const disabled = st.status === 'archived';
        return `<div class="flex items-center justify-between gap-2 py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
          <div class="min-w-0 flex-1">
            <p class="text-[13.5px] font-semibold truncate">${escapeHtml(st.name || '未命名门店')}</p>
            ${disabled ? '<p class="text-[11px] num-danger">已停用，不能进入</p>' : ''}
          </div>
          ${isCurrent
            ? '<span class="glass-chip px-2 py-1 rounded-full text-[11px] font-semibold num-ok">当前</span>'
            : (disabled ? '' : `<button type="button" data-action="cloud-switch-store" data-store-id="${escapeHtml(st.storeId)}" class="btn-tap glass-chip px-3 py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--accent-deep);">切换</button>`)}
        </div>`;
      }).join('')}
    </div>
    <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">门店与成员管理</button>
  `;
  showModal();
  refreshIcons();
}

function openCloudDeletedStoresModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-deleted-stores';
  delete form.dataset.editId;
  title.textContent = '已删除门店';
  form.innerHTML = `<p class="text-[12px] text-center py-3" style="color: var(--muted);">正在读取…</p>`;
  showModal();
  cloudListDeletedStores().then((res) => {
    if (!res.ok) {
      form.innerHTML = `<p class="text-[12.5px] text-center py-3" style="color: #C81E1E;">${escapeHtml(res.error || '读取失败')}</p>
        <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">返回</button>`;
      return;
    }
    const stores = Array.isArray(res.stores) ? res.stores : [];
    form.innerHTML = `
      <p class="text-[12px] leading-relaxed" style="color: var(--muted);">软删除的门店数据归档保留，删除后 30 天内可恢复，恢复后成员关系一并重新启用。</p>
      ${stores.length === 0
        ? '<p class="text-[12.5px] text-center py-3" style="color: var(--muted);">暂无已删除门店</p>'
        : `<div class="variant-editor-card space-y-1">${stores.map((st) => `
            <div class="flex items-center justify-between gap-2 py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
              <div class="min-w-0 flex-1">
                <p class="text-[13.5px] font-semibold truncate">${escapeHtml(st.name || '未命名门店')}</p>
                <p class="text-[11px]" style="color: var(--muted);">删除于 ${escapeHtml(formatCloudTime(st.deletedAt) || st.deletedAt || '')} · 可恢复至 ${escapeHtml(formatCloudTime(st.restoreDeadline) || '')}</p>
              </div>
              <button type="button" data-action="cloud-restore-store" data-store-id="${escapeHtml(st.storeId)}" class="btn-tap glass-chip px-3 py-1.5 rounded-full text-[12px] font-semibold num-ok">恢复</button>
            </div>`).join('')}</div>`}
      <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">返回</button>
    `;
    refreshIcons();
  }).catch(() => {});
}

const CLOUD_AUDIT_ACTION_LABELS = {
  'member.create': '新增成员',
  'member.addToStore': '已有账号加店',
  'member.removeFromStore': '移出门店',
  'member.transferStore': '成员调店',
  'member.roleChange': '修改角色',
  'member.permissionsChange': '修改权限',
  'member.disableInStore': '本店停用成员',
  'member.enableInStore': '本店启用成员',
  'member.disableAccount': '停用账号',
  'member.enableAccount': '启用账号',
  'member.passwordReset': '重置成员密码',
  'store.create': '新建门店',
  'store.rename': '门店改名',
  'store.disable': '停用门店',
  'store.enable': '启用门店',
  'store.delete': '删除门店',
  'store.restore': '恢复门店',
  'brand.rename': '品牌改名',
  'brand.transferOwner': '转让总账号'
};

function renderCloudAuditLogsHtml(logs) {
  if (!Array.isArray(logs) || logs.length === 0) {
    return '<p class="text-[12.5px] text-center py-3" style="color: var(--muted);">暂无审计记录</p>';
  }
  const cfg = loadCloudConfig();
  const storeNameOf = (sid) => {
    const st = (cfg.stores || []).find((x) => x && x.storeId === sid);
    return st ? st.name : '';
  };
  return logs.map((log) => {
    const label = CLOUD_AUDIT_ACTION_LABELS[log.action] || log.action;
    const detail = log.detail || {};
    const bits = [];
    if (detail.username) bits.push(`账号 ${detail.username}`);
    if (detail.from && detail.to) bits.push(`${detail.from} → ${detail.to}`);
    else if (detail.name) bits.push(detail.name);
    if (detail.role) bits.push(`角色 ${getCloudRoleLabel(detail.role)}`);
    if (detail.fromStoreName && detail.toStoreName) bits.push(`${detail.fromStoreName} → ${detail.toStoreName}`);
    const storeName = storeNameOf(log.storeId);
    return `<div class="py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
      <div class="flex items-center justify-between gap-2">
        <p class="text-[13px] font-semibold">${escapeHtml(label)}</p>
        <span class="text-[11px] shrink-0" style="color: var(--muted);">${escapeHtml(formatCloudTime(log.createdAt) || log.createdAt || '')}</span>
      </div>
      <p class="text-[11.5px] mt-0.5" style="color: var(--muted);">操作人：${escapeHtml(log.actorName || log.actorId || '-')}${storeName ? ` · 门店：${escapeHtml(storeName)}` : ''}${bits.length ? ` · ${escapeHtml(bits.join(' · '))}` : ''}</p>
    </div>`;
  }).join('');
}

function openCloudAuditLogsModal(offset = 0) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-audit-logs';
  delete form.dataset.editId;
  title.textContent = '审计日志';
  if (offset === 0) {
    form.innerHTML = `<p class="text-[12px] text-center py-3" style="color: var(--muted);">正在读取…</p>`;
    showModal();
  }
  cloudListAuditLogs(offset, 50).then((res) => {
    const prevHtml = offset > 0 ? (document.getElementById('cloud-audit-list') || {}).innerHTML || '' : '';
    if (!res.ok) {
      form.innerHTML = `<p class="text-[12.5px] text-center py-3" style="color: #C81E1E;">${escapeHtml(res.error || '读取失败')}</p>
        <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">返回</button>`;
      return;
    }
    form.innerHTML = `
      ${res.auditUnavailable ? '<p class="text-[12px]" style="color: #B45309;">审计集合尚未创建（部署需建 audit_logs 集合+索引），暂无记录。</p>' : ''}
      <div id="cloud-audit-list" class="variant-editor-card space-y-0">${prevHtml}${renderCloudAuditLogsHtml(res.logs)}</div>
      ${res.hasMore ? `<button type="button" data-action="cloud-audit-more" data-offset="${offset + 50}" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold" style="color: var(--accent-deep);">加载更多</button>` : ''}
      <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">返回</button>
    `;
    refreshIcons();
  }).catch(() => {});
}

function openCloudChangePasswordModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-change-password';
  delete form.dataset.editId;
  title.textContent = '修改登录密码';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <div>
      <label class="field-label">原密码 *</label>
      <input name="oldPassword" type="password" required autocomplete="current-password" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">新密码（至少 8 位）*</label>
      <input name="newPassword" type="password" required minlength="8" autocomplete="new-password" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">保存新密码</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudBindEmailModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const user = cfg.user || {};
  const currentEmail = (user.emailVerified && user.email) ? user.email : '';
  form.dataset.mode = 'cloud-bind-email';
  delete form.dataset.editId;
  title.textContent = currentEmail ? '更换绑定邮箱' : '绑定邮箱';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    ${currentEmail ? `<p class="text-[12px]" style="color: var(--muted);">当前已绑定：${escapeHtml(currentEmail)}</p>` : `<p class="text-[12px]" style="color: var(--muted);">绑定后可用于邮箱验证码登录及找回密码。</p>`}
    <div>
      <label class="field-label">邮箱地址 *</label>
      <input id="bind-email-input" name="email" type="email" required autocomplete="email" autocapitalize="none" placeholder="例如：name@163.com 或 name@qq.com" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">邮箱验证码（6 位）*</label>
      <div class="flex items-center gap-2">
        <input name="code" type="text" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" required autocomplete="one-time-code" placeholder="输入 6 位验证码" class="glass-input flex-1 text-[13.5px]" />
        <button type="button" data-action="cloud-send-bind-email-code" class="btn-tap glass-chip px-3.5 py-2.5 rounded-full text-[12.5px] font-semibold shrink-0" style="color: var(--accent-deep);">发送验证码</button>
      </div>
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">确认绑定</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudCreateStoreModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-create-store';
  delete form.dataset.editId;
  title.textContent = '新建门店';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px]" style="color: var(--muted);">新门店将自动共享当前品牌的配方、SOP 与分类设置，库存与效期记录按门店独立管理。</p>
    <div>
      <label class="field-label">门店名称 *</label>
      <input name="storeName" required maxlength="60" placeholder="例如：浦东世纪大道店" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">创建并切换</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudTransferBrandOwnerModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const selfId = (cfg.user && cfg.user.userId) || '';
  const candidates = (__cloudCachedMembers || []).filter(m => m && m.userId !== selfId && !m.isBrandOwner && m.active !== false && m.accountActive !== false && m.membershipActive !== false);
  form.dataset.mode = 'cloud-transfer-owner';
  delete form.dataset.editId;
  title.textContent = '转移品牌总账号';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px] leading-relaxed" style="color: #B45309;">转移后对方将成为品牌总账号（拥有全部门店与配方管理权限），你的账号将降级为当前门店店长。请谨慎操作。</p>
    ${candidates.length === 0
      ? `<p class="text-[12.5px] text-center py-3" style="color: var(--muted);">暂无可转移的启用成员，请先在成员列表新增账号或点击刷新。</p>`
      : `<div>
          <label class="field-label">接收成员 *</label>
          ${renderSelectShell({
            name: 'toUserId',
            selected: candidates[0].userId,
            options: candidates.map(m => ({
              value: m.userId,
              label: `${m.displayName || m.username}（${m.username} · ${getCloudRoleLabel(m.role)}）`
            }))
          })}
        </div>
        <div>
          <label class="field-label">输入当前登录密码确认 *</label>
          <input name="password" type="password" required autocomplete="current-password" placeholder="请输入当前密码" class="glass-input w-full text-[13.5px]" />
        </div>`}
    <div class="grid ${candidates.length > 0 ? 'grid-cols-2' : 'grid-cols-1'} gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      ${candidates.length > 0 ? `<button type="submit" class="btn-tap py-2.5 rounded-full text-[13.5px] font-bold text-white" style="background: #DC2626;">确认转移</button>` : ''}
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudDeleteAccountModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const isBrandOwner = isCloudBrandOwner();
  const brandName = (loadCloudConfig().brand && loadCloudConfig().brand.name) || '';
  form.dataset.mode = 'cloud-delete-account';
  delete form.dataset.editId;
  title.textContent = '注销账号';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    ${isBrandOwner ? `
      <div class="variant-editor-card space-y-1.5 text-[12px] leading-relaxed" style="color: #C81E1E;">
        <p class="font-semibold">当前账号为品牌总账号</p>
        <p>如仅想退出品牌管理，请先「转移品牌总账号」。若继续注销并解散品牌，将永久删除品牌、全部门店、业务数据及关联成员账号，且无法恢复。</p>
      </div>
      <input type="hidden" name="deleteMode" value="dissolveBrand" />
      <div>
        <label class="field-label">请输入品牌名称「${escapeHtml(brandName || '当前品牌')}」确认 *</label>
        <input name="confirmBrandName" required placeholder="${escapeHtml(brandName)}" autocomplete="off" class="glass-input w-full text-[13.5px]" />
      </div>
    ` : `
      <div class="variant-editor-card space-y-1 text-[12px] leading-relaxed" style="color: var(--muted);">
        <p class="font-semibold" style="color: var(--ink);">仅注销个人账号</p>
        <p>注销后将删除你的登录凭证与个人偏好/AI 对话记录，门店的配方、库存与效期数据会完整保留。</p>
      </div>
      <input type="hidden" name="deleteMode" value="self" />
    `}
    <div>
      <label class="field-label">输入登录密码确认 *</label>
      <input name="password" type="password" required autocomplete="current-password" placeholder="请输入当前密码" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap py-2.5 rounded-full text-[13.5px] font-bold text-white" style="background: #DC2626;">${isBrandOwner ? '确认解散并注销' : '确认注销'}</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

/* ========== 离线提示轻量条 & 启动全屏登录墙（Launch Login Gate） ========== */

let __cloudOfflineMessage = '';
let __authGateLoginMode = 'password'; // 'password' | 'email' | 'reset'

function getCloudOfflineMessage() {
  return __cloudOfflineMessage;
}

function showCloudOfflineBanner(message) {
  __cloudOfflineMessage = String(message || '云端暂不可用，当前为离线缓存模式');
  if (typeof activeTab !== 'undefined' && activeTab === 'profile' && typeof renderProfile === 'function') {
    renderProfile();
    if (typeof refreshIcons === 'function') refreshIcons();
  }
}

function hideCloudOfflineBanner() {
  __cloudOfflineMessage = '';
  if (typeof activeTab !== 'undefined' && activeTab === 'profile' && typeof renderProfile === 'function') {
    renderProfile();
    if (typeof refreshIcons === 'function') refreshIcons();
  }
}

function ensureAuthGateEl() {
  let el = document.getElementById('auth-gate');
  if (!el) {
    el = document.createElement('div');
    el.id = 'auth-gate';
    el.className = 'auth-gate-backdrop hidden';
    document.body.appendChild(el);
  }
  return el;
}

let __authGateCountdownTimer = null;

function clearAuthGateCountdown() {
  if (__authGateCountdownTimer) {
    clearInterval(__authGateCountdownTimer);
    __authGateCountdownTimer = null;
  }
}

function startEmailSendCountdown(btn, seconds = 60, options = {}) {
  if (!btn) return null;
  const doneText = options.doneText || '发送验证码';
  let remain = seconds;
  btn.disabled = true;
  btn.textContent = `${remain}s 后重发`;
  const timer = setInterval(() => {
    remain -= 1;
    if (!btn.isConnected || remain <= 0) {
      clearInterval(timer);
      if (btn.isConnected) {
        btn.disabled = false;
        btn.textContent = doneText;
      }
      if (typeof options.onDone === 'function') options.onDone();
      return;
    }
    btn.textContent = `${remain}s 后重发`;
    if (typeof options.onTick === 'function') options.onTick(remain);
  }, 1000);
  return timer;
}

function startAuthGateSendCountdown(btn, seconds = 60) {
  clearAuthGateCountdown();
  __authGateCountdownTimer = startEmailSendCountdown(btn, seconds, {
    doneText: '发送验证码',
    onDone: () => { __authGateCountdownTimer = null; }
  });
}

function renderAuthGate() {
  clearAuthGateCountdown();
  const el = ensureAuthGateEl();
  const gateCfg = loadCloudConfig();
  const rememberedUsername = String(gateCfg.lastUsername || '').trim();
  const rememberedEmail = String(gateCfg.lastEmail || '').trim();
  const isReg = __authGateTab === 'register';
  const loginMode = isReg ? 'password' : (__authGateLoginMode || 'password');
  const submitLabel = isReg
    ? '创建门店并登录'
    : (loginMode === 'reset' ? '重置密码' : '登录');

  el.innerHTML = `
    <div class="auth-gate-card">
      <div class="text-center mb-5">
        <div class="auth-gate-brand-icon">
          <i data-lucide="coffee" class="w-7 h-7"></i>
        </div>
        <h1 class="text-[20px] font-bold tracking-tight">Tea Space</h1>
        <p class="text-[12.5px] mt-1" style="color: var(--muted);">门店云同步 · 请登录以管理门店数据</p>
      </div>

      <div class="grid grid-cols-2 gap-1.5 p-1 rounded-full mb-4" style="background: rgba(120,120,128,0.14);">
        <button type="button" data-gate-action="tab" data-tab="login" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${!isReg ? 'glass-pill-btn text-white' : ''}" ${isReg ? 'style="color: var(--muted);"' : ''}>登录</button>
        <button type="button" data-gate-action="tab" data-tab="register" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${isReg ? 'glass-pill-btn text-white' : ''}" ${!isReg ? 'style="color: var(--muted);"' : ''}>创建门店</button>
      </div>

      <div id="auth-gate-error" class="hidden mb-3 px-3 py-2 rounded-2xl text-[12.5px] font-medium" style="color: #C81E1E; background: rgba(239, 68, 68, 0.12);"></div>

      <form id="auth-gate-form" class="space-y-3">
        ${isReg ? `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">门店名称 *</label>
            <input name="storeName" required placeholder="例如：南岸奶茶铺" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">店长昵称 *</label>
            <input name="displayName" required placeholder="例如：店长" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">账号（3-40 位字母、数字或 . _ @ -）*</label>
            <input name="username" required autocomplete="username" autocapitalize="none" placeholder="例如：owner01" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">密码（至少 8 位）*</label>
            <input name="password" type="password" required minlength="8" autocomplete="new-password" placeholder="请输入密码" class="glass-input" />
          </div>
        ` : loginMode === 'password' ? `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">账号（3-40 位字母、数字或 . _ @ -）*</label>
            <input name="username" required value="${escapeHtml(rememberedUsername)}" autocomplete="username" autocapitalize="none" placeholder="例如：owner01" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">密码 *</label>
            <input name="password" type="password" required minlength="6" autocomplete="current-password" placeholder="请输入密码" class="glass-input" />
          </div>
          <div class="flex items-center justify-between text-[12px] px-0.5" style="color: var(--muted);">
            <button type="button" data-gate-action="mode" data-mode="email" class="btn-tap underline">邮箱验证码登录</button>
            <button type="button" data-gate-action="mode" data-mode="reset" class="btn-tap underline">忘记密码？</button>
          </div>
        ` : loginMode === 'email' ? `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">已绑定邮箱 *</label>
            <input name="email" type="email" required value="${escapeHtml(rememberedEmail)}" autocomplete="email" autocapitalize="none" placeholder="例如：name@163.com 或 name@qq.com" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">6 位验证码 *</label>
            <div class="flex gap-2">
              <input name="code" required inputmode="numeric" maxlength="6" placeholder="请输入验证码" class="glass-input flex-1" />
              <button type="button" id="auth-gate-send-code" data-gate-action="send-code" data-purpose="login" class="btn-tap shrink-0 px-3.5 rounded-full text-[12px] font-semibold" style="background: rgba(120,120,128,0.16); color: var(--text);">发送验证码</button>
            </div>
          </div>
          <div class="flex items-center justify-between text-[12px] px-0.5" style="color: var(--muted);">
            <button type="button" data-gate-action="mode" data-mode="password" class="btn-tap underline">返回密码登录</button>
            <button type="button" data-gate-action="mode" data-mode="reset" class="btn-tap underline">忘记密码？</button>
          </div>
        ` : `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">已绑定邮箱 *</label>
            <input name="email" type="email" required value="${escapeHtml(rememberedEmail)}" autocomplete="email" autocapitalize="none" placeholder="例如：name@163.com 或 name@qq.com" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">6 位验证码 *</label>
            <div class="flex gap-2">
              <input name="code" required inputmode="numeric" maxlength="6" placeholder="请输入验证码" class="glass-input flex-1" />
              <button type="button" id="auth-gate-send-code" data-gate-action="send-code" data-purpose="reset" class="btn-tap shrink-0 px-3.5 rounded-full text-[12px] font-semibold" style="background: rgba(120,120,128,0.16); color: var(--text);">发送验证码</button>
            </div>
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">新密码（至少 8 位）*</label>
            <input name="newPassword" type="password" required minlength="8" autocomplete="new-password" placeholder="请输入新密码" class="glass-input" />
          </div>
          <div class="flex items-center justify-between text-[12px] px-0.5" style="color: var(--muted);">
            <button type="button" data-gate-action="mode" data-mode="password" class="btn-tap underline">返回密码登录</button>
            <button type="button" data-gate-action="mode" data-mode="email" class="btn-tap underline">邮箱验证码登录</button>
          </div>
        `}
        <button type="submit" id="auth-gate-submit" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white mt-1">${submitLabel}</button>
      </form>

      <p class="text-[11.5px] text-center leading-relaxed mt-3" style="color: var(--muted);">${loginMode === 'email' ? '需先在「个人 → 账号安全」绑定邮箱后方可使用验证码登录。' : loginMode === 'reset' ? '重置成功后将失效旧会话，请使用新密码重新登录。' : '登录后任意设备使用账号密码即可拉取同一门店数据；店长可创建只读员工账号。'}</p>
    </div>
    <button type="button" data-gate-action="skip" class="auth-gate-skip-btn">先离线查看本地数据</button>
  `;

  el.querySelectorAll('[data-gate-action="tab"]').forEach((btn) => {
    btn.addEventListener('click', () => {
      __authGateRequestSeq += 1;
      __authGateTab = btn.dataset.tab === 'register' ? 'register' : 'login';
      if (__authGateTab === 'login' && !__authGateLoginMode) __authGateLoginMode = 'password';
      renderAuthGate();
    });
  });

  el.querySelectorAll('[data-gate-action="mode"]').forEach((btn) => {
    btn.addEventListener('click', () => {
      __authGateRequestSeq += 1;
      const m = btn.dataset.mode;
      __authGateLoginMode = (m === 'email' || m === 'reset') ? m : 'password';
      renderAuthGate();
    });
  });

  const sendCodeBtn = el.querySelector('[data-gate-action="send-code"]');
  if (sendCodeBtn) {
    sendCodeBtn.addEventListener('click', () => {
      const errBox = el.querySelector('#auth-gate-error');
      const emailInput = el.querySelector('input[name="email"]');
      const email = String(emailInput ? emailInput.value : '').trim();
      const purpose = sendCodeBtn.dataset.purpose || 'login';
      const showErr = (msg) => {
        if (errBox) {
          errBox.textContent = msg;
          errBox.classList.remove('hidden');
        }
      };
      if (!isValidEmailAddress(email)) {
        showErr('请先输入有效的邮箱地址');
        return;
      }
      if (errBox) errBox.classList.add('hidden');
      sendCodeBtn.disabled = true;
      sendCodeBtn.textContent = '发送中…';
      cloudSendEmailCode(email, purpose, CLOUD_DEFAULT_API_URL).then((res) => {
        if (!res.ok) {
          sendCodeBtn.disabled = false;
          sendCodeBtn.textContent = '发送验证码';
          showErr(res.error || '验证码发送失败');
          return;
        }
        startAuthGateSendCountdown(sendCodeBtn, 60);
        if (typeof showToast === 'function') showToast(res.message || '验证码已发送，请查收邮件');
      }).catch(() => {
        sendCodeBtn.disabled = false;
        sendCodeBtn.textContent = '发送验证码';
        showErr('网络请求失败，请稍后重试');
      });
    });
  }

  const skipBtn = el.querySelector('[data-gate-action="skip"]');
  if (skipBtn) {
    skipBtn.addEventListener('click', () => {
      __authGateRequestSeq += 1;
      clearAuthGateCountdown();
      setOfflineGuestMode(true);
      hideAuthGate();
      showCloudOfflineBanner('当前为离线查看模式（未登录云端）');
      if (typeof render === 'function') render();
    });
  }

  const form = el.querySelector('#auth-gate-form');
  if (form) {
    form.addEventListener('submit', (e) => {
      e.preventDefault();
      const seq = ++__authGateRequestSeq;
      const errBox = el.querySelector('#auth-gate-error');
      const submitBtn = el.querySelector('#auth-gate-submit');
      const defaultSubmitLabel = submitBtn ? submitBtn.textContent : '';
      const fd = new FormData(form);
      const showErr = (msg) => {
        if (errBox) {
          errBox.textContent = msg;
          errBox.classList.remove('hidden');
        }
      };
      if (errBox) errBox.classList.add('hidden');
      if (submitBtn) submitBtn.disabled = true;

      if (!isReg && loginMode === 'reset') {
        const email = String(fd.get('email') || '').trim();
        const code = String(fd.get('code') || '').trim();
        const newPassword = String(fd.get('newPassword') || '');
        cloudResetPasswordByEmail({
          apiUrl: CLOUD_DEFAULT_API_URL,
          email,
          code,
          newPassword
        }).then((res) => {
          if (seq !== __authGateRequestSeq) return;
          if (!res.ok) {
            if (submitBtn) {
              submitBtn.disabled = false;
              submitBtn.textContent = defaultSubmitLabel;
            }
            showErr(res.error || '密码重置失败');
            return;
          }
          clearAuthGateCountdown();
          __authGateLoginMode = 'password';
          renderAuthGate();
          if (typeof showToast === 'function') showToast(res.message || '密码已重置，请使用新密码登录');
        }).catch(() => {
          if (seq !== __authGateRequestSeq) return;
          if (submitBtn) {
            submitBtn.disabled = false;
            submitBtn.textContent = defaultSubmitLabel;
          }
          showErr('网络请求失败，请稍后重试');
        });
        return;
      }

      const req = isReg
        ? cloudRegisterOwner({
            apiUrl: CLOUD_DEFAULT_API_URL,
            storeName: String(fd.get('storeName') || '').trim(),
            displayName: String(fd.get('displayName') || '').trim(),
            username: String(fd.get('username') || '').trim(),
            password: String(fd.get('password') || ''),
            deferHideAuthGate: true
          })
        : (loginMode === 'email'
            ? cloudLoginByEmailCode({
                apiUrl: CLOUD_DEFAULT_API_URL,
                email: String(fd.get('email') || '').trim(),
                code: String(fd.get('code') || '').trim(),
                deferHideAuthGate: true
              })
            : cloudLogin({
                apiUrl: CLOUD_DEFAULT_API_URL,
                username: String(fd.get('username') || '').trim(),
                password: String(fd.get('password') || ''),
                deferHideAuthGate: true
              }));

      req.then((res) => {
        if (seq !== __authGateRequestSeq) return;
        if (!res.ok) {
          if (submitBtn) {
            submitBtn.disabled = false;
            submitBtn.textContent = defaultSubmitLabel;
          }
          showErr(res.error || '登录失败，请检查输入或网络');
          return;
        }
        clearAuthGateCountdown();
        if (!isReg) {
          if (submitBtn) submitBtn.textContent = '正在同步门店数据…';
          cloudIncrementalPull().then((pullRes) => {
            if (seq !== __authGateRequestSeq) return;
            if (submitBtn) {
              submitBtn.disabled = false;
              submitBtn.textContent = defaultSubmitLabel;
            }
            applyReadOnlyChrome();
            hideAuthGate();
            if (typeof render === 'function') render();
            if (typeof showToast === 'function') {
              showToast(pullRes.ok && pullRes.hasPayload ? `已登录并同步门店数据（v${pullRes.dataVersion || 0}）` : '登录成功（云端暂无历史数据）');
            }
          }).catch(() => {
            if (seq !== __authGateRequestSeq) return;
            if (submitBtn) {
              submitBtn.disabled = false;
              submitBtn.textContent = defaultSubmitLabel;
            }
            applyReadOnlyChrome();
            hideAuthGate();
            if (typeof render === 'function') render();
            if (typeof showToast === 'function') showToast('登录成功（云端数据拉取稍后可重试）');
          });
        } else {
          if (submitBtn) {
            submitBtn.disabled = false;
            submitBtn.textContent = defaultSubmitLabel;
          }
          applyReadOnlyChrome();
          hideAuthGate();
          if (typeof render === 'function') render();
          if (typeof showToast === 'function') showToast('门店已创建并登录');
        }
      }).catch(() => {
        if (seq !== __authGateRequestSeq) return;
        if (submitBtn) {
          submitBtn.disabled = false;
          submitBtn.textContent = defaultSubmitLabel;
        }
        showErr('网络请求失败，请稍后重试');
      });
    });
  }

  if (typeof refreshIcons === 'function') refreshIcons();
}

function showAuthGate(tab) {
  if (tab === 'login' || tab === 'register') {
    __authGateTab = tab;
  }
  const el = ensureAuthGateEl();
  renderAuthGate();
  el.classList.remove('hidden');
  if (document.body) document.body.classList.add('is-auth-gate-open');
}

function hideAuthGate() {
  const el = document.getElementById('auth-gate');
  if (el) el.classList.add('hidden');
  if (document.body) document.body.classList.remove('is-auth-gate-open');
}

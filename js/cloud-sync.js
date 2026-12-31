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

// 密钥不落第二副本：user.aiConfig.apiKey 只保留在内存（登录回填
// state.settings.ai 走 applySelfUserPayload(res.user) 原对象），
// 持久化到 localStorage 的 config 副本必须剥离。克隆后剥离，绝不改入参，
// 否则 saveCloudConfig({ user: res.user }) 后紧跟的回填会丢 Key。
// 保留 aiConfig 其余字段；原有 Key 时补 hasApiKey 标记（已有则不覆盖）。
function stripCloudUserAiApiKey(user) {
  if (!user || typeof user !== 'object'
    || !user.aiConfig || typeof user.aiConfig !== 'object'
    || !Object.prototype.hasOwnProperty.call(user.aiConfig, 'apiKey')) {
    return { user, stripped: false };
  }
  const aiConfig = { ...user.aiConfig };
  const hadKey = typeof aiConfig.apiKey === 'string' && aiConfig.apiKey.trim() !== '';
  delete aiConfig.apiKey;
  if (hadKey && aiConfig.hasApiKey === undefined) aiConfig.hasApiKey = true;
  return { user: { ...user, aiConfig }, stripped: true };
}

// 分页拉取续拉游标（超过单次页数上限/中途失败时落盘，下次从此处续拉）。
// 与 brandRev/storeRev（最近一次完整同步版本）分离，避免中途 push
// 推进 rev 后把未拉完区间跳过。旧配置无此字段时为 null，兼容导入。
function sanitizePullCursor(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const num = (v) => (Number.isFinite(Number(v)) && Number(v) > 0 ? Number(v) : 0);
  const str = (v) => (typeof v === 'string' ? v : '');
  const cursor = {
    brandRev: num(raw.brandRev),
    brandEntityType: str(raw.brandEntityType),
    brandItemId: str(raw.brandItemId),
    storeRev: num(raw.storeRev),
    storeEntityType: str(raw.storeEntityType),
    storeItemId: str(raw.storeItemId)
  };
  if (!cursor.brandRev && !cursor.brandItemId && !cursor.storeRev && !cursor.storeItemId) return null;
  return cursor;
}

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
    syncMode: 'incremental',
    pullCursor: null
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
      syncMode: String(p.syncMode || 'incremental'),
      pullCursor: sanitizePullCursor(p.pullCursor)
    };
    // 存量清理：旧版本 config 里若残留 user.aiConfig.apiKey，剥离并回写，
    // 其余原始字段原样保留；回写失败也不影响本次返回已剥离的配置。
    const strippedUser = stripCloudUserAiApiKey(parsed.user);
    let effectiveRaw = raw;
    if (strippedUser.stripped) {
      parsed.user = strippedUser.user;
      try {
        p.user = strippedUser.user;
        effectiveRaw = JSON.stringify(p);
        localStorage.setItem(CLOUD_CONFIG_KEY, effectiveRaw);
      } catch (e) {
        effectiveRaw = raw;
      }
    }
    __cloudConfigCache = parsed;
    __cloudConfigCacheRaw = effectiveRaw;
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
  // 持久化副本剥离 apiKey（克隆剥离，不改 patch 入参，内存回填流程不受影响）
  next.user = stripCloudUserAiApiKey(next.user).user;
  next.pullCursor = sanitizePullCursor(next.pullCursor);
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
      syncMode: String(cfg.syncMode || ''),
      pullCursor: sanitizePullCursor(cfg.pullCursor)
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
    syncMode: '',
    pullCursor: null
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
      syncMode: String(p.syncMode || ''),
      pullCursor: sanitizePullCursor(p.pullCursor)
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
    syncMode: '',
    pullCursor: null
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
      syncMode: '',
      pullCursor: null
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


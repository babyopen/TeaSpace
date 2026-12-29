/**
 * cloud-sync.js — Tea Space 腾讯云开发 CloudBase V2 多端账号、角色权限与云同步模块
 * ----------------------------------------------------------------------
 * - owner（店长）：全部读写权限，可创建/管理店员角色账号、推送数据快照
 * - viewer（只读）：仅可拉取查看与搜索门店数据，隐藏/拦截所有写入入口
 */

const CLOUD_DEFAULT_API_URL = 'https://teaspace-prod-d0gb6l2x57ad15e75-1583681022.ap-shanghai.app.tcloudbase.com/api';
const CLOUD_CONFIG_KEY = 'teaspace_cloud_v1';
const CLOUD_ENTITY_MAP = [
  { key: 'recipes', entityType: 'recipe' },
  { key: 'inventory', entityType: 'inventory' },
  { key: 'batches', entityType: 'batch' },
  { key: 'sopDocs', entityType: 'sopDoc' },
  { key: 'stocktakeLogs', entityType: 'stocktakeLog' }
];

let __cloudAutoPushTimer = null;
let __cloudPushInFlight = false;
let __skipCloudAutoPush = false;
let __cloudCachedMembers = [];
let __cloudAuthTab = 'login';

const CLOUD_OFFLINE_GUEST_KEY = 'teaspace_offline_guest';
let __authGateTab = 'login';
let __authGateRequestSeq = 0;

function loadCloudConfig() {
  try {
    const raw = localStorage.getItem(CLOUD_CONFIG_KEY);
    const p = raw ? JSON.parse(raw) : {};
    return {
      apiUrl: CLOUD_DEFAULT_API_URL,
      token: String(p.token || '').trim(),
      user: p.user && typeof p.user === 'object' ? p.user : null,
      store: p.store && typeof p.store === 'object' ? p.store : null,
      lastStoreId: String(p.lastStoreId || '').trim(),
      dataVersion: Number.isFinite(Number(p.dataVersion)) ? Number(p.dataVersion) : 0,
      lastSyncAt: String(p.lastSyncAt || ''),
      autoSync: p.autoSync !== false,
      pendingPush: Boolean(p.pendingPush),
      pendingAt: String(p.pendingAt || ''),
      lastPushError: String(p.lastPushError || ''),
      conflictVersion: Number.isFinite(Number(p.conflictVersion)) ? Number(p.conflictVersion) : 0,
      clientId: String(p.clientId || '').trim(),
      syncRev: Number.isFinite(Number(p.syncRev)) ? Number(p.syncRev) : 0,
      syncMode: String(p.syncMode || '')
    };
  } catch (e) {
    return {
      apiUrl: CLOUD_DEFAULT_API_URL,
      token: '',
      user: null,
      store: null,
      lastStoreId: '',
      dataVersion: 0,
      lastSyncAt: '',
      autoSync: true,
      pendingPush: false,
      pendingAt: '',
      lastPushError: '',
      conflictVersion: 0,
      clientId: '',
      syncRev: 0,
      syncMode: ''
    };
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
    localStorage.setItem(CLOUD_CONFIG_KEY, JSON.stringify(next));
  } catch (e) {}
  return next;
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
    dataVersion: 0,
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
  const prevSid = typeof getActiveStoreId === 'function' ? getActiveStoreId() : 'guest';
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

function isCloudOwner() {
  const cfg = loadCloudConfig();
  return Boolean(cfg.token && cfg.user && cfg.user.role === 'owner');
}

function isCloudReadOnly() {
  const cfg = loadCloudConfig();
  return Boolean(cfg.token && cfg.user && cfg.user.role !== 'owner');
}

function getCloudRoleLabel(role) {
  return role === 'owner' ? '店长' : '只读';
}

function guardCloudWritable(actionDesc) {
  if (!isCloudReadOnly()) return true;
  if (typeof showToast === 'function') {
    showToast(`当前为只读账号，无权${actionDesc || '修改门店数据'}`);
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
      return { ok: false, status: resp.status, code: json.code || '', currentVersion: json.currentVersion, error: json.error || `请求失败（HTTP ${resp.status}）` };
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

async function cloudRegisterOwner({ apiUrl, storeName, username, password, displayName, deferHideAuthGate = false }) {
  const res = await cloudCall('registerOwner', { storeName, username, password, displayName }, { apiUrl, token: '' });
  if (res.ok) {
    const newStoreId = String((res.store && res.store.storeId) || '').trim();
    switchToStoreSandbox(newStoreId, true);
    setOfflineGuestMode(false);
    hideCloudOfflineBanner();
    saveCloudConfig({
      apiUrl: CLOUD_DEFAULT_API_URL,
      token: res.token,
      user: res.user,
      store: res.store,
      lastStoreId: newStoreId,
      dataVersion: 0,
      syncRev: 0,
      lastSyncAt: '',
      pendingPush: false,
      pendingAt: '',
      lastPushError: '',
      conflictVersion: 0
    });
    state.account.storeName = (res.store && res.store.name) || storeName || '';
    state.account.userName = (res.user && res.user.displayName) || displayName || '店长';
    state.account.role = '店长';
    state.account.phone = '';
    state.account.avatar = '';
    state.account.loggedIn = true;
    __skipCloudAutoPush = true;
    saveState(newStoreId);
    __skipCloudAutoPush = false;
    if (!deferHideAuthGate) hideAuthGate();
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
  switchToStoreSandbox(newStoreId, false);
  setOfflineGuestMode(false);
  hideCloudOfflineBanner();
  const meta = restoreCloudMeta(newStoreId);
  saveCloudConfig({
    ...meta,
    apiUrl: CLOUD_DEFAULT_API_URL,
    token: res.token,
    user: res.user,
    store: res.store,
    lastStoreId: newStoreId,
    dataVersion: Math.max(meta.dataVersion || 0, Number((res.store && res.store.dataVersion) || 0))
  });
  state.account.storeName = (res.store && res.store.name) || state.account.storeName;
  state.account.userName = (res.user && res.user.displayName) || (res.user && res.user.username) || state.account.userName;
  state.account.role = getCloudRoleLabel(res.user && res.user.role);
  state.account.loggedIn = true;
  applySelfUserPayload(res.user);
  __skipCloudAutoPush = true;
  saveState(newStoreId);
  __skipCloudAutoPush = false;
  cloudPullUserAiMessages().catch(() => {});
  if (!deferHideAuthGate) hideAuthGate();
}

async function cloudLogin({ apiUrl, username, password, deferHideAuthGate = false }) {
  const res = await cloudCall('login', { username, password }, { apiUrl, token: '' });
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
    saveCloudConfig({
      user: res.user,
      store: res.store,
      lastStoreId: newStoreId || cfg.lastStoreId || '',
      dataVersion: Number((res.store && res.store.dataVersion) || cfg.dataVersion || 0)
    });
    applySelfUserPayload(res.user);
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
  const res = await cloudCall('loginByEmailCode', { email, code }, { apiUrl, token: '' });
  if (res.ok) {
    applyCloudAuthSession(res, deferHideAuthGate);
  }
  return res;
}

async function cloudListMembers() {
  const res = await cloudCall('listMembers');
  if (res.ok) __cloudCachedMembers = Array.isArray(res.members) ? res.members : [];
  return res;
}

async function cloudCreateMember({ username, password, displayName, role }) {
  return cloudCall('createMember', { username, password, displayName, role });
}

async function cloudUpdateMember(patch) {
  return cloudCall('updateMember', patch);
}

async function cloudUpdateStoreName(name) {
  const res = await cloudCall('updateStoreName', { name });
  if (res.ok && res.store) {
    saveCloudConfig({ store: res.store });
    state.account.storeName = res.store.name;
    __skipCloudAutoPush = true;
    saveState();
    __skipCloudAutoPush = false;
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
    stocktakeLogs: Array.isArray(clone.stocktakeLogs) ? clone.stocktakeLogs : [],
    settings: {
      expiryWarningMinutes: settings.expiryWarningMinutes,
      expiryWarningDays: settings.expiryWarningDays,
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

async function cloudPullData(opts = {}) {
  const res = await cloudCall('pullData');
  if (!res.ok) return res;
  const cfg = loadCloudConfig();
  const nextVer = Number(res.dataVersion || 0);
  const updatedStore = {
    ...(cfg.store || {}),
    storeId: res.storeId || (cfg.store && cfg.store.storeId) || '',
    name: res.storeName || (cfg.store && cfg.store.name) || '未命名门店',
    dataVersion: nextVer
  };
  saveCloudConfig({
    store: updatedStore,
    dataVersion: nextVer,
    lastSyncAt: formatCloudTime(res.updatedAt || new Date().toISOString())
  });
  if (res.payload && !opts.skipApply) {
    applyCloudSyncPayload(res.payload);
    saveCloudConfig({
      pendingPush: false,
      pendingAt: '',
      lastPushError: '',
      conflictVersion: 0
    });
  }
  return { ...res, hasPayload: Boolean(res.payload) };
}

async function cloudPushData(opts = {}) {
  const cfg = loadCloudConfig();
  if (!isCloudOwner()) {
    return { ok: false, error: '当前为只读账号，仅店长可推送云端数据' };
  }
  if (__cloudPushInFlight) {
    return { ok: false, error: '正在同步中，请稍候' };
  }
  __cloudPushInFlight = true;
  try {
    const body = { payload: buildCloudSyncPayload() };
    if (!opts.force && Number.isFinite(cfg.dataVersion)) {
      body.expectedVersion = cfg.dataVersion;
    }
    const res = await cloudCall('pushData', body);
    if (res.ok) {
      const nextVer = Number(res.dataVersion || (cfg.dataVersion + 1));
      saveCloudConfig({
        dataVersion: nextVer,
        lastSyncAt: formatCloudTime(res.updatedAt || new Date().toISOString()),
        store: { ...(cfg.store || {}), dataVersion: nextVer },
        pendingPush: false,
        pendingAt: '',
        lastPushError: '',
        conflictVersion: 0
      });
      hideCloudOfflineBanner();
    } else if (res.code === 'VERSION_CONFLICT') {
      saveCloudConfig({
        pendingPush: true,
        pendingAt: cfg.pendingAt || new Date().toISOString(),
        lastPushError: res.error || '云端已有更新版本',
        conflictVersion: Number(res.currentVersion || 0)
      });
    } else if (res.status !== 401 && res.status !== 403) {
      saveCloudConfig({
        pendingPush: true,
        pendingAt: cfg.pendingAt || new Date().toISOString(),
        lastPushError: res.error || '网络异常，待稍后自动同步'
      });
      showCloudOfflineBanner('云端暂不可用，本地改动已暂存待同步');
    }
    return res;
  } finally {
    __cloudPushInFlight = false;
  }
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

function saveCloudBaseline(payload, itemRevs, storeId) {
  try {
    localStorage.setItem(getCloudBaselineKey(storeId), JSON.stringify({
      payload: payload || null,
      itemRevs: itemRevs && typeof itemRevs === 'object' ? itemRevs : {}
    }));
  } catch (e) {}
}

function isUnknownCloudActionError(res) {
  return Boolean(res && !res.ok && /未知的 action/i.test(String(res.error || '')));
}

const SYNCED_SETTING_KEYS = [
  'expiryWarningMinutes',
  'expiryWarningDays',
  'recipeCategories',
  'inventoryCategories',
  'prepCategories',
  'ingredientSnippets',
  'stepSnippets',
  'printer'
];

function stableStringify(val) {
  if (val === null || val === undefined || typeof val !== 'object') {
    return JSON.stringify(val);
  }
  if (Array.isArray(val)) {
    return '[' + val.map((item) => stableStringify(item)).join(',') + ']';
  }
  const keys = Object.keys(val).sort();
  return '{' + keys
    .filter((k) => val[k] !== undefined)
    .map((k) => `${JSON.stringify(k)}:${stableStringify(val[k])}`)
    .join(',') + '}';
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

function computeCloudSyncChanges(baselinePayload, currentPayload, itemRevs) {
  const changes = [];
  const base = baselinePayload && typeof baselinePayload === 'object' ? baselinePayload : {};
  const revs = itemRevs && typeof itemRevs === 'object' ? itemRevs : {};

  for (const cfg of CLOUD_ENTITY_MAP) {
    const prevArr = Array.isArray(base[cfg.key]) ? base[cfg.key] : [];
    const curArr = Array.isArray(currentPayload[cfg.key]) ? currentPayload[cfg.key] : [];
    const prevMap = new Map();
    const curMap = new Map();
    prevArr.forEach((it) => { if (it && it.id) prevMap.set(String(it.id), it); });
    curArr.forEach((it) => { if (it && it.id) curMap.set(String(it.id), it); });

    curMap.forEach((item, itemId) => {
      const prevItem = prevMap.get(itemId);
      if (!prevItem || stableStringify(prevItem) !== stableStringify(item)) {
        const revKey = `${cfg.entityType}:${itemId}`;
        changes.push({
          entityType: cfg.entityType,
          itemId,
          data: item,
          deleted: false,
          baseRev: Number.isFinite(Number(revs[revKey])) ? Number(revs[revKey]) : undefined
        });
      }
    });

    prevMap.forEach((_, itemId) => {
      if (!curMap.has(itemId)) {
        const revKey = `${cfg.entityType}:${itemId}`;
        changes.push({
          entityType: cfg.entityType,
          itemId,
          data: null,
          deleted: true,
          baseRev: Number.isFinite(Number(revs[revKey])) ? Number(revs[revKey]) : undefined
        });
      }
    });
  }

  const prevSettings = base.settings && typeof base.settings === 'object' ? sanitizeSyncedSettings(base.settings) : null;
  const curSettings = currentPayload.settings && typeof currentPayload.settings === 'object' ? sanitizeSyncedSettings(currentPayload.settings) : null;
  if (curSettings && (!prevSettings || stableStringify(prevSettings) !== stableStringify(curSettings))) {
    const revKey = 'settings:store_settings';
    changes.push({
      entityType: 'settings',
      itemId: 'store_settings',
      data: curSettings,
      deleted: false,
      baseRev: Number.isFinite(Number(revs[revKey])) ? Number(revs[revKey]) : undefined
    });
  }

  return changes;
}

const CLOUD_SYNC_BATCH_SIZE = 500;

function createEmptyCloudBaselinePayload() {
  const empty = {};
  CLOUD_ENTITY_MAP.forEach((m) => { empty[m.key] = []; });
  empty.settings = {};
  return empty;
}

function applyItemToCloudBaseline(baselinePayload, entityType, itemId, deleted, data) {
  if (!baselinePayload || typeof baselinePayload !== 'object') return;
  if (entityType === 'settings') {
    if (!deleted && data && typeof data === 'object') {
      baselinePayload.settings = {
        ...(baselinePayload.settings && typeof baselinePayload.settings === 'object' ? sanitizeSyncedSettings(baselinePayload.settings) : {}),
        ...sanitizeSyncedSettings(data)
      };
    }
    return;
  }
  const map = CLOUD_ENTITY_MAP.find((m) => m.entityType === entityType);
  if (!map) return;
  if (!Array.isArray(baselinePayload[map.key])) baselinePayload[map.key] = [];
  const arr = baselinePayload[map.key];
  const idx = arr.findIndex((x) => x && String(x.id) === itemId);
  if (deleted) {
    if (idx !== -1) arr.splice(idx, 1);
  } else if (data && typeof data === 'object') {
    if (idx !== -1) arr[idx] = data;
    else arr.unshift(data);
  }
}

function applyCloudIncrementalItems(items, itemRevs, baselinePayload, dirtyKeys) {
  if (!Array.isArray(items) || items.length === 0) {
    return { changed: false, itemRevs, baselinePayload, skippedDirtyCount: 0 };
  }
  const nextRevs = { ...(itemRevs || {}) };
  const nextBaseline = baselinePayload && typeof baselinePayload === 'object'
    ? JSON.parse(JSON.stringify(baselinePayload))
    : createEmptyCloudBaselinePayload();
  const dirty = dirtyKeys instanceof Set ? dirtyKeys : new Set();
  let changed = false;
  let skippedDirtyCount = 0;

  const typeToKey = {};
  CLOUD_ENTITY_MAP.forEach((m) => { typeToKey[m.entityType] = m.key; });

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
      skippedDirtyCount += 1;
      continue;
    }

    nextRevs[revKey] = Number(row.rev || 0);
    applyItemToCloudBaseline(nextBaseline, entityType, itemId, Boolean(row.deleted), row.data);

    if (entityType === 'settings' && !row.deleted && row.data && typeof row.data === 'object') {
      draft.settings = {
        ...(draft.settings || {}),
        ...row.data,
        printer: mergeSyncedPrinterSettings(localPrinter, row.data.printer),
        ai: localAi,
        themeMode: localThemeMode,
        accentColor: localAccent,
        customBg: localBg,
        customBgCleared: localBgCleared
      };
      changed = true;
      continue;
    }

    const key = typeToKey[entityType];
    if (!key) continue;
    if (!Array.isArray(draft[key])) draft[key] = [];
    const idx = draft[key].findIndex((x) => x && String(x.id) === itemId);
    if (row.deleted) {
      if (idx !== -1) {
        draft[key].splice(idx, 1);
        changed = true;
      }
    } else if (row.data && typeof row.data === 'object') {
      if (idx !== -1) {
        draft[key][idx] = row.data;
      } else {
        draft[key].unshift(row.data);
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
  return { changed, itemRevs: nextRevs, baselinePayload: nextBaseline, skippedDirtyCount };
}

async function cloudIncrementalPull(opts = {}) {
  const preferRemote = Boolean(opts && opts.preferRemote);
  const cfg = loadCloudConfig();
  let sinceRev = preferRemote ? 0 : Number(cfg.syncRev || 0);
  let sinceEntityType = '';
  let sinceItemId = '';
  let hasMore = true;
  let totalItems = 0;
  let totalSkippedDirty = 0;
  let currentRev = sinceRev;
  let storeName = cfg.store && cfg.store.name ? cfg.store.name : '';
  const baseline = loadCloudBaseline();
  let itemRevs = preferRemote ? {} : { ...(baseline.itemRevs || {}) };
  let nextBaseline = (!preferRemote && baseline.payload && typeof baseline.payload === 'object')
    ? JSON.parse(JSON.stringify(baseline.payload))
    : createEmptyCloudBaselinePayload();
  const dirtyKeys = new Set();
  if (!preferRemote && isCloudOwner() && cfg.pendingPush) {
    const localChanges = computeCloudSyncChanges(baseline.payload, buildCloudSyncPayload(), baseline.itemRevs);
    localChanges.forEach((ch) => {
      if (ch && ch.entityType && ch.itemId) {
        dirtyKeys.add(`${ch.entityType}:${ch.itemId}`);
      }
    });
  }
  let guardPages = 0;

  while (hasMore && guardPages < 20) {
    guardPages += 1;
    const reqBody = { sinceRev, limit: CLOUD_SYNC_BATCH_SIZE };
    if (sinceItemId) {
      reqBody.sinceEntityType = sinceEntityType;
      reqBody.sinceItemId = sinceItemId;
    }
    const res = await cloudCall('syncPull', reqBody);
    if (!res.ok) {
      if (isUnknownCloudActionError(res)) {
        // 云端尚未升级 v2.1.0，自动回退为快照拉取
        saveCloudConfig({ syncMode: 'snapshot' });
        return cloudPullData();
      }
      return res;
    }
    const items = Array.isArray(res.items) ? res.items : [];
    totalItems += items.length;
    if (res.storeName) storeName = res.storeName;
    if (items.length > 0) {
      const applied = applyCloudIncrementalItems(items, itemRevs, nextBaseline, dirtyKeys);
      itemRevs = applied.itemRevs;
      nextBaseline = applied.baselinePayload;
      totalSkippedDirty += applied.skippedDirtyCount;
    }
    currentRev = Math.max(currentRev, Number(res.currentRev || 0));
    const nextSince = Number(res.nextSinceRev || sinceRev);
    const nextEntityType = String(res.nextSinceEntityType || sinceEntityType);
    const nextItemId = String(res.nextSinceItemId || sinceItemId);
    const cursorAdvanced = nextSince > sinceRev || (nextSince === sinceRev && nextItemId && (nextItemId !== sinceItemId || nextEntityType !== sinceEntityType));
    hasMore = Boolean(res.hasMore) && cursorAdvanced;
    sinceRev = nextSince;
    sinceEntityType = nextEntityType;
    sinceItemId = nextItemId;
  }

  if (hasMore) {
    return {
      ok: false,
      mode: 'incremental',
      truncated: true,
      dataVersion: currentRev,
      error: `云端数据量较大，本次拉取未完成（已同步至 v${currentRev}），请再次拉取`
    };
  }
  if (preferRemote) {
    applyCloudSyncPayload(nextBaseline);
  }
  saveCloudBaseline(nextBaseline, itemRevs);
  const keepPending = dirtyKeys.size > 0;
  saveCloudConfig({
    syncMode: 'incremental',
    syncRev: currentRev,
    dataVersion: currentRev,
    store: { ...(cfg.store || {}), name: storeName || (cfg.store && cfg.store.name) || '未命名门店', dataVersion: currentRev },
    lastSyncAt: formatCloudTime(new Date().toISOString()),
    pendingPush: keepPending,
    ...(keepPending ? {} : {
      pendingAt: '',
      lastPushError: '',
      conflictVersion: 0
    })
  });
  if (!keepPending) hideCloudOfflineBanner();
  return {
    ok: true,
    mode: 'incremental',
    dataVersion: currentRev,
    hasPayload: totalItems > 0 || currentRev > 0,
    count: totalItems,
    skippedDirtyCount: totalSkippedDirty
  };
}

async function cloudIncrementalPush(opts = {}) {
  const force = Boolean(opts && opts.force);
  if (!isCloudOwner()) {
    return { ok: false, error: '当前为只读账号，仅店长可推送云端数据' };
  }
  if (__cloudPushInFlight) {
    return { ok: false, error: '正在同步中，请稍候' };
  }
  __cloudPushInFlight = true;
  try {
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

    if (changes.length === 0) {
      saveCloudConfig({ pendingPush: false, pendingAt: '', lastPushError: '', conflictVersion: 0 });
      hideCloudOfflineBanner();
      return { ok: true, mode: 'incremental', dataVersion: Number(cfg.syncRev || cfg.dataVersion || 0), appliedCount: 0, conflicts: [] };
    }

    const clientId = getCloudClientId();
    const nextRevs = { ...(baseline.itemRevs || {}) };
    const nextBaseline = baseline.payload && typeof baseline.payload === 'object'
      ? JSON.parse(JSON.stringify(baseline.payload))
      : createEmptyCloudBaselinePayload();
    let currentRev = Number(cfg.syncRev || 0);
    let totalApplied = 0;
    const allConflicts = [];
    let lastUpdatedAt = new Date().toISOString();

    for (let offset = 0; offset < changes.length; offset += CLOUD_SYNC_BATCH_SIZE) {
      const batch = changes.slice(offset, offset + CLOUD_SYNC_BATCH_SIZE);
      const batchByKey = new Map();
      batch.forEach((ch) => {
        if (ch && ch.entityType && ch.itemId) {
          batchByKey.set(`${ch.entityType}:${ch.itemId}`, ch);
        }
      });

      const res = await cloudCall('syncPush', {
        clientId,
        changes: batch
      });
      if (!res.ok) {
        if (offset === 0 && isUnknownCloudActionError(res)) {
          saveCloudConfig({ syncMode: 'snapshot' });
          __cloudPushInFlight = false;
          return cloudPushData();
        }
        if (totalApplied > 0) {
          saveCloudBaseline(nextBaseline, nextRevs);
        }
        if (res.status !== 401 && res.status !== 403) {
          saveCloudConfig({
            syncMode: 'incremental',
            syncRev: currentRev,
            dataVersion: currentRev,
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

      const conflicts = Array.isArray(res.conflicts) ? res.conflicts : [];
      totalApplied += appliedList.length;
      allConflicts.push(...conflicts);
      currentRev = Math.max(currentRev, Number(res.currentRev || 0));
      if (res.updatedAt) lastUpdatedAt = res.updatedAt;
      saveCloudBaseline(nextBaseline, nextRevs);
    }

    saveCloudConfig({
      syncMode: 'incremental',
      syncRev: currentRev,
      dataVersion: currentRev,
      store: { ...(cfg.store || {}), dataVersion: currentRev },
      lastSyncAt: formatCloudTime(lastUpdatedAt),
      pendingPush: allConflicts.length > 0,
      pendingAt: allConflicts.length > 0 ? (cfg.pendingAt || new Date().toISOString()) : '',
      lastPushError: allConflicts.length > 0 ? `${allConflicts.length} 条记录存在并发冲突` : '',
      conflictVersion: allConflicts.length > 0 ? currentRev : 0
    });
    if (allConflicts.length === 0) hideCloudOfflineBanner();
    return {
      ok: true,
      mode: 'incremental',
      dataVersion: currentRev,
      appliedCount: totalApplied,
      conflicts: allConflicts
    };
  } finally {
    __cloudPushInFlight = false;
  }
}

function scheduleCloudAutoPush() {
  if (__skipCloudAutoPush) return;
  const cfg = loadCloudConfig();
  if (!isCloudOwner()) return;
  // 店长本地改动立即标记为待同步（Outbox），避免离线修改后被启动拉取覆盖
  saveCloudConfig({
    pendingPush: true,
    pendingAt: new Date().toISOString()
  });
  if (!cfg.autoSync) return;
  if (__cloudAutoPushTimer !== null) clearTimeout(__cloudAutoPushTimer);
  __cloudAutoPushTimer = setTimeout(() => {
    __cloudAutoPushTimer = null;
    cloudIncrementalPush().then((res) => {
      if (res && res.ok && Array.isArray(res.conflicts) && res.conflicts.length > 0) {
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
  if (!isCloudSignedIn() || !isCloudOwner() || !hasPendingCloudPush()) {
    return { ok: true, skipped: true };
  }
  if (Number(cfg.conflictVersion || 0) > 0 || Number(cfg.syncRev || 0) === 0) {
    return { ok: true, skipped: true, reason: 'awaiting_pull_or_resolution' };
  }
  const res = await cloudIncrementalPush();
  if (res.ok) {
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
    if (isCloudOwner() && hasPendingCloudPush() && !(Number(cfg.conflictVersion || 0) > 0) && Number(cfg.syncRev || 0) > 0) {
      flushPendingCloudPush({ silent: false }).catch(() => {});
    }
  };
  window.addEventListener('online', onRecover);
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') onRecover();
  });
}

function renderCloudMembersHtml(members, currentUserId) {
  if (!Array.isArray(members) || members.length === 0) {
    return `<p class="text-[12px] text-center py-2" style="color: var(--muted);">暂无成员数据，点击上方「刷新」读取</p>`;
  }
  return members.map((m) => {
    const isSelf = m.userId === currentUserId;
    const active = m.active !== false;
    const roleLabel = getCloudRoleLabel(m.role);
    return `
      <div class="flex items-center justify-between gap-2 py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
        <div class="min-w-0 flex-1">
          <div class="flex items-center gap-1.5 flex-wrap">
            <p class="text-[13px] font-semibold truncate">${escapeHtml(m.displayName || m.username)}${isSelf ? '（我）' : ''}</p>
            <span class="glass-chip px-2 py-0.5 rounded-full text-[10.5px] font-semibold ${m.role === 'owner' ? 'num-ok' : ''}" ${m.role === 'owner' ? '' : 'style="color: var(--muted);"'}>${roleLabel}</span>
            ${active ? '' : `<span class="status-badge status-danger text-[10px] px-1.5 py-0.5 font-semibold">已停用</span>`}
          </div>
          <p class="text-[11px] truncate mt-0.5" style="color: var(--muted);">账号：${escapeHtml(m.username)}</p>
        </div>
        <div class="flex items-center gap-1.5 shrink-0">
          ${!isSelf ? `
            <button type="button" data-action="cloud-toggle-member-role" data-user-id="${escapeHtml(m.userId)}" data-next-role="${m.role === 'owner' ? 'viewer' : 'owner'}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--accent-deep);">${m.role === 'owner' ? '设为只读' : '设为店长'}</button>
            <button type="button" data-action="cloud-toggle-member-active" data-user-id="${escapeHtml(m.userId)}" data-next-active="${active ? '0' : '1'}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold ${active ? 'num-danger' : 'num-ok'}">${active ? '停用' : '启用'}</button>
          ` : ''}
          <button type="button" data-action="cloud-reset-member-pwd" data-user-id="${escapeHtml(m.userId)}" data-username="${escapeHtml(m.username)}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--muted);">改密</button>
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

  const owner = isCloudOwner();
  const user = cfg.user || {};
  const store = cfg.store || {};
  form.dataset.mode = 'cloud-settings';
  delete form.dataset.editId;
  title.textContent = '门店云同步';

  form.innerHTML = `
    <div class="variant-editor-card space-y-2">
      <div class="flex items-start justify-between gap-2">
        <div class="min-w-0">
          <div class="flex items-center gap-2 flex-wrap">
            <h3 class="text-[16px] font-bold truncate">${escapeHtml(store.name || '未命名门店')}</h3>
            <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold ${owner ? 'num-ok' : ''}" ${owner ? '' : 'style="color: var(--muted);"'}>${getCloudRoleLabel(user.role)}</span>
          </div>
          <p class="text-[12px] mt-0.5" style="color: var(--muted);">账号：${escapeHtml(user.displayName || user.username)}（${escapeHtml(user.username || '')}）</p>
        </div>
        <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold shrink-0" style="color: var(--accent-deep);">${cfg.syncMode === 'incremental' ? '增量 ' : ''}v${Number(cfg.dataVersion || 0)}</span>
      </div>
      ${cfg.lastSyncAt ? `<p class="text-[11.5px]" style="color: var(--muted);">最近同步：${escapeHtml(cfg.lastSyncAt)}</p>` : ''}
      ${owner && cfg.pendingPush && cfg.conflictVersion > 0 ? `<div class="space-y-2 pt-1"><p class="text-[11.5px] font-semibold" style="color: #C81E1E;">检测到版本冲突（云端 v${Number(cfg.conflictVersion)}）：请选择保留哪一端的数据。</p><div class="grid grid-cols-2 gap-2"><button type="button" data-action="cloud-resolve-remote" class="btn-tap glass-chip py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--accent-deep);">采用云端数据</button><button type="button" data-action="cloud-resolve-local" class="btn-tap py-1.5 rounded-full text-[12px] font-semibold text-white" style="background: #DC2626;">强制覆盖云端</button></div></div>` : ''}
      ${owner && cfg.pendingPush && !(cfg.conflictVersion > 0) ? `<p class="text-[11.5px] font-semibold" style="color: #B45309;">有本地改动尚未同步到云端${cfg.lastPushError ? `（${escapeHtml(cfg.lastPushError)}）` : ''}。</p>` : ''}
      ${!owner ? `<p class="text-[11.5px] font-semibold" style="color: #B45309;">当前账号为只读权限：可查看与拉取最新门店数据，无法修改或推送。</p>` : ''}
    </div>

    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>

    <div class="grid ${owner ? 'grid-cols-2' : 'grid-cols-1'} gap-2.5">
      <button type="button" data-action="cloud-pull" class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1.5" style="color: var(--accent-deep);">
        <i data-lucide="cloud-download" class="w-4 h-4"></i> 拉取最新数据
      </button>
      ${owner ? `
        <button type="button" data-action="cloud-push" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13px] font-semibold text-white inline-flex items-center justify-center gap-1.5">
          <i data-lucide="cloud-upload" class="w-4 h-4"></i> ${cfg.pendingPush ? '立即补传' : '推送当前数据'}
        </button>
      ` : ''}
    </div>

    ${owner ? `
      <div class="flex items-center justify-between px-3.5 py-2.5 rounded-2xl" style="background: rgba(120, 120, 128, 0.12);">
        <div>
          <p class="text-[13.5px] font-semibold">自动同步到云端</p>
          <p class="text-[11px]" style="color: var(--muted);">店长修改数据后自动推送</p>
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

function openCloudCreateMemberModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-create-member';
  delete form.dataset.editId;
  title.textContent = '新增门店账号';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <div>
      <label class="field-label">显示昵称 *</label>
      <input name="displayName" required placeholder="例如：小茶（早班）" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">登录账号 *</label>
      <input name="username" required autocapitalize="none" placeholder="3-40 位字母、数字或 . _ @ -" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">初始密码（至少 6 位）*</label>
      <input name="password" type="password" required minlength="6" placeholder="请输入初始密码" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">账号权限</label>
      ${renderSelectShell({
        name: 'role',
        selected: 'viewer',
        options: [
          { value: 'viewer', label: '只读（查看配方 / 仓库 / 效期 / 备料）' },
          { value: 'owner', label: '店长（全部读写 + 成员管理）' }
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
      <label class="field-label">新密码（至少 6 位）*</label>
      <input name="newPassword" type="password" required minlength="6" autocomplete="new-password" class="glass-input w-full text-[13.5px]" />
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
  const isReg = __authGateTab === 'register';
  const loginMode = isReg ? 'password' : (__authGateLoginMode || 'password');
  const submitLabel = isReg
    ? '创建门店并登录'
    : (loginMode === 'reset' ? '重置密码' : '登录并同步门店数据');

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
        <button type="button" data-gate-action="tab" data-tab="login" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${!isReg ? 'glass-pill-btn text-white' : ''}" ${isReg ? 'style="color: var(--muted);"' : ''}>账号登录</button>
        <button type="button" data-gate-action="tab" data-tab="register" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${isReg ? 'glass-pill-btn text-white' : ''}" ${!isReg ? 'style="color: var(--muted);"' : ''}>创建门店（店长）</button>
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
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">密码（至少 6 位）*</label>
            <input name="password" type="password" required minlength="6" autocomplete="new-password" placeholder="请输入密码" class="glass-input" />
          </div>
        ` : loginMode === 'password' ? `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">账号（3-40 位字母、数字或 . _ @ -）*</label>
            <input name="username" required autocomplete="username" autocapitalize="none" placeholder="例如：owner01" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">密码（至少 6 位）*</label>
            <input name="password" type="password" required minlength="6" autocomplete="current-password" placeholder="请输入密码" class="glass-input" />
          </div>
          <div class="flex items-center justify-between text-[12px] px-0.5" style="color: var(--muted);">
            <button type="button" data-gate-action="mode" data-mode="email" class="btn-tap underline">邮箱验证码登录</button>
            <button type="button" data-gate-action="mode" data-mode="reset" class="btn-tap underline">忘记密码？</button>
          </div>
        ` : loginMode === 'email' ? `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">已绑定邮箱 *</label>
            <input name="email" type="email" required autocomplete="email" autocapitalize="none" placeholder="例如：name@163.com 或 name@qq.com" class="glass-input" />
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
            <input name="email" type="email" required autocomplete="email" autocapitalize="none" placeholder="例如：name@163.com 或 name@qq.com" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">6 位验证码 *</label>
            <div class="flex gap-2">
              <input name="code" required inputmode="numeric" maxlength="6" placeholder="请输入验证码" class="glass-input flex-1" />
              <button type="button" id="auth-gate-send-code" data-gate-action="send-code" data-purpose="reset" class="btn-tap shrink-0 px-3.5 rounded-full text-[12px] font-semibold" style="background: rgba(120,120,128,0.16); color: var(--text);">发送验证码</button>
            </div>
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">新密码（至少 6 位）*</label>
            <input name="newPassword" type="password" required minlength="6" autocomplete="new-password" placeholder="请输入新密码" class="glass-input" />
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
    <button type="button" data-gate-action="skip" class="auth-gate-skip-btn">暂不登录，离线查看本地数据</button>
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

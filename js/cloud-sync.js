/**
 * cloud-sync.js — Tea Space 腾讯云开发 CloudBase V2 多端账号、角色权限与云同步模块
 * ----------------------------------------------------------------------
 * - owner（店长）：全部读写权限，可创建/管理店员角色账号、推送数据快照
 * - viewer（只读）：仅可拉取查看与搜索门店数据，隐藏/拦截所有写入入口
 */

const CLOUD_DEFAULT_API_URL = 'https://teaspace-prod-d0gb6l2x57ad15e75-1583681022.ap-shanghai.app.tcloudbase.com/api';
const CLOUD_CONFIG_KEY = 'teaspace_cloud_v1';

let __cloudAutoPushTimer = null;
let __cloudPushInFlight = false;
let __skipCloudAutoPush = false;
let __cloudCachedMembers = [];
let __cloudAuthTab = 'login';

function loadCloudConfig() {
  try {
    const raw = localStorage.getItem(CLOUD_CONFIG_KEY);
    const p = raw ? JSON.parse(raw) : {};
    return {
      apiUrl: String(p.apiUrl || CLOUD_DEFAULT_API_URL).trim() || CLOUD_DEFAULT_API_URL,
      token: String(p.token || '').trim(),
      user: p.user && typeof p.user === 'object' ? p.user : null,
      store: p.store && typeof p.store === 'object' ? p.store : null,
      dataVersion: Number.isFinite(Number(p.dataVersion)) ? Number(p.dataVersion) : 0,
      lastSyncAt: String(p.lastSyncAt || ''),
      autoSync: p.autoSync !== false
    };
  } catch (e) {
    return {
      apiUrl: CLOUD_DEFAULT_API_URL,
      token: '',
      user: null,
      store: null,
      dataVersion: 0,
      lastSyncAt: '',
      autoSync: true
    };
  }
}

function saveCloudConfig(patch) {
  const prev = loadCloudConfig();
  const next = {
    ...prev,
    ...(patch || {})
  };
  next.apiUrl = String(next.apiUrl || CLOUD_DEFAULT_API_URL).trim() || CLOUD_DEFAULT_API_URL;
  try {
    localStorage.setItem(CLOUD_CONFIG_KEY, JSON.stringify(next));
  } catch (e) {}
  return next;
}

function clearCloudSession() {
  const prev = loadCloudConfig();
  __cloudCachedMembers = [];
  if (__cloudAutoPushTimer !== null) {
    clearTimeout(__cloudAutoPushTimer);
    __cloudAutoPushTimer = null;
  }
  return saveCloudConfig({
    apiUrl: prev.apiUrl || CLOUD_DEFAULT_API_URL,
    token: '',
    user: null,
    store: null,
    dataVersion: 0,
    lastSyncAt: ''
  });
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
  try {
    const resp = await fetch(url, {
      method: 'POST',
      headers,
      body: JSON.stringify({ action, ...(body || {}) })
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
    return { ok: false, error: `网络请求失败：${(err && err.message) || err}` };
  }
}

async function cloudRegisterOwner({ apiUrl, storeName, username, password, displayName }) {
  const res = await cloudCall('registerOwner', { storeName, username, password, displayName }, { apiUrl, token: '' });
  if (res.ok) {
    saveCloudConfig({
      apiUrl: apiUrl || loadCloudConfig().apiUrl,
      token: res.token,
      user: res.user,
      store: res.store,
      dataVersion: Number((res.store && res.store.dataVersion) || 0),
      lastSyncAt: formatCloudTime(new Date().toISOString())
    });
    if (res.store && res.store.name) {
      state.account.storeName = res.store.name;
      state.account.userName = (res.user && res.user.displayName) || state.account.userName;
      state.account.role = '店长';
      state.account.loggedIn = true;
      __skipCloudAutoPush = true;
      saveState();
      __skipCloudAutoPush = false;
    }
  }
  return res;
}

async function cloudLogin({ apiUrl, username, password }) {
  const res = await cloudCall('login', { username, password }, { apiUrl, token: '' });
  if (res.ok) {
    saveCloudConfig({
      apiUrl: apiUrl || loadCloudConfig().apiUrl,
      token: res.token,
      user: res.user,
      store: res.store,
      dataVersion: Number((res.store && res.store.dataVersion) || 0),
      lastSyncAt: ''
    });
    state.account.storeName = (res.store && res.store.name) || state.account.storeName;
    state.account.userName = (res.user && res.user.displayName) || (res.user && res.user.username) || state.account.userName;
    state.account.role = getCloudRoleLabel(res.user && res.user.role);
    state.account.loggedIn = true;
    __skipCloudAutoPush = true;
    saveState();
    __skipCloudAutoPush = false;
  }
  return res;
}

async function cloudRefreshSession() {
  const cfg = loadCloudConfig();
  if (!cfg.token) return { ok: false, error: '未登录' };
  const res = await cloudCall('me');
  if (res.ok) {
    saveCloudConfig({
      user: res.user,
      store: res.store,
      dataVersion: Number((res.store && res.store.dataVersion) || cfg.dataVersion || 0)
    });
    applyReadOnlyChrome();
  } else if (res.status === 401 || res.status === 403) {
    clearCloudSession();
    applyReadOnlyChrome();
  }
  return res;
}

async function cloudLogout() {
  const cfg = loadCloudConfig();
  if (cfg.token) {
    await cloudCall('logout').catch(() => {});
  }
  clearCloudSession();
  applyReadOnlyChrome();
  return { ok: true };
}

async function cloudChangePassword(oldPassword, newPassword) {
  return cloudCall('changePassword', { oldPassword, newPassword });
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
  // 剥离敏感密钥与大图，仅同步门店业务数据与通用偏好
  if (settings.printer) settings.printer = { ...settings.printer, ukey: '' };
  if (settings.ai) settings.ai = { ...settings.ai, apiKey: '' };
  settings.customBg = '';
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
      stepSnippets: settings.stepSnippets
    }
  };
}

function applyCloudSyncPayload(payload) {
  if (!payload || typeof payload !== 'object') return false;
  const localBg = state.settings && state.settings.customBg ? state.settings.customBg : '';
  const localBgCleared = Boolean(state.settings && state.settings.customBgCleared);
  const localPrinter = state.settings && state.settings.printer ? state.settings.printer : DEFAULT_STATE.settings.printer;
  const localAi = state.settings && state.settings.ai ? state.settings.ai : DEFAULT_STATE.settings.ai;
  const localThemeMode = state.settings && state.settings.themeMode ? state.settings.themeMode : 'auto';
  const localAccent = state.settings && state.settings.accentColor ? state.settings.accentColor : '';
  const mergedRaw = {
    ...state,
    recipes: Array.isArray(payload.recipes) ? payload.recipes : state.recipes,
    inventory: Array.isArray(payload.inventory) ? payload.inventory : state.inventory,
    batches: Array.isArray(payload.batches) ? payload.batches : state.batches,
    sopDocs: Array.isArray(payload.sopDocs) ? payload.sopDocs : state.sopDocs,
    stocktakeLogs: Array.isArray(payload.stocktakeLogs) ? payload.stocktakeLogs : state.stocktakeLogs,
    settings: {
      ...(state.settings || {}),
      ...(payload.settings && typeof payload.settings === 'object' ? payload.settings : {}),
      printer: localPrinter,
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
        store: { ...(cfg.store || {}), dataVersion: nextVer }
      });
    }
    return res;
  } finally {
    __cloudPushInFlight = false;
  }
}

function scheduleCloudAutoPush() {
  if (__skipCloudAutoPush) return;
  const cfg = loadCloudConfig();
  if (!cfg.autoSync || !isCloudOwner()) return;
  if (__cloudAutoPushTimer !== null) clearTimeout(__cloudAutoPushTimer);
  __cloudAutoPushTimer = setTimeout(() => {
    __cloudAutoPushTimer = null;
    cloudPushData().then((res) => {
      if (!res.ok && res.code === 'VERSION_CONFLICT') {
        if (typeof showToast === 'function') {
          showToast('云端有更新版本，请在「门店云同步」中先拉取最新数据', true);
        }
      }
    }).catch(() => {});
  }, 1800);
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
    const isReg = __cloudAuthTab === 'register';
    form.dataset.mode = isReg ? 'cloud-register' : 'cloud-login';
    delete form.dataset.editId;
    title.textContent = '门店云同步 · 登录';
    form.innerHTML = `
      <div class="grid grid-cols-2 gap-1.5 p-1 rounded-full" style="background: rgba(120,120,128,0.14);">
        <button type="button" data-action="cloud-switch-auth-tab" data-tab="login" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${!isReg ? 'glass-pill-btn text-white' : ''}" ${isReg ? 'style="color: var(--muted);"' : ''}>账号登录</button>
        <button type="button" data-action="cloud-switch-auth-tab" data-tab="register" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${isReg ? 'glass-pill-btn text-white' : ''}" ${!isReg ? 'style="color: var(--muted);"' : ''}>创建门店（店长）</button>
      </div>
      <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
      ${isReg ? `
        <div>
          <label class="field-label">门店名称 *</label>
          <input name="storeName" required placeholder="例如：南岸奶茶铺" class="glass-input w-full text-[13.5px]" />
        </div>
        <div>
          <label class="field-label">店长昵称 *</label>
          <input name="displayName" required value="${escapeHtml((state.account && state.account.userName) || '店长')}" placeholder="例如：店长" class="glass-input w-full text-[13.5px]" />
        </div>
      ` : ''}
      <div>
        <label class="field-label">账号（3-40 位字母、数字或 . _ @ -）*</label>
        <input name="username" required autocomplete="username" autocapitalize="none" placeholder="例如：owner01" class="glass-input w-full text-[13.5px]" />
      </div>
      <div>
        <label class="field-label">密码（至少 6 位）*</label>
        <input name="password" type="password" required minlength="6" autocomplete="${isReg ? 'new-password' : 'current-password'}" placeholder="请输入密码" class="glass-input w-full text-[13.5px]" />
      </div>
      <button type="submit" id="cloud-auth-submit" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white">${isReg ? '创建门店并登录' : '登录并同步门店数据'}</button>
      <p class="text-[11.5px] text-center leading-relaxed" style="color: var(--muted);">登录后任意设备使用账号密码即可拉取同一门店数据；店长可创建只读员工账号。</p>
    `;
    showModal();
    refreshIcons();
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
        <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold shrink-0" style="color: var(--accent-deep);">v${Number(cfg.dataVersion || 0)}</span>
      </div>
      ${cfg.lastSyncAt ? `<p class="text-[11.5px]" style="color: var(--muted);">最近同步：${escapeHtml(cfg.lastSyncAt)}</p>` : ''}
      ${!owner ? `<p class="text-[11.5px] font-semibold" style="color: #B45309;">当前账号为只读权限：可查看与拉取最新门店数据，无法修改或推送。</p>` : ''}
    </div>

    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>

    <div class="grid ${owner ? 'grid-cols-2' : 'grid-cols-1'} gap-2.5">
      <button type="button" data-action="cloud-pull" class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1.5" style="color: var(--accent-deep);">
        <i data-lucide="cloud-download" class="w-4 h-4"></i> 拉取最新数据
      </button>
      ${owner ? `
        <button type="button" data-action="cloud-push" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13px] font-semibold text-white inline-flex items-center justify-center gap-1.5">
          <i data-lucide="cloud-upload" class="w-4 h-4"></i> 推送当前数据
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

      <div class="variant-editor-card space-y-2">
        <div class="flex items-center justify-between">
          <p class="text-[13px] font-bold">门店成员与角色</p>
          <button type="button" data-action="cloud-refresh-members" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11px] font-semibold inline-flex items-center gap-1" style="color: var(--accent-deep);">
            <i data-lucide="refresh-cw" class="w-3 h-3"></i> 刷新
          </button>
        </div>
        <div id="cloud-members-list">${renderCloudMembersHtml(__cloudCachedMembers, user.userId)}</div>
        <button type="button" data-action="cloud-open-create-member" class="btn-tap glass-chip w-full py-2 rounded-full text-[12.5px] font-semibold inline-flex items-center justify-center gap-1" style="color: var(--accent-deep);">
          <i data-lucide="user-plus" class="w-3.5 h-3.5"></i> 新增店员 / 角色账号
        </button>
      </div>
    ` : ''}

    <div class="grid grid-cols-2 gap-2.5 pt-1">
      <button type="button" data-action="cloud-open-change-pwd" class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold" style="color: var(--ink);">修改密码</button>
      <button type="button" data-action="cloud-logout" class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold num-danger">退出云端账号</button>
    </div>
  `;

  showModal();
  refreshIcons();

  if (owner) {
    cloudListMembers().then((res) => {
      const box = document.getElementById('cloud-members-list');
      if (box && res.ok) {
        box.innerHTML = renderCloudMembersHtml(res.members, user.userId);
      }
    });
  }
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
      <button type="button" data-action="open-cloud-settings" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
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
      <button type="button" data-action="open-cloud-settings" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">保存新密码</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

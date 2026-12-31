/**
 * store.js — 状态管理与本地存储适配层
 * --------------------------------------------------
 * 后期接入后端或原生 App 时，只需替换本层的 loadState / saveState：
 *   - Web / Android WebView: localStorage
 *   - iOS SwiftUI: SwiftData / UserDefaults / 云端 API
 *   - Android 原生: Room / DataStore / 云端 API
 */


const LEGACY_SIZE_MAP = {
  '中杯 500ml': '中杯',
  '大杯 700ml': '大杯',
  '霸王杯 1000ml': '霸王杯'
};

const ACTIVE_STORE_ID_KEY = 'teaspace_active_store_id_v1';
const AI_CHAT_STORAGE_KEY = 'teaspace_ai_chat_v1';

function sanitizeStoreIdForKey(storeId) {
  const clean = String(storeId || '').trim().replace(/[^A-Za-z0-9_-]/g, '_');
  return clean || 'guest';
}

function getActiveStoreId() {
  try {
    return sanitizeStoreIdForKey(localStorage.getItem(ACTIVE_STORE_ID_KEY) || 'guest');
  } catch (e) {
    return 'guest';
  }
}

// 本标签内存状态绑定的沙盒：双标签时另一标签改 localStorage active 不会
// 改变本标签绑定，保存/推送前据此校验归属，防旧状态写进新门店沙盒
let __boundStoreId = null;
function getBoundStoreId() {
  if (!__boundStoreId) __boundStoreId = getActiveStoreId();
  return __boundStoreId;
}
function setActiveStoreId(storeId) {
  const sid = sanitizeStoreIdForKey(storeId);
  __boundStoreId = sid;
  try {
    localStorage.setItem(ACTIVE_STORE_ID_KEY, sid);
  } catch (e) {}
  return sid;
}

function getStoreStorageKey(storeId) {
  return `teaspace_store_${sanitizeStoreIdForKey(storeId || getActiveStoreId())}_state_v1`;
}

function getStoreAiChatKey(storeId) {
  return `teaspace_store_${sanitizeStoreIdForKey(storeId || getActiveStoreId())}_ai_chat_v1`;
}

function createEmptyStoreState() {
  const base = JSON.parse(JSON.stringify(DEFAULT_STATE));
  return {
    ...base,
    recipes: [],
    inventory: [],
    batches: [],
    sopDocs: [],
    materialCatalog: [],
    stocktakeLogs: [],
    account: {
      loggedIn: false,
      storeName: '',
      userName: '',
      role: '店长',
      phone: '',
      avatar: ''
    },
    settings: {
      ...base.settings,
      hiddenBrandRecipeIds: [],
      hiddenBrandSopIds: [],
      themeMode: 'auto',
      accentColor: '',
      customBg: '',
      customBgCleared: true,
      printer: sanitizePrinterSettings({ enabled: false, region: 'cn', sn: '' }),
      ai: sanitizeAiSettings({ enabled: false, apiKey: '' })
    }
  };
}

let state = loadState();
// 启动后立即并行发起当前门店 IndexedDB 背景图读取，避免等全部视图脚本加载完才开始
const __earlyBgPromise = (state.settings && state.settings.customBgCleared)
  ? Promise.resolve('')
  : readCustomBgFromIDB(getActiveStoreId()).catch((err) => {
      console.warn('[teaspace] 预读取 IndexedDB 背景图失败:', err);
      return '';
    });
let activeTab = 'recipes';
let lastMainTab = 'recipes';
let expandedRecipeId = null;
let expandedKbId = null;
let searchQuery = '';
let searchQueries = { recipes: '', inventory: '', expiry: '', kb: '' };
// 搜索词按 Tab 保留（与 iOS 每 Tab 独立 searchText 对齐）：切 Tab 时存旧取新
function switchSearchTab(nextTab) {
  if (Object.prototype.hasOwnProperty.call(searchQueries, activeTab)) {
    searchQueries[activeTab] = searchQuery;
  }
  searchQuery = Object.prototype.hasOwnProperty.call(searchQueries, nextTab) ? (searchQueries[nextTab] || '') : searchQuery;
  const input = document.getElementById('search-input');
  if (input) input.value = searchQuery;
}
let selectedSizes = {}; // { [recipeId]: variant.size } 仅用于当前界面切换，不破坏旧备份结构
let selectedPrepSizes = {}; // { [docId]: variant.size } 备料份量切换
let aiMessages = loadAiMessages(getActiveStoreId());
let aiLastRecipeId = null;
let filters = {
  recipes: '全部',
  inventory: '全部',
  expiry: '全部',
  kb: '全部'
};


function cleanCupSizeLabel(raw) {
  const s = String(raw || '').trim();
  return LEGACY_SIZE_MAP[s] || s;
}

function normalizeRecipe(r) {
  const baseSize = cleanCupSizeLabel((r && r.size) || '中杯') || '中杯';
  const baseIng = String((r && r.ingredients) || '');
  const baseSteps = String((r && r.steps) || '');
  const rawVariants = Array.isArray(r && r.variants) ? r.variants : [];
  // 不再合成 variants、不再用 variants[0] 回写顶层字段：那会让 Web 一加载就
  // “改”了配方，与不做此变换的 iOS 表示分叉，形成跨端假 dirty。
  // 展示层 getRecipeVariants 已有空 variants 兜底。
  const variants = rawVariants
    .filter(v => v && String(v.size || '').trim())
    .map(v => ({
      size: cleanCupSizeLabel(v.size),
      ingredients: String(v.ingredients ?? ''),
      steps: String(v.steps ?? '')
    }));
  return {
    ...r,
    size: baseSize,
    ingredients: baseIng,
    steps: baseSteps,
    variants
  };
}

function getRecipeVariants(recipe) {
  if (recipe && Array.isArray(recipe.variants) && recipe.variants.length > 0) {
    return recipe.variants;
  }
  return [{
    size: cleanCupSizeLabel((recipe && recipe.size) || '中杯') || '中杯',
    ingredients: (recipe && recipe.ingredients) || '',
    steps: (recipe && recipe.steps) || ''
  }];
}

function getActiveVariant(recipe) {
  const variants = getRecipeVariants(recipe);
  const chosen = recipe && selectedSizes[recipe.id];
  if (chosen) {
    const hit = variants.find(v => v.size === chosen);
    if (hit) return hit;
  }
  const defaultHit = variants.find(v => v.size === (recipe && recipe.size));
  return defaultHit || variants[0];
}

function sanitizeAvatarDataUrl(src) {
  const val = String(src || '').trim();
  return /^data:image\/(?:png|jpe?g|webp|gif);base64,[A-Za-z0-9+/=]+$/.test(val) ? val : '';
}

// 覆盖恢复背景图口径（对齐 iOS BackupCodec.customBgRestoreAction）：
// customBg 明确为空 / null / 纯空白才清除；字段缺失或非法非 data:image 值保留原背景；合法图片才设置。
function resolveCustomBgRestoreAction(rawSettings) {
  if (!rawSettings || typeof rawSettings !== 'object'
    || !Object.prototype.hasOwnProperty.call(rawSettings, 'customBg')) {
    return { action: 'keep', value: '' };
  }
  const raw = rawSettings.customBg;
  if (raw === null) return { action: 'clear', value: '' };
  if (typeof raw !== 'string') return { action: 'keep', value: '' };
  const trimmed = raw.trim();
  if (!trimmed) return { action: 'clear', value: '' };
  const safe = sanitizeAvatarDataUrl(trimmed);
  return safe ? { action: 'set', value: safe } : { action: 'keep', value: '' };
}

// 按恢复口径把背景写入目标 settings（不碰 IDB / 云端，由调用方在 saveState 成功后处理）；返回动作。
function applyCustomBgRestoreToSettings(prevSettings, nextSettings, rawSettings) {
  const resolved = resolveCustomBgRestoreAction(rawSettings);
  if (!nextSettings || typeof nextSettings !== 'object') return resolved;
  if (resolved.action === 'clear') {
    nextSettings.customBg = '';
    nextSettings.customBgCleared = true;
  } else if (resolved.action === 'set') {
    nextSettings.customBg = resolved.value;
    nextSettings.customBgCleared = false;
  } else {
    nextSettings.customBg = sanitizeAvatarDataUrl(prevSettings && prevSettings.customBg);
    nextSettings.customBgCleared = nextSettings.customBg
      ? false
      : Boolean(prevSettings && prevSettings.customBgCleared);
  }
  return resolved;
}

// 单条 / 批量打印统一 ready 口径：已绑 SN，且有云端托管（已登录）或应急直连凭证（USER+UKEY）。
function isPrinterPrintReady(cfg, cloudSignedIn) {
  if (!cfg || !String(cfg.sn || '').trim()) return false;
  if (cloudSignedIn) return true;
  return Boolean(String(cfg.user || '').trim() && String(cfg.ukey || '').trim());
}

// 效期页 60 秒自动刷新判定：仅效期 Tab 可见、页面在前台、无弹窗 / 确认框、非批量模式时刷新。
function shouldAutoRefreshExpiry(opts) {
  const o = opts && typeof opts === 'object' ? opts : {};
  return o.activeTab === 'expiry'
    && !o.documentHidden
    && !o.modalOpen
    && !o.confirmOpen
    && !o.batchActive;
}

function sanitizeAccentColor(raw) {
  const val = String(raw || '').trim();
  return /^#[0-9a-fA-F]{6}$/.test(val) ? val.toUpperCase() : '';
}

function sanitizeState(parsed) {
  if (!parsed || !Array.isArray(parsed.recipes) || !Array.isArray(parsed.inventory) || !Array.isArray(parsed.batches)) {
    return null;
  }
  const base = JSON.parse(JSON.stringify(DEFAULT_STATE));
  const rawAccount = parsed.account && typeof parsed.account === 'object' ? parsed.account : {};
  const rawSettings = parsed.settings && typeof parsed.settings === 'object' ? parsed.settings : {};
  const warnMinRaw = Number(rawSettings.expiryWarningMinutes);
  const warnRaw = Number(rawSettings.expiryWarningDays);
  const themeRaw = rawSettings.themeMode;

  return {
    ...base,
    recipes: parsed.recipes
      .filter(r => r && typeof r === 'object')
      .map(r => ({
        ...normalizeRecipe(r),
        id: String(r.id || createId('r')),
        name: String(r.name || '').trim() || '未命名配方',
        category: String(r.category || '奶茶系列').trim() || '奶茶系列',
        origin: r.origin === 'store' ? 'store' : 'brand',
        favorite: Boolean(r.favorite),
        isNew: typeof r.isNew === 'boolean' ? r.isNew : undefined,
        newUntil: typeof r.newUntil === 'string' && r.newUntil.trim() ? r.newUntil.trim().slice(0, 10) : undefined,
        version: Number.isFinite(Number(r.version)) && Number(r.version) >= 1 ? Math.round(Number(r.version)) : undefined,
        revisions: Array.isArray(r.revisions) ? sanitizeRecipeRevisions(r.revisions) : undefined
      })),
    inventory: parsed.inventory
      .filter(item => item && typeof item === 'object')
      .map(item => ({
        id: String(item.id || createId('i')),
        name: String(item.name || '').trim() || '未命名原料',
        category: String(item.category || '乳制品').trim() || '乳制品',
        qty: Math.max(0, Number.isFinite(Number(item.qty)) ? Number(item.qty) : 0),
        unit: String(item.unit || '').trim() || '个',
        minQty: Math.max(0, Number.isFinite(Number(item.minQty)) ? Number(item.minQty) : 0)
      })),
    batches: parsed.batches
      .filter(b => b && typeof b === 'object')
      .map(b => ({
        id: String(b.id || createId('b')),
        name: String(b.name || '').trim() || '未命名批次',
        storage: String(b.storage || '冷藏').trim() || '冷藏',
        expiryDate: String(b.expiryDate || '').trim(),
        expiryMode: b.expiryMode === 'closing' ? 'closing' : 'duration',
        shelfLifeValue: Number.isFinite(Number(b.shelfLifeValue)) && Number(b.shelfLifeValue) > 0 ? Math.round(Number(b.shelfLifeValue)) : null,
        shelfLifeUnit: b.shelfLifeUnit === 'minute' || b.shelfLifeUnit === 'hour' || b.shelfLifeUnit === 'day' ? b.shelfLifeUnit : null,
        note: String(b.note || '').trim()
      })),
    sopDocs: Array.isArray(parsed.sopDocs)
      ? parsed.sopDocs
          .filter(doc => doc && typeof doc === 'object')
          .map(doc => ({
            id: String(doc.id || createId('sop')),
            title: String(doc.title || '').trim() || '未命名备料',
            category: String(doc.category || DEFAULT_SOP_CATEGORIES[0]).trim() || DEFAULT_SOP_CATEGORIES[0],
            origin: doc.origin === 'store' ? 'store' : 'brand',
            summary: String(doc.summary || '').trim(),
            content: String(doc.content || '').trim(),
            storage: String(doc.storage || '').trim(),
            shelfLife: String(doc.shelfLife || '').trim(),
            vessel: String(doc.vessel || '').trim(),
            utensils: String(doc.utensils || '').trim(),
            tips: String(doc.tips || '').trim(),
            yieldInfo: String(doc.yieldInfo || '').trim(),
            variants: Array.isArray(doc.variants)
              ? doc.variants
                  .filter(v => v && typeof v === 'object' && String(v.size || '').trim())
                  .map(v => ({
                    size: String(v.size || '').trim(),
                    ingredients: String(v.ingredients || '').trim(),
                    yieldInfo: String(v.yieldInfo || '').trim()
                  }))
              : [],
            updatedAt: String(doc.updatedAt || '').trim(), // 缺失保持缺失，不补今天（跨天补日期会制造假差异）
            version: Number.isFinite(Number(doc.version)) && Number(doc.version) >= 1 ? Math.round(Number(doc.version)) : undefined,
            revisions: Array.isArray(doc.revisions) ? sanitizeSopRevisions(doc.revisions) : undefined
          }))
      : JSON.parse(JSON.stringify(DEFAULT_STATE.sopDocs || [])),
    materialCatalog: Array.isArray(parsed.materialCatalog)
      ? parsed.materialCatalog
          .filter(item => item && typeof item === 'object')
          .map(item => ({
            id: String(item.id || createId('mc')),
            name: String(item.name || '').trim() || '未命名物料',
            category: String(item.category || '乳制品').trim() || '乳制品',
            unit: String(item.unit || '').trim() || '个',
            spec: String(item.spec || '').trim(),
            shelfLife: String(item.shelfLife || '').trim(),
            minQty: Math.max(0, Number.isFinite(Number(item.minQty)) ? Number(item.minQty) : 0),
            note: String(item.note || '').trim()
          }))
      : [],
    stocktakeLogs: Array.isArray(parsed.stocktakeLogs) ? sanitizeStocktakeLogs(parsed.stocktakeLogs) : [],
    account: {
      loggedIn: Boolean(rawAccount.loggedIn),
      storeName: String(rawAccount.storeName || DEFAULT_STATE.account.storeName).trim(),
      userName: String(rawAccount.userName || DEFAULT_STATE.account.userName).trim(),
      role: String(rawAccount.role || DEFAULT_STATE.account.role).trim(),
      phone: String(rawAccount.phone || '').trim(),
      avatar: (() => {
        const av = sanitizeAvatarDataUrl(rawAccount.avatar);
        return av && av.length <= 200 * 1024 ? av : '';
      })()
    },
    settings: {
      // 旧版 Web 档位 180/360 统一映射到与 iOS 一致的 240/480
      expiryWarningMinutes: Number.isFinite(warnMinRaw) && warnMinRaw >= 1
        ? (Math.round(warnMinRaw) === 180 ? 240 : Math.round(warnMinRaw) === 360 ? 480 : Math.round(warnMinRaw))
        : DEFAULT_STATE.settings.expiryWarningMinutes,
      expiryWarningDays: Number.isFinite(warnRaw) && warnRaw >= 1 ? Math.round(warnRaw) : DEFAULT_STATE.settings.expiryWarningDays,
      hiddenBrandRecipeIds: Array.isArray(rawSettings.hiddenBrandRecipeIds)
        ? Array.from(new Set(rawSettings.hiddenBrandRecipeIds.map(x => String(x || '').trim()).filter(Boolean)))
        : [],
      hiddenBrandSopIds: Array.isArray(rawSettings.hiddenBrandSopIds)
        ? Array.from(new Set(rawSettings.hiddenBrandSopIds.map(x => String(x || '').trim()).filter(Boolean)))
        : [],
      ambientAnim: rawSettings.ambientAnim !== false,
      themeMode: themeRaw === 'light' || themeRaw === 'dark' || themeRaw === 'auto' ? themeRaw : 'auto',
      accentColor: sanitizeAccentColor(rawSettings.accentColor),
      customBg: sanitizeAvatarDataUrl(rawSettings.customBg),
      customBgCleared: Boolean(rawSettings.customBgCleared),
      recipeCategories: sanitizeRecipeCategories(rawSettings.recipeCategories),
      inventoryCategories: sanitizeInventoryCategories(rawSettings.inventoryCategories),
      prepCategories: sanitizePrepCategories(rawSettings.prepCategories),
      ingredientSnippets: sanitizeSnippets(rawSettings.ingredientSnippets, DEFAULT_INGREDIENT_SNIPPETS),
      stepSnippets: sanitizeSnippets(rawSettings.stepSnippets, DEFAULT_STEP_SNIPPETS),
      printer: sanitizePrinterSettings(rawSettings.printer),
      ai: sanitizeAiSettings(rawSettings.ai)
    }
  };
}



function loadState(targetStoreId, allowLegacyFallback = true) {
  const sid = sanitizeStoreIdForKey(targetStoreId || getActiveStoreId());
  const scopedKey = getStoreStorageKey(sid);
  let loaded = null;
  try {
    if (
      sid === getActiveStoreId() &&
      typeof window !== 'undefined' &&
      window.__initialParsedState &&
      window.__initialParsedStateKey === scopedKey
    ) {
      const preParsed = window.__initialParsedState;
      window.__initialParsedState = null;
      window.__initialParsedStateKey = null;
      const preClean = sanitizeState(preParsed);
      if (preClean) loaded = preClean;
    }
    if (!loaded) {
      const raw = localStorage.getItem(scopedKey);
      if (raw) {
        const parsed = JSON.parse(raw);
        const clean = sanitizeState(parsed);
        if (clean) loaded = clean;
      }
    }
  } catch (e) {
    console.warn('[teaspace] 读取门店沙盒状态失败:', e);
  }
  // 非破坏性迁移：仅 guest 沙盒允许从旧版全局键读取兜底，原键保留不删除
  if (!loaded && allowLegacyFallback && sid === 'guest') {
    const legacyCandidates = [STORAGE_KEY, ...(LEGACY_STORAGE_KEYS || [])];
    for (const legacyKey of legacyCandidates) {
      if (!legacyKey || legacyKey === scopedKey) continue;
      try {
        const legacyRaw = localStorage.getItem(legacyKey);
        if (!legacyRaw) continue;
        const legacyParsed = JSON.parse(legacyRaw);
        const legacyClean = sanitizeState(legacyParsed);
        if (legacyClean) {
          loaded = legacyClean;
          try {
            localStorage.setItem(scopedKey, JSON.stringify({
              ...loaded,
              settings: { ...loaded.settings, customBg: '' }
            }));
          } catch (e) {
            console.warn('[teaspace] 迁移旧版主数据至沙盒失败:', e);
          }
          break;
        }
      } catch (e) {
        console.warn('[teaspace] 读取旧版主数据失败:', e);
      }
    }
  }
  const result = loaded || (sid === 'guest' ? JSON.parse(JSON.stringify(DEFAULT_STATE)) : createEmptyStoreState());
  if (!Array.isArray(result.sopDocs)) {
    result.sopDocs = sid === 'guest' ? JSON.parse(JSON.stringify(DEFAULT_STATE.sopDocs || [])) : [];
  } else if (
    sid === 'guest' &&
    typeof DEFAULT_BEILIAO_DOCS !== 'undefined' &&
    result.sopDocs.length > 0 &&
    result.sopDocs.every(d => /^sop[1-6]$/.test(String(d && d.id || '')))
  ) {
    result.sopDocs = JSON.parse(JSON.stringify(DEFAULT_BEILIAO_DOCS));
  }
  if (result.settings && result.settings.customBgCleared) {
    result.settings.customBg = '';
    return result;
  }
  const legacyBg = sanitizeAvatarDataUrl(result.settings && result.settings.customBg);
  const dedicatedBg = readCustomBgFromLocalStorage(sid);
  if (dedicatedBg) {
    result.settings.customBg = dedicatedBg;
  } else if (legacyBg && sid === 'guest') {
    result.settings.customBg = legacyBg;
    if (legacyBg.length <= 1.2 * 1024 * 1024) {
      try {
        localStorage.setItem(getBgLocalKey(sid), legacyBg);
      } catch (e) {}
    }
    writeCustomBgToIDB(legacyBg, BG_DB_NAME, sid).catch(() => {});
  } else {
    result.settings.customBg = '';
  }
  return result;
}

function saveState(targetStoreId) {
  const boundSid = getBoundStoreId();
  const lsSid = getActiveStoreId();
  if (lsSid !== boundSid) {
    // 另一窗口已切换门店：拒绝保存，防本窗口旧状态串写到新门店
    if (typeof showToast === 'function') {
      showToast('检测到其他窗口已切换门店，本窗口请刷新页面后再保存', true);
    }
    return false;
  }
  const sid = sanitizeStoreIdForKey(targetStoreId || boundSid);
  const scopedKey = getStoreStorageKey(sid);
  try {
    const payload = {
      ...state,
      settings: {
        ...state.settings,
        customBg: ''
      }
    };
    const serialized = JSON.stringify(payload);
    localStorage.setItem(scopedKey, serialized);
    if (localStorage.getItem(scopedKey) !== serialized) {
      throw new Error('localStorage read-back mismatch');
    }
    if (typeof scheduleCloudAutoPush === 'function') {
      scheduleCloudAutoPush();
    }
    return true;
  } catch (e) {
    console.warn('[teaspace] saveState 失败:', e);
    window.__saveErrorLockUntil = Date.now() + 2500;
    if (typeof showToast === 'function') {
      const errName = e && e.name ? e.name : '';
      if (errName === 'QuotaExceededError' || errName === 'NS_ERROR_DOM_QUOTA_REACHED') {
        showToast('本地存储空间不足，保存失败，请清理头像或备份后重试', true);
      } else if (errName === 'SecurityError') {
        showToast('当前环境禁止写入本地存储（如无痕模式或 file://），刷新后数据会丢失', true);
      } else {
        showToast('本地存储写入异常，刷新后改动可能无法保留', true);
      }
    }
    return false;
  }
}

function executeResetToSampleData() {
  const sid = getActiveStoreId();
  const isSigned = typeof isCloudSignedIn === 'function' && isCloudSignedIn();
  const prevAccount = isSigned && state && state.account ? { ...state.account } : null;

  // 1. 清理未提交的盘点草稿与进行中盘点状态
  if (typeof clearStocktakeDraft === 'function') {
    clearStocktakeDraft();
  } else if (typeof STOCKTAKE_DRAFT_KEY !== 'undefined') {
    try { localStorage.removeItem(STOCKTAKE_DRAFT_KEY); } catch (e) {}
  }
  if (typeof __stocktakeState !== 'undefined') {
    __stocktakeState = null;
  }

  // 2. 清理当前沙盒的 AI 对话记录（避免引用已删除的配方 ID）
  if (typeof aiMessages !== 'undefined') aiMessages = [];
  if (typeof aiLastRecipeId !== 'undefined') aiLastRecipeId = null;
  try {
    localStorage.removeItem(getStoreAiChatKey(sid));
  } catch (e) {}
  if (isSigned) {
    if (typeof __userAiPushTimer !== 'undefined' && __userAiPushTimer !== null) {
      clearTimeout(__userAiPushTimer);
      __userAiPushTimer = null;
    }
    if (typeof markUserSyncPending === 'function') markUserSyncPending('aiMessages');
    if (typeof cloudPushUserAiMessages === 'function') {
      cloudPushUserAiMessages([]).catch(() => {});
    }
  }

  // 3. 仅在离线 guest 沙盒重置时清理旧版遗留全局键，避免影响其他门店与全局配置
  if (sid === 'guest') {
    const legacyKeys = [
      typeof STORAGE_KEY !== 'undefined' ? STORAGE_KEY : 'teaspace_manager_v1',
      ...((typeof LEGACY_STORAGE_KEYS !== 'undefined' && Array.isArray(LEGACY_STORAGE_KEYS)) ? LEGACY_STORAGE_KEYS : ['milktea_manager_v1']),
      typeof BG_STORAGE_KEY !== 'undefined' ? BG_STORAGE_KEY : 'teaspace_manager_bg_v1',
      ...((typeof LEGACY_BG_STORAGE_KEYS !== 'undefined' && Array.isArray(LEGACY_BG_STORAGE_KEYS)) ? LEGACY_BG_STORAGE_KEYS : ['milktea_manager_bg_v1']),
      typeof AI_CHAT_STORAGE_KEY !== 'undefined' ? AI_CHAT_STORAGE_KEY : 'teaspace_ai_chat_v1'
    ];
    legacyKeys.forEach((k) => {
      if (k) {
        try { localStorage.removeItem(k); } catch (e) {}
      }
    });
  }

  // 4. 清空当前门店业务数据（已登录时保留门店账号显示信息）
  state = JSON.parse(JSON.stringify(DEFAULT_STATE));
  if (prevAccount) {
    state.account = { ...prevAccount, loggedIn: true };
  }
  selectedSizes = {};
  selectedPrepSizes = {};
  expandedRecipeId = null;
  expandedKbId = null;
  searchQuery = '';
  searchQueries = { recipes: '', inventory: '', expiry: '', kb: '' };
  filters = { recipes: '全部', inventory: '全部', expiry: '全部', kb: '全部' };
  const searchEl = document.getElementById('search-input');
  if (searchEl) searchEl.value = '';

  // 5. 清理当前门店自定义背景图
  window.__customBgMutationSeq = (window.__customBgMutationSeq || 0) + 1;
  state.settings.customBg = '';
  state.settings.customBgCleared = true;
  if (typeof saveCustomBg === 'function') saveCustomBg('', sid);
  if (isSigned) {
    if (typeof markUserSyncPending === 'function') markUserSyncPending('customBg');
    if (typeof cloudUploadUserBg === 'function') {
      cloudUploadUserBg('', true).catch(() => {});
    }
  }

  saveState(sid);
}

function getWarnMinutes() {
  const m = Number(state.settings && state.settings.expiryWarningMinutes);
  if (!Number.isFinite(m) || m < 1) return 60;
  const rounded = Math.round(m);
  // 旧版 Web 档位 180/360 映射到与 iOS 一致的 240/480
  if (rounded === 180) return 240;
  if (rounded === 360) return 480;
  return rounded;
}

function getThemeMode() {
  const mode = state.settings && state.settings.themeMode;
  return mode === 'light' || mode === 'dark' || mode === 'auto' ? mode : 'auto';
}

function sanitizeRecipeCategories(list) {
  const raw = Array.isArray(list) ? list : DEFAULT_RECIPE_CATEGORIES;
  const seen = new Set();
  const out = [];
  raw.forEach(item => {
    const clean = String(item || '').trim();
    if (clean && !seen.has(clean)) {
      seen.add(clean);
      out.push(clean);
    }
  });
  return out.length > 0 ? out : [...DEFAULT_RECIPE_CATEGORIES];
}

function mergeWithUsedCategories(configured, items) {
  const seen = new Set();
  const out = [];
  (Array.isArray(configured) ? configured : []).forEach(item => {
    const clean = String(item || '').trim();
    if (clean && !seen.has(clean)) {
      seen.add(clean);
      out.push(clean);
    }
  });
  (Array.isArray(items) ? items : []).forEach(entry => {
    const clean = String((entry && entry.category) || '').trim();
    if (clean && !seen.has(clean)) {
      seen.add(clean);
      out.push(clean);
    }
  });
  return out;
}

function getRecipeCategories() {
  const configured = sanitizeRecipeCategories(state.settings && state.settings.recipeCategories);
  return mergeWithUsedCategories(configured, state.recipes);
}

function sanitizeInventoryCategories(list) {
  const raw = Array.isArray(list) ? list : DEFAULT_INVENTORY_CATEGORIES;
  const seen = new Set();
  const out = [];
  raw.forEach(item => {
    const clean = String(item || '').trim();
    if (clean && !seen.has(clean)) {
      seen.add(clean);
      out.push(clean);
    }
  });
  return out.length > 0 ? out : [...DEFAULT_INVENTORY_CATEGORIES];
}

function getInventoryCategories() {
  const configured = sanitizeInventoryCategories(state.settings && state.settings.inventoryCategories);
  return mergeWithUsedCategories(configured, state.inventory);
}

function sanitizePrepCategories(list) {
  const raw = Array.isArray(list) ? list : DEFAULT_SOP_CATEGORIES;
  const seen = new Set();
  const out = [];
  raw.forEach(item => {
    const clean = String(item || '').trim();
    if (clean && !seen.has(clean)) {
      seen.add(clean);
      out.push(clean);
    }
  });
  return out.length > 0 ? out : [...DEFAULT_SOP_CATEGORIES];
}

function getPrepCategories() {
  const configured = sanitizePrepCategories(state.settings && state.settings.prepCategories);
  return mergeWithUsedCategories(configured, state.sopDocs);
}

function sanitizeSnippets(list, defaults) {
  if (!Array.isArray(list)) return [...(defaults || [])];
  const seen = new Set();
  const out = [];
  list.forEach(item => {
    const clean = String(item || '').trim();
    if (clean && !seen.has(clean)) {
      seen.add(clean);
      out.push(clean);
    }
  });
  return out;
}

function getIngredientSnippets() {
  return sanitizeSnippets(state.settings && state.settings.ingredientSnippets, DEFAULT_INGREDIENT_SNIPPETS);
}

function getStepSnippets() {
  return sanitizeSnippets(state.settings && state.settings.stepSnippets, DEFAULT_STEP_SNIPPETS);
}

function addRecipeSnippet(raw, isIngredient) {
  let clean = String(raw || '').trim();
  if (!clean) return { ok: false, msg: '请输入标签名称' };
  if (!clean.endsWith('：') && !clean.endsWith(':')) {
    clean += '：';
  }
  const key = isIngredient ? 'ingredientSnippets' : 'stepSnippets';
  const current = isIngredient ? getIngredientSnippets() : getStepSnippets();
  if (current.includes(clean)) {
    return { ok: false, msg: `标签「${clean}」已存在` };
  }
  state.settings[key] = [...current, clean];
  saveState();
  return { ok: true, tag: clean };
}

function renameRecipeSnippet(oldTag, raw, isIngredient) {
  let clean = String(raw || '').trim();
  if (!clean) return { ok: false, msg: '请输入标签名称' };
  if (!clean.endsWith('：') && !clean.endsWith(':')) clean += '：';
  const key = isIngredient ? 'ingredientSnippets' : 'stepSnippets';
  const current = isIngredient ? getIngredientSnippets() : getStepSnippets();
  if (!current.includes(oldTag)) return { ok: false, msg: '未找到该标签' };
  if (clean !== oldTag && current.includes(clean)) return { ok: false, msg: `标签「${clean}」已存在` };
  state.settings[key] = current.map(t => (t === oldTag ? clean : t));
  saveState();
  return { ok: true, tag: clean };
}

function removeRecipeSnippet(tag, isIngredient) {
  const key = isIngredient ? 'ingredientSnippets' : 'stepSnippets';
  const current = isIngredient ? getIngredientSnippets() : getStepSnippets();
  state.settings[key] = current.filter(t => t !== tag);
  saveState();
}

function copyTextToClipboard(text) {
  if (navigator.clipboard && window.isSecureContext) {
    return navigator.clipboard.writeText(text).catch(() => fallbackCopy(text));
  }
  return fallbackCopy(text);
}

function fallbackCopy(text) {
  return new Promise((resolve) => {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.left = '-9999px';
    document.body.appendChild(ta);
    ta.focus();
    ta.select();
    try {
      document.execCommand('copy');
    } catch (e) {}
    document.body.removeChild(ta);
    resolve();
  });
}

function buildExportBackupObject(opts) {
  const includeCustomBg = Boolean(opts && opts.includeCustomBg);
  const includePrinterSecret = Boolean(opts && opts.includePrinterSecret);
  const safeExport = JSON.parse(JSON.stringify(state));
  if (safeExport.settings && safeExport.settings.printer && !includePrinterSecret) {
    safeExport.settings.printer.ukey = '';
  }
  if (safeExport.settings && safeExport.settings.ai) {
    safeExport.settings.ai.apiKey = '';
  }
  if (safeExport.settings && !includeCustomBg) {
    safeExport.settings.customBg = '';
  }
  return safeExport;
}

function exportBackupJson(opts) {
  try {
    const includeCustomBg = Boolean(opts && opts.includeCustomBg);
    const includePrinterSecret = Boolean(opts && opts.includePrinterSecret);
    const safeExport = buildExportBackupObject(opts);
    const blob = new Blob([JSON.stringify(safeExport, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `tea_shop_backup_${offsetDate(0)}.json`;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    URL.revokeObjectURL(url);
    showToast(`已导出备份（${includePrinterSecret ? '含飞鹅 UKEY' : '已脱敏飞鹅 UKEY'}、不含 AI Key${includeCustomBg ? '，含背景图' : '，不含背景图'}）`);
  } catch (e) {
    showToast('导出失败，请重试');
  }
}

function mergeImportState(current, incomingRaw) {
  const cleanIn = sanitizeState(incomingRaw);
  if (!cleanIn) return null;
  const next = JSON.parse(JSON.stringify(current));
  const added = { recipes: 0, inventory: 0, batches: 0, sopDocs: 0 };
  const updated = { recipes: 0, sopDocs: 0 };
  const skipped = { recipes: 0, sopDocs: 0 };
  const olderWarnings = { recipes: 0, sopDocs: 0 };

  const recipeMap = new Map();
  next.recipes.forEach(r => {
    const key = normalizeEntityName(r && r.name);
    if (key && !recipeMap.has(key)) recipeMap.set(key, r);
  });
  cleanIn.recipes.forEach(r => {
    const key = normalizeEntityName(r && r.name);
    if (!key) return;
    const existing = recipeMap.get(key);
    if (!existing) {
      next.recipes.push(r);
      recipeMap.set(key, r);
      added.recipes += 1;
    } else if (!isSameRecipeContent(existing, r)) {
      if (typeof isIncomingLikelyOlder === 'function' && isIncomingLikelyOlder(existing, r)) {
        olderWarnings.recipes += 1;
      }
      applyRecipeNewVersionToObject(existing, {
        name: existing.name,
        category: r.category,
        favorite: Boolean(existing.favorite || r.favorite),
        variants: getRecipeVariants(r).map(v => ({ size: v.size, ingredients: v.ingredients, steps: v.steps }))
      }, '增量导入同名更新前自动备份', 'import');
      updated.recipes += 1;
    } else {
      skipped.recipes += 1;
    }
  });

  const invNames = new Set(next.inventory.map(i => normalizeEntityName(i && i.name)));
  cleanIn.inventory.forEach(i => {
    const key = normalizeEntityName(i && i.name);
    if (key && !invNames.has(key)) {
      next.inventory.push(i);
      invNames.add(key);
      added.inventory += 1;
    }
  });

  const batchKeys = new Set(next.batches.map(b => `${normalizeEntityName(b && b.name)}|${b.expiryDate}`));
  cleanIn.batches.forEach(b => {
    const key = `${normalizeEntityName(b && b.name)}|${b.expiryDate}`;
    if (!batchKeys.has(key)) {
      next.batches.push(b);
      batchKeys.add(key);
      added.batches += 1;
    }
  });

  if (!Array.isArray(next.sopDocs)) next.sopDocs = [];
  const sopMap = new Map();
  next.sopDocs.forEach(d => {
    const key = normalizeEntityName(d && d.title);
    if (key && !sopMap.has(key)) sopMap.set(key, d);
  });
  cleanIn.sopDocs.forEach(d => {
    const key = normalizeEntityName(d && d.title);
    if (!key) return;
    const existing = sopMap.get(key);
    if (!existing) {
      next.sopDocs.push(d);
      sopMap.set(key, d);
      added.sopDocs += 1;
    } else if (!isSameSopContent(existing, d)) {
      if (typeof isIncomingLikelyOlder === 'function' && isIncomingLikelyOlder(existing, d)) {
        olderWarnings.sopDocs += 1;
      }
      applySopNewVersionToObject(existing, {
        title: existing.title,
        category: d.category,
        storage: d.storage || '',
        shelfLife: d.shelfLife || '',
        vessel: d.vessel || '',
        utensils: d.utensils || '',
        summary: d.summary || '',
        content: d.content || '',
        yieldInfo: d.yieldInfo || '',
        tips: d.tips || '',
        variants: Array.isArray(d.variants) ? d.variants.map(v => ({ size: v.size, ingredients: v.ingredients, yieldInfo: v.yieldInfo })) : []
      }, '增量导入同名更新前自动备份', 'import');
      updated.sopDocs += 1;
    } else {
      skipped.sopDocs += 1;
    }
  });

  if (Array.isArray(cleanIn.stocktakeLogs) && cleanIn.stocktakeLogs.length > 0) {
    const curLogs = Array.isArray(next.stocktakeLogs) ? [...next.stocktakeLogs] : [];
    const seenLogIds = new Set(curLogs.map(l => l && l.id).filter(Boolean));
    cleanIn.stocktakeLogs.forEach(l => {
      if (l && l.id && !seenLogIds.has(l.id)) {
        curLogs.push(l);
        seenLogIds.add(l.id);
      }
    });
    next.stocktakeLogs = curLogs.slice(0, 30);
  }

  const nextRecipeCats = sanitizeRecipeCategories(next.settings && next.settings.recipeCategories);
  cleanIn.settings.recipeCategories.forEach(c => {
    if (!nextRecipeCats.includes(c)) nextRecipeCats.push(c);
  });
  next.settings.recipeCategories = nextRecipeCats;

  const nextInvCats = sanitizeInventoryCategories(next.settings && next.settings.inventoryCategories);
  cleanIn.settings.inventoryCategories.forEach(c => {
    if (!nextInvCats.includes(c)) nextInvCats.push(c);
  });
  next.settings.inventoryCategories = nextInvCats;

  const nextPrepCats = sanitizePrepCategories(next.settings && next.settings.prepCategories);
  cleanIn.settings.prepCategories.forEach(c => {
    if (!nextPrepCats.includes(c)) nextPrepCats.push(c);
  });
  next.settings.prepCategories = nextPrepCats;

  const nextIngSnippets = sanitizeSnippets(next.settings && next.settings.ingredientSnippets, DEFAULT_INGREDIENT_SNIPPETS);
  sanitizeSnippets(cleanIn.settings && cleanIn.settings.ingredientSnippets, DEFAULT_INGREDIENT_SNIPPETS).forEach(t => {
    if (!nextIngSnippets.includes(t)) nextIngSnippets.push(t);
  });
  next.settings.ingredientSnippets = nextIngSnippets;

  const nextStepSnippets = sanitizeSnippets(next.settings && next.settings.stepSnippets, DEFAULT_STEP_SNIPPETS);
  sanitizeSnippets(cleanIn.settings && cleanIn.settings.stepSnippets, DEFAULT_STEP_SNIPPETS).forEach(t => {
    if (!nextStepSnippets.includes(t)) nextStepSnippets.push(t);
  });
  next.settings.stepSnippets = nextStepSnippets;

  return { state: next, added, updated, skipped, olderWarnings };
}


/* ========== 智能 AI 助手引擎（本地结构化卡片 + 自然语言录入 + 可选云端 LLM） ========== */
function getSopDocs() {
  if (!Array.isArray(state.sopDocs)) {
    state.sopDocs = JSON.parse(JSON.stringify(DEFAULT_STATE.sopDocs || []));
  }
  return state.sopDocs;
}

function getMaterialCatalog() {
  if (!Array.isArray(state.materialCatalog)) state.materialCatalog = [];
  return state.materialCatalog;
}

function isBrandItemHidden(type, id) {
  if (!id || !state.settings) return false;
  const key = type === 'sop' ? 'hiddenBrandSopIds' : 'hiddenBrandRecipeIds';
  const arr = Array.isArray(state.settings[key]) ? state.settings[key] : [];
  return arr.includes(String(id));
}

function setBrandItemHidden(type, id, hidden) {
  if (!id) return false;
  const key = type === 'sop' ? 'hiddenBrandSopIds' : 'hiddenBrandRecipeIds';
  if (!state.settings) state.settings = {};
  const arr = Array.isArray(state.settings[key]) ? [...state.settings[key]] : [];
  const cleanId = String(id);
  const idx = arr.indexOf(cleanId);
  if (hidden && idx === -1) arr.push(cleanId);
  else if (!hidden && idx !== -1) arr.splice(idx, 1);
  state.settings[key] = arr;
  saveState();
  return true;
}

// 多标签页同步：当其他标签页写入同一门店存储键时，提示用户数据已在他处更新，避免后写覆盖先写
if (typeof window !== 'undefined' && typeof window.addEventListener === 'function') {
  window.addEventListener('storage', (e) => {
    if (!e.key) return;
    if (e.key === ACTIVE_STORE_ID_KEY || e.key === 'teaspace_cloud_v1') {
      const boundSid = getBoundStoreId();
      const lsSid = getActiveStoreId();
      if (lsSid !== boundSid && typeof showToast === 'function') {
        showToast('检测到其他窗口已切换门店，本窗口数据归属已不一致，请刷新页面', true);
      }
      return;
    }
    if (!e.newValue) return;
    const curSid = getBoundStoreId();
    const expectedKey = (typeof getStoreStorageKey === 'function') ? getStoreStorageKey(curSid) : '';
    if (e.key !== expectedKey) return;
    // 同门店数据被其他标签页修改，提示刷新以拉取最新
    if (typeof showToast === 'function') {
      showToast('检测到其他窗口已更新本店数据，建议刷新页面以同步', false);
    }
  });
}

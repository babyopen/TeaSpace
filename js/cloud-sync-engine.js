/*
 * cloud-sync-engine.js — 云同步引擎：payload、baseline、冲突、增量拉取/推送与自动调度
 * 自 js/cloud-sync.js 拆分，必须在 cloud-sync.js 之后加载。
 */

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
  // 兼容旧调用 cloudPushData(true)（app-events 强制覆盖路径）
  return cloudIncrementalPush({ force: opts === true || Boolean(opts && opts.force) });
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

// 基线是否为空（从未成功同步）：payload 无条目、无设置且 itemRevs 为空。
// 此时无法区分本地条目是未同步新增还是示例/存量数据，dirty diff 与
// preferRemote 保留新增都跳过，保持首次同步以云端为准的既有语义。
function isEmptyCloudBaseline(baseline) {
  if (!baseline || !baseline.payload || typeof baseline.payload !== 'object') return true;
  if (baseline.itemRevs && Object.keys(baseline.itemRevs).length > 0) return false;
  const payload = baseline.payload;
  const hasItems = CLOUD_ENTITY_MAP.some((m) => Array.isArray(payload[m.key]) && payload[m.key].length > 0);
  if (hasItems) return false;
  const settings = payload.settings && typeof payload.settings === 'object' ? payload.settings : {};
  return Object.keys(settings).length === 0;
}

// preferRemote 采用云端前收集本地未同步新增：基线无、本地有、且不在冲突
// 明细中的条目。整表替换后合并回这些条目，避免新增被抹掉；它们不进基线，
// 后续 diff 仍判 dirty 并正常推送。settings 为整包实体，不在此列。
function collectLocalOnlyAdditions(baselinePayload, conflictKeys) {
  const additions = [];
  const localPayload = buildCloudSyncPayload();
  const base = baselinePayload && typeof baselinePayload === 'object' ? baselinePayload : {};
  CLOUD_ENTITY_MAP.forEach((map) => {
    const matchOrigin = (it) => {
      if (!map.originFilter) return true;
      return (it && it.origin === 'store' ? 'store' : 'brand') === map.originFilter;
    };
    const baseIds = new Set(
      (Array.isArray(base[map.key]) ? base[map.key] : [])
        .filter((it) => it && it.id && matchOrigin(it))
        .map((it) => String(it.id))
    );
    (Array.isArray(localPayload[map.key]) ? localPayload[map.key] : []).forEach((item) => {
      if (!item || !item.id || !matchOrigin(item)) return;
      const itemId = String(item.id);
      if (baseIds.has(itemId)) return;
      if (conflictKeys && conflictKeys.has(`${map.entityType}:${itemId}`)) return;
      additions.push({
        key: map.key,
        entityType: map.entityType,
        itemId,
        originFilter: map.originFilter || '',
        item: JSON.parse(JSON.stringify(item))
      });
    });
  });
  return additions;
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
  // 上次拉取未完成（超页数上限/中途失败）时从落盘游标续拉，含同 rev 的
  // entityType/itemId tiebreak；preferRemote 全量重拉不使用续拉游标。
  const resumeCursor = (!preferRemote && cfg.pullCursor && typeof cfg.pullCursor === 'object')
    ? cfg.pullCursor : null;
  let brandSinceRev = preferRemote ? 0 : Number((resumeCursor && resumeCursor.brandRev) || cfg.brandRev || 0);
  let brandSinceEntityType = (resumeCursor && resumeCursor.brandRev) ? String(resumeCursor.brandEntityType || '') : '';
  let brandSinceItemId = (resumeCursor && resumeCursor.brandRev) ? String(resumeCursor.brandItemId || '') : '';
  let storeSinceRev = preferRemote ? 0 : Number((resumeCursor && resumeCursor.storeRev) || cfg.storeRev || cfg.syncRev || 0);
  let storeSinceEntityType = (resumeCursor && resumeCursor.storeRev) ? String(resumeCursor.storeEntityType || '') : '';
  let storeSinceItemId = (resumeCursor && resumeCursor.storeRev) ? String(resumeCursor.storeItemId || '') : '';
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
  // dirty 判定不依赖 pendingPush 标志（标志可能被竞态/旧版本漏写，导致
  // 拉取覆盖本地未同步改动）：始终 diff 基线。每次拉取只 diff 一次，
  // 成本与一次推送 diff 相同；基线为空（首次同步）跳过，保持云端为准。
  if (!preferRemote && !isCloudReadOnly() && !isEmptyCloudBaseline(baseline)) {
    const localChanges = computeCloudSyncChanges(baseline.payload, buildCloudSyncPayload(), baseline.itemRevs);
    localChanges.forEach((ch) => {
      if (ch && ch.entityType && ch.itemId) {
        dirtyKeys.add(`${ch.entityType}:${ch.itemId}`);
      }
    });
  }
  // preferRemote：整表替换前先收集本地未同步新增（基线为空时无法区分
  // 新增与示例/存量数据，不保留，保持既有全量语义）
  const localAdditions = (preferRemote && !isEmptyCloudBaseline(baseline))
    ? collectLocalOnlyAdditions(
      baseline.payload,
      new Set(loadCloudConflictDetails().map((d) => `${d.entityType}:${d.itemId}`))
    )
    : [];
  let guardPages = 0;

  // 非 preferRemote 拉取未完成时落盘已拉进度：已应用数据已逐页写入 state，
  // 这里把基线/itemRevs/冲突明细与续拉游标一并落盘，下次从游标续拉推进，
  // 不再每轮重拉前 50 页卡死。brandRev/storeRev 不推进（仍为最近一次完整
  // 同步版本），游标单独存 pullCursor，避免中途 push 推进 rev 跳过未拉区间。
  // preferRemote 不落盘：半成品基线不能当完整基线（会把未拉到的云端条目
  // 判为本地删除/新增），保持原样，下次全量重拉。
  const persistPartialPullProgress = () => {
    if (preferRemote) return;
    if (allSkippedDirtyDetails.length > 0) saveCloudConflictDetails(allSkippedDirtyDetails);
    clearCloudConflictDetails(allAppliedKeys);
    saveCloudBaseline(nextBaseline, itemRevs);
    saveCloudConfig({
      syncMode: 'incremental',
      role: nextRole,
      permissions: nextPermissions,
      pullCursor: {
        brandRev: brandSinceRev,
        brandEntityType: brandSinceEntityType,
        brandItemId: brandSinceItemId,
        storeRev: storeSinceRev,
        storeEntityType: storeSinceEntityType,
        storeItemId: storeSinceItemId
      },
      pendingPush: Boolean(cfg.pendingPush) || dirtyKeys.size > 0,
      ...(totalSkippedDirty > 0 ? {
        conflictVersion: Math.max(currentBrandRev, currentStoreRev),
        lastPushError: `${totalSkippedDirty} 条记录存在并发冲突`
      } : {})
    });
  };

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
      // 中途失败同样落盘已拉进度（游标仍停在上一成功页），下次续拉
      persistPartialPullProgress();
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
    // 超过 50 页：先落盘已拉进度再返回，下次拉取从游标续拉推进；
    // preferRemote 不落盘（半成品基线不安全），下次全量重拉
    persistPartialPullProgress();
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
  let preservedLocalAdditions = 0;
  if (preferRemote) {
    applyCloudSyncPayload(nextBaseline);
    clearCloudConflictDetails();
    // 本地未同步新增合并回采用云端后的状态，不被整表替换抹掉。
    // 云端已有同 id（nextBaseline 含该条）或云端已知该条（itemRevs 有记录，
    // 含已删除墓碑）时不保留，以云端为准。保留条目不进基线，下次 diff
    // 判 dirty 并正常推送。
    localAdditions.forEach((add) => {
      const revKey = `${add.entityType}:${add.itemId}`;
      if (Object.prototype.hasOwnProperty.call(itemRevs, revKey)) return;
      const remoteArr = Array.isArray(nextBaseline[add.key]) ? nextBaseline[add.key] : [];
      const inRemote = remoteArr.some((x) => x && String(x.id) === add.itemId
        && (!add.originFilter || (x.origin === 'store' ? 'store' : 'brand') === add.originFilter));
      if (inRemote) return;
      if (!Array.isArray(state[add.key])) state[add.key] = [];
      const exists = state[add.key].some((x) => x && String(x.id) === add.itemId
        && (!add.originFilter || (x.origin === 'store' ? 'store' : 'brand') === add.originFilter));
      if (exists) return;
      state[add.key].unshift(add.item);
      preservedLocalAdditions += 1;
    });
    if (preservedLocalAdditions > 0) {
      __skipCloudAutoPush = true;
      saveState();
      __skipCloudAutoPush = false;
    }
  } else {
    if (allSkippedDirtyDetails.length > 0) saveCloudConflictDetails(allSkippedDirtyDetails);
    clearCloudConflictDetails(allAppliedKeys);
  }
  saveCloudBaseline(nextBaseline, itemRevs, undefined, { merge: !preferRemote });
  const keepPending = dirtyKeys.size > 0
    || (preservedLocalAdditions > 0 && !isCloudReadOnly());
  saveCloudConfig({
    syncMode: 'incremental',
    brandRev: currentBrandRev,
    storeRev: currentStoreRev,
    syncRev: currentStoreRev,
    dataVersion: currentStoreRev,
    pullCursor: null,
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
    skippedDirtyCount: totalSkippedDirty,
    preservedLocalAdditions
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
    // 强制覆盖只作用于已记录的冲突条目（冲突明细 entityType:itemId 集合）：
    // 其余本地变更保留 baseRev 走正常并发检查，不被一并强推覆盖云端。
    // 无冲突明细时不强制任何条目，正常推送产生的新冲突会先记录明细。
    const forceKeys = force
      ? new Set(loadCloudConflictDetails().map((d) => `${d.entityType}:${d.itemId}`))
      : new Set();
    const changes = force
      ? rawChanges.map((ch) => {
          if (!forceKeys.has(`${ch.entityType}:${ch.itemId}`)) return ch;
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
    const allAppliedKeys = new Set();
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
        allAppliedKeys.add(revKey);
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
              allAppliedKeys.add(revKey);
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
      // 先清已成功应用条目的旧明细（如强制覆盖成功的冲突项），再合并新冲突，
      // 避免已解决条目残留在明细里被下次 force 误带
      clearCloudConflictDetails(allAppliedKeys);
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


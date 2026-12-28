/**
 * versioning.js — 配方/备料 SOP 版本管理与仓库盘点记录
 * --------------------------------------------------
 * 需在 js/store.js 之前加载（sanitizeState 依赖本文件提供的 sanitize 函数与上限常量）。
 */

const MAX_REVISIONS = 20;
const MAX_STOCKTAKE_LOGS = 30;

/* ========== 配方与备料 SOP 版本管理（手动保存快照 / 查看旧版 / 一键回滚） ========== */

function formatRevisionTime() {
  const d = new Date();
  const pad = n => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

function getItemVersion(item) {
  const v = Number(item && item.version);
  return Number.isFinite(v) && v >= 1 ? Math.round(v) : 1;
}

function normalizeRevisionSource(raw) {
  if (raw === 'restore' || raw === 'import' || raw === 'ai') return raw;
  return 'manual';
}

function getRevisionSourceLabel(src) {
  switch (src) {
    case 'restore': return '回滚备份';
    case 'import': return '导入更新';
    case 'ai': return 'AI 录入';
    default: return '手动保存';
  }
}

function sanitizeRecipeRevisions(list) {
  if (!Array.isArray(list)) return [];
  return list
    .filter(r => r && typeof r === 'object')
    .slice(0, MAX_REVISIONS)
    .map(r => ({
      id: String(r.id || createId('rv')),
      version: Number.isFinite(Number(r.version)) && Number(r.version) >= 1 ? Math.round(Number(r.version)) : 1,
      savedAt: String(r.savedAt || '').trim(),
      note: String(r.note || '').trim(),
      source: normalizeRevisionSource(r.source),
      name: String(r.name || '').trim(),
      category: String(r.category || '').trim(),
      size: String(r.size || '中杯').trim(),
      ingredients: String(r.ingredients || ''),
      steps: String(r.steps || ''),
      variants: Array.isArray(r.variants)
        ? r.variants
            .filter(v => v && String(v.size || '').trim())
            .map(v => ({
              size: String(v.size || '').trim(),
              ingredients: String(v.ingredients || ''),
              steps: String(v.steps || '')
            }))
        : []
    }));
}

function sanitizeSopRevisions(list) {
  if (!Array.isArray(list)) return [];
  return list
    .filter(r => r && typeof r === 'object')
    .slice(0, MAX_REVISIONS)
    .map(r => ({
      id: String(r.id || createId('sv')),
      version: Number.isFinite(Number(r.version)) && Number(r.version) >= 1 ? Math.round(Number(r.version)) : 1,
      savedAt: String(r.savedAt || '').trim(),
      note: String(r.note || '').trim(),
      source: normalizeRevisionSource(r.source),
      title: String(r.title || '').trim(),
      category: String(r.category || '').trim(),
      storage: String(r.storage || '').trim(),
      shelfLife: String(r.shelfLife || '').trim(),
      vessel: String(r.vessel || '').trim(),
      utensils: String(r.utensils || '').trim(),
      summary: String(r.summary || '').trim(),
      content: String(r.content || '').trim(),
      tips: String(r.tips || '').trim(),
      yieldInfo: String(r.yieldInfo || '').trim(),
      variants: Array.isArray(r.variants)
        ? r.variants
            .filter(v => v && String(v.size || '').trim())
            .map(v => ({
              size: String(v.size || '').trim(),
              ingredients: String(v.ingredients || ''),
              yieldInfo: String(v.yieldInfo || '')
            }))
        : []
    }));
}

function normalizeEntityName(raw) {
  let s = String(raw || '');
  if (typeof s.normalize === 'function') {
    s = s.normalize('NFKC');
  }
  return s
    .replace(/[\u200B-\u200D\uFEFF]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .toLowerCase();
}

function normalizeMultilineText(raw) {
  return String(raw || '').replace(/\r\n?/g, '\n').trim();
}

function isIncomingLikelyOlder(existing, incoming) {
  if (!existing || !incoming) return false;
  const exVer = Number(existing.version);
  const inVer = Number(incoming.version);
  if (Number.isFinite(exVer) && Number.isFinite(inVer) && exVer >= 1 && inVer >= 1 && inVer < exVer) {
    return true;
  }
  const exDate = String(existing.updatedAt || '').trim();
  const inDate = String(incoming.updatedAt || '').trim();
  if (exDate && inDate && inDate < exDate) {
    return true;
  }
  return false;
}

function findRecipeByName(recipes, rawName, excludeId) {
  const key = normalizeEntityName(rawName);
  if (!key || !Array.isArray(recipes)) return null;
  return recipes.find(r => r && r.id !== excludeId && normalizeEntityName(r.name) === key) || null;
}

function findSopByTitle(docs, rawTitle, excludeId) {
  const key = normalizeEntityName(rawTitle);
  if (!key || !Array.isArray(docs)) return null;
  return docs.find(d => d && d.id !== excludeId && normalizeEntityName(d.title) === key) || null;
}

function isSameRecipeContent(a, b) {
  if (!a || !b) return false;
  if (normalizeEntityName(a.category) !== normalizeEntityName(b.category)) return false;
  const normVars = (item) => getRecipeVariants(item)
    .map(v => ({
      size: normalizeMultilineText(v.size),
      sizeKey: normalizeEntityName(v.size),
      ingredients: normalizeMultilineText(v.ingredients),
      steps: normalizeMultilineText(v.steps)
    }))
    .sort((x, y) => x.sizeKey.localeCompare(y.sizeKey) || x.ingredients.localeCompare(y.ingredients))
    .map(({ size, ingredients, steps }) => ({ size, ingredients, steps }));
  return JSON.stringify(normVars(a)) === JSON.stringify(normVars(b));
}

function isSameSopContent(a, b) {
  if (!a || !b) return false;
  if (normalizeEntityName(a.category) !== normalizeEntityName(b.category)) return false;
  const fields = ['storage', 'shelfLife', 'vessel', 'utensils', 'summary', 'content', 'tips', 'yieldInfo'];
  for (const f of fields) {
    if (normalizeMultilineText(a[f]) !== normalizeMultilineText(b[f])) return false;
  }
  const normVars = (item) => (Array.isArray(item.variants) ? item.variants : [])
    .map(v => ({
      size: normalizeMultilineText(v.size),
      sizeKey: normalizeEntityName(v.size),
      ingredients: normalizeMultilineText(v.ingredients),
      yieldInfo: normalizeMultilineText(v.yieldInfo)
    }))
    .sort((x, y) => x.sizeKey.localeCompare(y.sizeKey) || x.ingredients.localeCompare(y.ingredients))
    .map(({ size, ingredients, yieldInfo }) => ({ size, ingredients, yieldInfo }));
  return JSON.stringify(normVars(a)) === JSON.stringify(normVars(b));
}

function applyRecipeNewVersionToObject(target, payload, note, source) {
  if (!target) return null;
  const curVer = getItemVersion(target);
  const trimmedNote = String(note || '').trim();
  const snap = {
    id: createId('rv'),
    version: curVer,
    savedAt: formatRevisionTime(),
    note: trimmedNote || `保存 v${curVer + 1} 前快照`,
    source: normalizeRevisionSource(source),
    name: target.name,
    category: target.category,
    size: target.size,
    ingredients: target.ingredients,
    steps: target.steps,
    variants: getRecipeVariants(target).map(v => ({ size: v.size, ingredients: v.ingredients, steps: v.steps }))
  };
  const history = [snap, ...(Array.isArray(target.revisions) ? target.revisions : [])].slice(0, MAX_REVISIONS);
  const nextVars = (Array.isArray(payload.variants) && payload.variants.length > 0)
    ? payload.variants.map(v => ({
        size: String(v.size || '').trim() || '中杯',
        ingredients: String(v.ingredients || ''),
        steps: String(v.steps || '')
      }))
    : getRecipeVariants(payload).map(v => ({ size: v.size, ingredients: v.ingredients, steps: v.steps }));
  target.name = String(payload.name || target.name).trim() || target.name;
  target.category = String(payload.category || target.category).trim() || target.category;
  target.favorite = Boolean(payload.favorite);
  if (typeof payload.isNew === 'boolean') {
    target.isNew = payload.isNew;
    if (payload.isNew) {
      const rawUntil = String(payload.newUntil || '').trim().slice(0, 10);
      target.newUntil = (rawUntil && rawUntil >= offsetDate(0)) ? rawUntil : offsetDate(30);
    } else {
      target.newUntil = '';
    }
  }
  target.size = nextVars[0].size;
  target.ingredients = nextVars[0].ingredients;
  target.steps = nextVars[0].steps;
  target.variants = nextVars;
  target.version = curVer + 1;
  target.revisions = history;
  return curVer + 1;
}

function saveRecipeNewVersion(recipeId, payload, note, source) {
  const target = state.recipes.find(r => r.id === recipeId);
  return applyRecipeNewVersionToObject(target, payload, note, source);
}

function restoreRecipeRevision(recipeId, revId) {
  const target = state.recipes.find(r => r.id === recipeId);
  if (!target) return null;
  const history = Array.isArray(target.revisions) ? target.revisions : [];
  const rev = history.find(x => x.id === revId);
  if (!rev) return null;
  const curVer = getItemVersion(target);
  const backup = {
    id: createId('rv'),
    version: curVer,
    savedAt: formatRevisionTime(),
    note: `回滚至 v${rev.version} 前备份`,
    source: 'restore',
    name: target.name,
    category: target.category,
    size: target.size,
    ingredients: target.ingredients,
    steps: target.steps,
    variants: getRecipeVariants(target).map(v => ({ size: v.size, ingredients: v.ingredients, steps: v.steps }))
  };
  target.name = rev.name || target.name;
  target.category = rev.category || target.category;
  target.size = rev.size || (rev.variants[0] && rev.variants[0].size) || target.size;
  target.ingredients = rev.ingredients;
  target.steps = rev.steps;
  target.variants = (Array.isArray(rev.variants) && rev.variants.length > 0)
    ? rev.variants.map(v => ({ size: v.size, ingredients: v.ingredients, steps: v.steps }))
    : [{ size: target.size, ingredients: target.ingredients, steps: target.steps }];
  target.version = curVer + 1;
  target.revisions = [backup, ...history].slice(0, MAX_REVISIONS);
  return { restoredFrom: rev.version, nextVersion: curVer + 1 };
}

function applySopNewVersionToObject(target, payload, note, source) {
  if (!target) return null;
  const curVer = getItemVersion(target);
  const trimmedNote = String(note || '').trim();
  const snap = {
    id: createId('sv'),
    version: curVer,
    savedAt: formatRevisionTime(),
    note: trimmedNote || `保存 v${curVer + 1} 前快照`,
    source: normalizeRevisionSource(source),
    title: target.title,
    category: target.category,
    storage: target.storage || '',
    shelfLife: target.shelfLife || '',
    vessel: target.vessel || '',
    utensils: target.utensils || '',
    summary: target.summary || '',
    content: target.content || '',
    tips: target.tips || '',
    yieldInfo: target.yieldInfo || '',
    variants: Array.isArray(target.variants) ? target.variants.map(v => ({ size: v.size, ingredients: v.ingredients, yieldInfo: v.yieldInfo })) : []
  };
  const history = [snap, ...(Array.isArray(target.revisions) ? target.revisions : [])].slice(0, MAX_REVISIONS);
  const nextVars = Array.isArray(payload.variants)
    ? payload.variants
        .filter(v => v && String(v.size || '').trim())
        .map(v => ({
          size: String(v.size || '').trim(),
          ingredients: String(v.ingredients || '').trim(),
          yieldInfo: String(v.yieldInfo || '').trim()
        }))
    : [];
  // 白名单字段赋值，严禁覆盖 target.id 或外部注入 version/revisions
  target.title = String(payload.title || target.title).trim() || target.title;
  target.category = String(payload.category || target.category).trim() || target.category;
  target.storage = String(payload.storage || '').trim();
  target.shelfLife = String(payload.shelfLife || '').trim();
  target.vessel = String(payload.vessel || '').trim();
  target.utensils = String(payload.utensils || '').trim();
  target.summary = String(payload.summary || '').trim();
  target.content = String(payload.content || '').trim();
  target.tips = String(payload.tips || '').trim();
  target.yieldInfo = String(payload.yieldInfo || '').trim();
  target.variants = nextVars;
  target.updatedAt = offsetDate(0);
  target.version = curVer + 1;
  target.revisions = history;
  return curVer + 1;
}

function saveSopNewVersion(docId, payload, note, source) {
  const target = getSopDocs().find(d => d.id === docId);
  return applySopNewVersionToObject(target, payload, note, source);
}

function restoreSopRevision(docId, revId) {
  const target = getSopDocs().find(d => d.id === docId);
  if (!target) return null;
  const history = Array.isArray(target.revisions) ? target.revisions : [];
  const rev = history.find(x => x.id === revId);
  if (!rev) return null;
  const curVer = getItemVersion(target);
  const backup = {
    id: createId('sv'),
    version: curVer,
    savedAt: formatRevisionTime(),
    note: `回滚至 v${rev.version} 前备份`,
    source: 'restore',
    title: target.title,
    category: target.category,
    storage: target.storage || '',
    shelfLife: target.shelfLife || '',
    vessel: target.vessel || '',
    utensils: target.utensils || '',
    summary: target.summary || '',
    content: target.content || '',
    tips: target.tips || '',
    yieldInfo: target.yieldInfo || '',
    variants: Array.isArray(target.variants) ? target.variants.map(v => ({ size: v.size, ingredients: v.ingredients, yieldInfo: v.yieldInfo })) : []
  };
  target.title = rev.title || target.title;
  target.category = rev.category || target.category;
  target.storage = rev.storage || '';
  target.shelfLife = rev.shelfLife || '';
  target.vessel = rev.vessel || '';
  target.utensils = rev.utensils || '';
  target.summary = rev.summary || '';
  target.content = rev.content || '';
  target.tips = rev.tips || '';
  target.yieldInfo = rev.yieldInfo || '';
  target.variants = Array.isArray(rev.variants) ? rev.variants.map(v => ({ size: v.size, ingredients: v.ingredients, yieldInfo: v.yieldInfo })) : [];
  target.updatedAt = offsetDate(0);
  target.version = curVer + 1;
  target.revisions = [backup, ...history].slice(0, MAX_REVISIONS);
  return { restoredFrom: rev.version, nextVersion: curVer + 1 };
}

/* ========== 仓库盘点记录（上限 30 条） ========== */

function sanitizeStocktakeLogs(list) {
  if (!Array.isArray(list)) return [];
  return list
    .filter(rec => rec && typeof rec === 'object')
    .slice(0, MAX_STOCKTAKE_LOGS)
    .map(rec => ({
      id: String(rec.id || createId('st')),
      savedAt: String(rec.savedAt || '').trim(),
      scopeLabel: String(rec.scopeLabel || '全部原料').trim(),
      total: Math.max(0, Math.round(Number(rec.total) || 0)),
      counted: Math.max(0, Math.round(Number(rec.counted) || 0)),
      diffCount: Math.max(0, Math.round(Number(rec.diffCount) || 0)),
      gainCount: Math.max(0, Math.round(Number(rec.gainCount) || 0)),
      lossCount: Math.max(0, Math.round(Number(rec.lossCount) || 0)),
      diffs: Array.isArray(rec.diffs)
        ? rec.diffs
            .filter(d => d && typeof d === 'object' && String(d.name || '').trim())
            .map(d => ({
              name: String(d.name || '').trim(),
              category: String(d.category || '').trim(),
              unit: String(d.unit || '').trim(),
              bookQty: Number.isFinite(Number(d.bookQty)) ? Math.round(Number(d.bookQty) * 100) / 100 : 0,
              actualQty: Number.isFinite(Number(d.actualQty)) ? Math.round(Number(d.actualQty) * 100) / 100 : 0,
              diffQty: Number.isFinite(Number(d.diffQty)) ? Math.round(Number(d.diffQty) * 100) / 100 : 0
            }))
        : []
    }));
}

function getStocktakeLogs() {
  if (!Array.isArray(state.stocktakeLogs)) state.stocktakeLogs = [];
  return state.stocktakeLogs;
}

function addStocktakeLog(record) {
  const logs = getStocktakeLogs();
  logs.unshift(record);
  if (logs.length > MAX_STOCKTAKE_LOGS) {
    logs.length = MAX_STOCKTAKE_LOGS;
  }
  state.stocktakeLogs = logs;
}

function deleteStocktakeLog(id) {
  state.stocktakeLogs = getStocktakeLogs().filter(r => r.id !== id);
}

function buildStocktakeLogReportText(rec) {
  if (!rec) return '';
  const lines = [
    `仓库盘点报告（${rec.savedAt || ''}）`,
    `范围：${rec.scopeLabel || '全部原料'}`,
    `已核对：${rec.counted}/${rec.total} 项 · 有差异：${rec.diffCount} 项（盘盈 ${rec.gainCount} / 盘亏 ${rec.lossCount}）`
  ];
  const diffs = Array.isArray(rec.diffs) ? rec.diffs : [];
  if (diffs.length > 0) {
    lines.push('', '差异明细：');
    diffs.forEach(d => {
      const sign = d.diffQty > 0 ? `+${d.diffQty}` : String(d.diffQty);
      lines.push(`• ${d.name}：账面 ${d.bookQty}${d.unit} → 实盘 ${d.actualQty}${d.unit}（${sign}）`);
    });
  } else if (rec.counted > 0) {
    lines.push('', '所有已核对原料均账实相符。');
  }
  return lines.join('\n');
}

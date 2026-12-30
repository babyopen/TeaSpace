/**
 * data.js — 数据结构、初始示例数据与日期工具
 * --------------------------------------------------
 * 字段命名严格对齐 iOS (Models.swift) 与 Android (ShopModels.kt)：
 *   recipes:   Recipe[]  （支持可选 variants: CupVariant[] 及 favorite 收藏状态）
 *   inventory: InventoryItem[]
 *   batches:   ExpiryBatch[]
 *   sopDocs:   SopDoc[]  （门店 SOP 知识库文档）
 *   account:   AccountInfo
 *   settings:  AppSettings
 */

const STORAGE_KEY = 'teaspace_manager_v1';

// 旧版存储键（茶铺管家时期），仅用于一次性数据迁移，迁移后不再写入
const LEGACY_STORAGE_KEYS = ['milktea_manager_v1'];

const BG_STORAGE_KEY = 'teaspace_manager_bg_v1';

const LEGACY_BG_STORAGE_KEYS = ['milktea_manager_bg_v1'];

const APP_VERSION = '3.26.5';

const APP_BUILD_DATE = '2026-12-30';

const DEFAULT_RECIPE_CATEGORIES = ['奶茶系列', '鲜奶系列', '果茶系列', '纯茶奶盖', '季节限定'];

const DEFAULT_INVENTORY_CATEGORIES = ['乳制品', '茶叶', '小料', '果酱', '包材', '糖浆'];

// DEFAULT_SOP_CATEGORIES 与 DEFAULT_BEILIAO_DOCS 已拆分至 js/beiliao-data.js

const CUP_SIZE_PRESETS = ['中杯', '大杯', '霸王杯'];

const DEFAULT_INGREDIENT_SNIPPETS = ['冰沙版：', '去冰版：', '常温版：', '热饮版：'];

const DEFAULT_STEP_SNIPPETS = ['冰饮：', '去冰：', '常温：', '热饮：', '注：'];

function offsetDate(days) {
  const d = new Date();
  d.setHours(0, 0, 0, 0);
  d.setDate(d.getDate() + days);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function formatDateTime(d) {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  const hh = String(d.getHours()).padStart(2, '0');
  const mm = String(d.getMinutes()).padStart(2, '0');
  return `${y}-${m}-${day} ${hh}:${mm}`;
}

function getDaysLeft(dateStr) {
  if (!dateStr || typeof dateStr !== 'string') return null;
  const datePart = dateStr.trim().slice(0, 10);
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  const target = new Date(datePart + 'T00:00:00');
  if (Number.isNaN(target.getTime())) return null;
  return Math.round((target - today) / (1000 * 60 * 60 * 24));
}

function parseExpiryTarget(batch) {
  if (!batch) return null;
  const raw = String(batch.expiryDate || '').trim();
  if (!raw) return null;
  const datePart = raw.slice(0, 10);
  if (batch.expiryMode === 'closing') {
    const dt = new Date(datePart + 'T23:59:59');
    return Number.isNaN(dt.getTime()) ? null : dt;
  }
  const timeMatch = raw.match(/^\d{4}-\d{2}-\d{2}[ T](\d{2}:\d{2})(?::(\d{2}))?$/);
  if (timeMatch) {
    const sec = timeMatch[2] || '00';
    const dt = new Date(`${datePart}T${timeMatch[1]}:${sec}`);
    return Number.isNaN(dt.getTime()) ? null : dt;
  }
  const dt = new Date(datePart + 'T23:59:59');
  return Number.isNaN(dt.getTime()) ? null : dt;
}

function computeExpiryFromShelfLife(mode, value, unit) {
  const safeMode = mode === 'closing' ? 'closing' : 'duration';
  if (safeMode === 'closing') {
    const todayStr = offsetDate(0);
    return {
      expiryMode: 'closing',
      shelfLifeValue: null,
      shelfLifeUnit: null,
      expiryDate: todayStr,
      display: `当天打烊（${todayStr}）`
    };
  }
  const safeUnit = unit === 'minute' || unit === 'hour' || unit === 'day' ? unit : 'hour';
  const safeVal = Math.max(1, Math.round(Number(value) || 1));
  const now = new Date();
  if (safeUnit === 'minute') {
    now.setMinutes(now.getMinutes() + safeVal);
    const dtStr = formatDateTime(now);
    return {
      expiryMode: 'duration',
      shelfLifeValue: safeVal,
      shelfLifeUnit: 'minute',
      expiryDate: dtStr,
      display: dtStr
    };
  }
  if (safeUnit === 'hour') {
    now.setHours(now.getHours() + safeVal);
    const dtStr = formatDateTime(now);
    return {
      expiryMode: 'duration',
      shelfLifeValue: safeVal,
      shelfLifeUnit: 'hour',
      expiryDate: dtStr,
      display: dtStr
    };
  }
  now.setDate(now.getDate() + safeVal);
  const dtStr = formatDateTime(now);
  return {
    expiryMode: 'duration',
    shelfLifeValue: safeVal,
    shelfLifeUnit: 'day',
    expiryDate: dtStr,
    display: dtStr
  };
}

function formatWarnThreshold(minutesInput) {
  const mins = Math.max(1, Math.round(Number(minutesInput) || 60));
  if (mins < 60) return `${mins} 分钟`;
  const hrs = Math.floor(mins / 60);
  const rem = mins % 60;
  return rem > 0 ? `${hrs} 小时 ${rem} 分钟` : `${hrs} 小时`;
}

function getExpiryInfo(batch, warnMinutesInput) {
  const warnMinutes = Number.isFinite(Number(warnMinutesInput)) && Number(warnMinutesInput) >= 1 ? Math.round(Number(warnMinutesInput)) : 60;
  const warnMs = warnMinutes * 60000;
  const raw = String((batch && batch.expiryDate) || '').trim();
  const isClosing = Boolean(batch && batch.expiryMode === 'closing');
  const hasTime = /^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}/.test(raw);
  const target = parseExpiryTarget(batch);
  if (!target) {
    return {
      msLeft: null,
      daysLeft: null,
      status: 'invalid',
      badgeText: '日期异常',
      badgeCls: 'status-muted',
      displayExpiry: raw || '未设置',
      labelExpiry: raw || '未设置'
    };
  }
  const now = new Date();
  const msLeft = target.getTime() - now.getTime();
  const daysLeft = getDaysLeft(raw);
  const datePart = raw.slice(0, 10);
  const displayExpiry = isClosing ? `当天打烊（${datePart}）` : raw;
  const labelExpiry = isClosing ? `当天打烊(${datePart})` : raw;

  if (msLeft < 0) {
    const absMin = Math.max(1, Math.floor(Math.abs(msLeft) / 60000));
    let badgeText = `已过期 ${Math.max(1, Math.abs(daysLeft || 0))} 天`;
    if (hasTime && absMin < 60) {
      badgeText = `已过期 ${absMin} 分钟`;
    } else if (hasTime && absMin < 1440) {
      badgeText = `已过期 ${Math.floor(absMin / 60)} 小时`;
    } else if (daysLeft === 0) {
      badgeText = isClosing ? '已打烊过期' : '已过期';
    }
    return { msLeft, daysLeft, status: 'expired', badgeText, badgeCls: 'status-danger', displayExpiry, labelExpiry };
  }

  const minsLeft = Math.max(1, Math.ceil(msLeft / 60000));
  const isSoon = msLeft <= warnMs;
  const badgeCls = isSoon ? 'status-warning' : 'status-ok';

  if (isClosing && daysLeft === 0) {
    const badgeText = isSoon && minsLeft < 60
      ? `打烊剩 ${minsLeft} 分钟`
      : '当天打烊';
    return { msLeft, daysLeft, status: isSoon ? 'soon' : 'ok', badgeText, badgeCls, displayExpiry, labelExpiry };
  }

  if (hasTime) {
    if (minsLeft < 60) {
      return { msLeft, daysLeft, status: isSoon ? 'soon' : 'ok', badgeText: `剩 ${minsLeft} 分钟`, badgeCls, displayExpiry, labelExpiry };
    }
    if (minsLeft < 1440) {
      const hrs = Math.floor(minsLeft / 60);
      const remMins = minsLeft % 60;
      const badgeText = remMins > 0 ? `剩 ${hrs} 小时 ${remMins} 分` : `剩 ${hrs} 小时`;
      return { msLeft, daysLeft, status: isSoon ? 'soon' : 'ok', badgeText, badgeCls, displayExpiry, labelExpiry };
    }
  }

  if (daysLeft !== null && daysLeft === 0) {
    return { msLeft, daysLeft, status: isSoon ? 'soon' : 'ok', badgeText: '今天到期', badgeCls, displayExpiry, labelExpiry };
  }
  return { msLeft, daysLeft, status: isSoon ? 'soon' : 'ok', badgeText: `剩 ${daysLeft} 天`, badgeCls, displayExpiry, labelExpiry };
}

function createId(prefix = 'id') {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return `${prefix}_${crypto.randomUUID()}`;
  }
  return `${prefix}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
}

const DEFAULT_STATE = {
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
    expiryWarningMinutes: 60,
    expiryWarningDays: 2,
    hiddenBrandRecipeIds: [],
    hiddenBrandSopIds: [],
    ambientAnim: true,
    themeMode: 'auto',
    accentColor: '',
    customBg: '',
    recipeCategories: ['奶茶系列', '鲜奶系列', '果茶系列', '纯茶奶盖', '季节限定'],
    inventoryCategories: ['乳制品', '茶叶', '小料', '果酱', '包材', '糖浆'],
    prepCategories: [...DEFAULT_SOP_CATEGORIES],
    ingredientSnippets: [...DEFAULT_INGREDIENT_SNIPPETS],
    stepSnippets: [...DEFAULT_STEP_SNIPPETS],
    printer: {
      enabled: false,
      region: 'cn',
      apiUrl: 'https://api.feieyun.cn/Api/Open/',
      user: '',
      ukey: '',
      sn: '',
      paperWidth: 40,
      paperHeight: 30,
      direction: 1,
      copies: 1
    },
    ai: {
      enabled: false,
      replyMode: 'auto',
      provider: 'gemini',
      apiUrl: 'https://generativelanguage.googleapis.com/v1beta/models',
      apiKey: '',
      model: 'gemini-2.5-flash'
    }
  }
};

function isRecipeNew(recipe, todayStr) {
  if (!recipe || typeof recipe !== 'object') return false;
  if (recipe.category === '饮品上新') return true;
  if (recipe.isNew !== true) return false;
  const until = String(recipe.newUntil || '').trim().slice(0, 10);
  if (!until) return true;
  const today = todayStr || offsetDate(0);
  return until >= today;
}

const FILTER_OPTIONS = {
  recipes: ['全部', '收藏', '上新', '奶茶系列', '鲜奶系列', '果茶系列', '纯茶奶盖', '季节限定'],
  inventory: ['全部', '仅看缺货', '乳制品', '茶叶', '小料', '果酱', '包材', '糖浆'],
  expiry: ['全部', '已过期', '临期', '正常'],
  kb: ['全部', ...DEFAULT_SOP_CATEGORIES]
};

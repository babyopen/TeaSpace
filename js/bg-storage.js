/**
 * bg-storage.js — 自定义背景图存储适配层（按门店 storeId 隔离 IndexedDB + localStorage 轻量首屏缓存）
 * --------------------------------------------------
 * 需在 js/store.js 之前加载。
 */

const BG_DB_NAME = 'teaspace_assets_db';
const BG_DB_STORE = 'assets';
const BG_DB_KEY = 'customBg';
const BG_ACTIVE_STORE_KEY = 'teaspace_active_store_id_v1';

// 旧版 IndexedDB 库名（茶铺管家时期），仅用于读取兜底，不做破坏性清空
const LEGACY_BG_DB_NAMES = ['chapu_assets_db'];

function sanitizeBgStoreId(storeId) {
  const clean = String(storeId || '').trim().replace(/[^A-Za-z0-9_-]/g, '_');
  return clean || 'guest';
}

function getCurrentBgStoreId() {
  if (typeof getActiveStoreId === 'function') {
    return sanitizeBgStoreId(getActiveStoreId());
  }
  try {
    return sanitizeBgStoreId(localStorage.getItem(BG_ACTIVE_STORE_KEY) || 'guest');
  } catch (e) {
    return 'guest';
  }
}

function getBgDbKey(storeId) {
  return `${BG_DB_KEY}:${sanitizeBgStoreId(storeId || getCurrentBgStoreId())}`;
}

function getBgLocalKey(storeId) {
  return `teaspace_bg_${sanitizeBgStoreId(storeId || getCurrentBgStoreId())}_v1`;
}

function openBgDb(dbName) {
  return new Promise((resolve, reject) => {
    if (typeof indexedDB === 'undefined') {
      reject(new Error('IndexedDB unavailable'));
      return;
    }
    try {
      const req = indexedDB.open(dbName || BG_DB_NAME, 1);
      req.onupgradeneeded = () => {
        const db = req.result;
        if (!db.objectStoreNames.contains(BG_DB_STORE)) {
          db.createObjectStore(BG_DB_STORE);
        }
      };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error || new Error('IndexedDB open failed'));
    } catch (err) {
      reject(err);
    }
  });
}

function writeCustomBgToIDB(dataUrl, dbName, storeId) {
  const key = dbName && dbName !== BG_DB_NAME ? BG_DB_KEY : getBgDbKey(storeId);
  return openBgDb(dbName || BG_DB_NAME).then(db => new Promise((resolve, reject) => {
    try {
      const tx = db.transaction(BG_DB_STORE, 'readwrite');
      const store = tx.objectStore(BG_DB_STORE);
      if (dataUrl) {
        store.put(dataUrl, key);
      } else {
        store.delete(key);
      }
      tx.oncomplete = () => {
        db.close();
        resolve(true);
      };
      tx.onerror = () => {
        db.close();
        reject(tx.error || new Error('IndexedDB write failed'));
      };
    } catch (err) {
      db.close();
      reject(err);
    }
  }));
}

function clearLegacyCustomBgStorage() {
  // 仅清理旧版全局背景键；保留其他门店沙盒不受影响
  const keys = [];
  if (typeof BG_STORAGE_KEY !== 'undefined' && BG_STORAGE_KEY) {
    keys.push(BG_STORAGE_KEY);
  }
  for (const legacyKey of LEGACY_BG_STORAGE_KEYS || []) {
    if (legacyKey && !keys.includes(legacyKey)) {
      keys.push(legacyKey);
    }
  }
  for (const key of keys) {
    try {
      localStorage.removeItem(key);
    } catch (e) {}
  }
}

function readCustomBgFromIDB(storeId) {
  const sid = sanitizeBgStoreId(storeId || getCurrentBgStoreId());
  if (typeof state !== 'undefined' && state && state.settings && state.settings.customBgCleared) {
    return Promise.resolve('');
  }
  const readKeyFrom = (dbName, key) => new Promise((resolve, reject) => {
    openBgDb(dbName).then(db => new Promise((res, rej) => {
      try {
        const tx = db.transaction(BG_DB_STORE, 'readonly');
        const req = tx.objectStore(BG_DB_STORE).get(key);
        req.onsuccess = () => {
          db.close();
          res(sanitizeAvatarDataUrl(req.result));
        };
        req.onerror = () => {
          db.close();
          rej(req.error || new Error('IndexedDB read failed'));
        };
      } catch (err) {
        db.close();
        rej(err);
      }
    })).then(resolve, reject);
  });

  return readKeyFrom(BG_DB_NAME, getBgDbKey(sid)).then(result => {
    if (result) return result;
    // 仅 guest 沙盒允许只读兜底旧版全局背景图，避免新门店串用旧门店背景
    if (sid !== 'guest') return '';
    return readKeyFrom(BG_DB_NAME, BG_DB_KEY).catch(() => '').then(legacyCurrent => {
      if (legacyCurrent) return legacyCurrent;
      const legacyNames = LEGACY_BG_DB_NAMES || [];
      let chain = Promise.resolve('');
      for (const legacyName of legacyNames) {
        if (!legacyName || legacyName === BG_DB_NAME) continue;
        chain = chain.then(prev => (prev ? prev : readKeyFrom(legacyName, BG_DB_KEY).catch(() => '')));
      }
      return chain;
    });
  });
}

function readCustomBgFromLocalStorage(storeId) {
  const sid = sanitizeBgStoreId(storeId || getCurrentBgStoreId());
  const scopedKey = getBgLocalKey(sid);
  try {
    const scoped = sanitizeAvatarDataUrl(localStorage.getItem(scopedKey));
    if (scoped) return scoped;
    if (sid !== 'guest') return '';
    const current = sanitizeAvatarDataUrl(localStorage.getItem(BG_STORAGE_KEY));
    if (current) return current;
    for (const legacyKey of LEGACY_BG_STORAGE_KEYS || []) {
      if (!legacyKey || legacyKey === BG_STORAGE_KEY) continue;
      const legacy = sanitizeAvatarDataUrl(localStorage.getItem(legacyKey));
      if (legacy) return legacy;
    }
    return '';
  } catch (e) {
    console.warn('[teaspace] 读取背景图缓存失败:', e);
    return '';
  }
}

function saveCustomBg(dataUrl, storeId) {
  const sid = sanitizeBgStoreId(storeId || getCurrentBgStoreId());
  const scopedKey = getBgLocalKey(sid);
  const safe = sanitizeAvatarDataUrl(dataUrl);
  if (sid === 'guest') {
    clearLegacyCustomBgStorage();
  }
  let lsOk = false;
  try {
    if (safe && safe.length <= 1.2 * 1024 * 1024) {
      localStorage.setItem(scopedKey, safe);
      lsOk = localStorage.getItem(scopedKey) === safe;
    } else {
      localStorage.removeItem(scopedKey);
      lsOk = !safe;
    }
  } catch (e) {
    console.warn('[teaspace] 背景图同步缓存写入 localStorage 跳过:', e);
  }
  return writeCustomBgToIDB(safe, BG_DB_NAME, sid)
    .then(() => ({ ok: true, localStorageOk: lsOk, idbOk: true }))
    .catch((err) => {
      console.warn('[teaspace] 背景图写入 IndexedDB 失败:', err);
      return { ok: lsOk, localStorageOk: lsOk, idbOk: false };
    });
}

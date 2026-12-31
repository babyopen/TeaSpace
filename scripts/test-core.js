/* eslint-disable no-console */
/**
 * test-core.js — Tea Space 核心纯函数单元测试（零依赖，兼容 Node.js 与 macOS JavaScriptCore `jsc`）
 * 用法：
 *   Node: node scripts/test-core.js
 *   macOS: /System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc scripts/test-core.js
 */

(function runTests() {
  const isNode = typeof require === 'function' && typeof process !== 'undefined';

  function loadSource(relPath) {
    if (isNode) {
      const fs = require('node:fs');
      const path = require('node:path');
      return fs.readFileSync(path.join(process.cwd(), relPath), 'utf8');
    }
    if (typeof read === 'function') {
      return read(relPath);
    }
    throw new Error('No file reader available in this JS runtime');
  }

  const mockStorage = new Map();
  const g = typeof globalThis !== 'undefined' ? globalThis : this;
  if (!g.localStorage || typeof g.localStorage.getItem !== 'function') {
    const stubStorage = {
      getItem: (k) => (mockStorage.has(k) ? mockStorage.get(k) : null),
      setItem: (k, v) => mockStorage.set(k, String(v)),
      removeItem: (k) => mockStorage.delete(k)
    };
    try {
      Object.defineProperty(g, 'localStorage', {
        value: stubStorage,
        configurable: true,
        writable: true
      });
    } catch (_) {
      g.localStorage = stubStorage;
    }
  }
  if (!g.window) g.window = g;
  if (!g.console) g.console = { log: print, warn: print, error: print };

  // modal-submit.js 顶层绑定 DOM 事件，无法整文件载入测试环境；
  // 仅抽取其中的纯函数 sanitizeQtyInput（数量表单校验）原文参与测试，抽不到则跳过其断言。
  function loadQtySanitizerSource() {
    try {
      const src = loadSource('js/modal-submit.js');
      const m = src.match(/function sanitizeQtyInput\(value\) \{[\s\S]*?\n\}/);
      return m ? m[0] : '';
    } catch (_) {
      return '';
    }
  }

  // Concatenate core files + test suite in one shared lexical scope (works identically in jsc and Node)
  const combinedSource = [
    loadSource('js/beiliao-data.js'),
    loadSource('js/data.js'),
    loadSource('js/printer.js'),
    loadSource('js/ai-core.js'),
    loadSource('js/bg-storage.js'),
    loadSource('js/versioning.js'),
    loadSource('js/store.js'),
    loadSource('js/cloud-sync.js'),
    loadSource('js/cloud-sync-engine.js'),
    loadSource('js/cloud-sync-ui.js'),
    loadSource('js/ota.js'),
    loadQtySanitizerSource(),
    `
    let passed = 0;
    let failed = 0;

    function test(name, fn) {
      try {
        fn();
        passed += 1;
        console.log('PASS  ' + name);
      } catch (err) {
        failed += 1;
        console.error('FAIL  ' + name + ': ' + (err && err.message ? err.message : err));
      }
    }

    function assertEq(actual, expected, msg) {
      if (actual !== expected) {
        throw new Error((msg || 'mismatch') + ' (expected=' + JSON.stringify(expected) + ', actual=' + JSON.stringify(actual) + ')');
      }
    }

    function assertTrue(cond, msg) {
      if (!cond) throw new Error(msg || 'expected condition to be true');
    }

    test('offsetDate returns YYYY-MM-DD and getDaysLeft matches offset', () => {
      const today = offsetDate(0);
      const plus3 = offsetDate(3);
      const minus2 = offsetDate(-2);
      assertTrue(/^\\d{4}-\\d{2}-\\d{2}$/.test(today), 'today format');
      assertEq(getDaysLeft(today), 0, 'today daysLeft');
      assertEq(getDaysLeft(plus3), 3, 'plus3 daysLeft');
      assertEq(getDaysLeft(minus2), -2, 'minus2 daysLeft');
    });

    test('computeExpiryFromShelfLife handles minute/hour/day/closing', () => {
      const m = computeExpiryFromShelfLife('duration', 30, 'minute');
      assertEq(m.expiryMode, 'duration', 'minute mode');
      assertEq(m.shelfLifeUnit, 'minute', 'minute unit');
      assertEq(m.shelfLifeValue, 30, 'minute value');
      assertTrue(/^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}$/.test(m.expiryDate), 'minute format');

      const h = computeExpiryFromShelfLife('duration', 4, 'hour');
      assertEq(h.shelfLifeUnit, 'hour', 'hour unit');
      assertTrue(/^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}$/.test(h.expiryDate), 'hour format');

      const d = computeExpiryFromShelfLife('duration', 5, 'day');
      assertEq(d.shelfLifeUnit, 'day', 'day unit');
      assertTrue(/^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}$/.test(d.expiryDate), 'day format keeps time');

      const c = computeExpiryFromShelfLife('closing', 99, 'hour');
      assertEq(c.expiryMode, 'closing', 'closing mode');
      assertEq(c.expiryDate, offsetDate(0), 'closing date');
      assertEq(c.shelfLifeValue, null, 'closing null value');
    });

    test('formatWarnThreshold formats minutes and hours cleanly', () => {
      assertEq(formatWarnThreshold(15), '15 分钟');
      assertEq(formatWarnThreshold(60), '1 小时');
      assertEq(formatWarnThreshold(90), '1 小时 30 分钟');
      assertEq(formatWarnThreshold(120), '2 小时');
    });

    test('getExpiryInfo classifies expired / soon / ok / invalid', () => {
      const expired = getExpiryInfo({ expiryDate: offsetDate(-1) }, 60);
      assertEq(expired.status, 'expired', 'expired status');

      const ok = getExpiryInfo({ expiryDate: offsetDate(10) }, 60);
      assertEq(ok.status, 'ok', 'ok status');

      const soonDate = formatDateTime(new Date(Date.now() + 25 * 60 * 1000));
      const soon = getExpiryInfo({ expiryDate: soonDate }, 60);
      assertEq(soon.status, 'soon', 'soon status');

      const invalid = getExpiryInfo({ expiryDate: 'not-a-date' }, 60);
      assertEq(invalid.status, 'invalid', 'invalid status');
    });

    test('sanitizeState fills missing settings safely and rejects bad input', () => {
      assertEq(sanitizeState(null), null, 'null rejected');
      const clean = sanitizeState({
        recipes: [{ id: 'r1', name: '测试饮品', category: '奶茶系列' }],
        inventory: [{ id: 'i1', name: '测试牛奶', category: '乳制品', qty: 1.5, unit: '盒', minQty: 2 }],
        batches: [{ id: 'b1', name: '测试批次', expiryDate: offsetDate(2) }]
      });
      assertTrue(clean !== null, 'clean created');
      assertEq(clean.inventory[0].qty, 1.5, 'decimal qty preserved');
      assertEq(clean.settings.expiryWarningMinutes, 60, 'default warn minutes');
      assertTrue(Array.isArray(clean.settings.prepCategories) && clean.settings.prepCategories.length > 0, 'default prepCategories');
    });

    test('mergeImportState merges only new items and categories without overwriting existing', () => {
      const base = sanitizeState(JSON.parse(JSON.stringify(DEFAULT_STATE)));
      base.recipes.push({ id: 'r1', name: '黑糖珍珠鲜奶', category: '鲜奶系列' });
      const incoming = {
        recipes: [
          { id: 'r1', name: '黑糖珍珠鲜奶', category: '鲜奶系列' },
          { id: 'r_new', name: '测试新品', category: '新品限定' }
        ],
        inventory: [
          { id: 'i_new', name: '测试椰浆', category: '乳制品', qty: 3, unit: '罐', minQty: 1 }
        ],
        batches: [],
        sopDocs: [],
        settings: {
          recipeCategories: ['奶茶系列', '新品限定']
        }
      };
      const merged = mergeImportState(base, incoming);
      assertTrue(merged !== null, 'merged ok');
      assertEq(merged.added.recipes, 1, 'added 1 recipe');
      assertEq(merged.added.inventory, 1, 'added 1 inventory');
      assertTrue(merged.state.settings.recipeCategories.includes('新品限定'), 'merged new category');
    });

    test('sanitizePrinterSettings clamps bounds and rejects non-https URLs', () => {
      const p = sanitizePrinterSettings({
        apiUrl: 'http://evil.example.com/api',
        paperWidth: 999,
        paperHeight: 2,
        copies: 99,
        user: '  alice  ',
        ukey: '  secret ',
        sn: ' 921500001 '
      });
      assertEq(p.apiUrl, DEFAULT_STATE.settings.printer.apiUrl, 'http fallback to https default');
      assertEq(p.paperWidth, 40, 'width fallback');
      assertEq(p.paperHeight, 30, 'height fallback');
      assertEq(p.copies, 20, 'copies clamped to 20');
      assertEq(p.user, 'alice', 'user trimmed');
      assertEq(p.ukey, 'secret', 'ukey trimmed');
      assertEq(p.sn, '921500001', 'sn trimmed');
    });

    test('sha1Hex matches RFC 3174 test vector for "abc"', () => {
      assertEq(sha1Hex('abc'), 'a9993e364706816aba3e25717850c26c9cd0d89d', 'sha1("abc")');
    });

    test('loadState round-trips revisions and stocktakeLogs without TDZ error', () => {
      const sample = sanitizeState({
        recipes: [{
          id: 'r_tdz',
          name: 'TDZ 测试配方',
          category: '奶茶系列',
          version: 2,
          revisions: [{ id: 'rv_tdz', version: 1, savedAt: '2026-12-26 10:00', note: '初版', source: 'manual', name: 'TDZ 测试配方', category: '奶茶系列', size: '中杯', ingredients: '', steps: '', variants: [] }]
        }],
        inventory: [],
        batches: [],
        stocktakeLogs: [{ id: 'st_tdz', savedAt: '2026-12-26 10:00', scopeLabel: '全部原料', total: 1, counted: 1, diffCount: 0, gainCount: 0, lossCount: 0, diffs: [] }]
      });
      localStorage.removeItem(getStoreStorageKey('guest'));
      localStorage.setItem(STORAGE_KEY, JSON.stringify(sample));
      const reloaded = loadState();
      assertEq(reloaded.recipes.length, 1, 'reloaded recipes count');
      assertEq(reloaded.recipes[0].revisions.length, 1, 'reloaded revisions count');
      assertEq(reloaded.stocktakeLogs.length, 1, 'reloaded stocktakeLogs count');
      localStorage.removeItem(STORAGE_KEY);
      localStorage.removeItem(getStoreStorageKey('guest'));
    });

    test('customBgCleared prevents legacy background resurrection on loadState', () => {
      const oldBg = 'data:image/jpeg;base64,T0xEQkc=';
      localStorage.setItem('milktea_manager_bg_v1', oldBg);
      const clearedState = sanitizeState({
        recipes: [],
        inventory: [],
        batches: [],
        settings: { customBg: '', customBgCleared: true }
      });
      localStorage.removeItem(getStoreStorageKey('guest'));
      localStorage.setItem(STORAGE_KEY, JSON.stringify(clearedState));
      const reloaded = loadState();
      assertEq(reloaded.settings.customBg, '', 'cleared bg stays empty');
      assertEq(reloaded.settings.customBgCleared, true, 'cleared flag preserved');
      clearLegacyCustomBgStorage();
      assertEq(localStorage.getItem('milktea_manager_bg_v1'), null, 'legacy bg key removed');
      localStorage.removeItem(STORAGE_KEY);
      localStorage.removeItem(getStoreStorageKey('guest'));
    });

    test('saveState locks error toast on QuotaExceededError', () => {
      const origSet = localStorage.setItem;
      const origToast = globalThis.showToast;
      const captured = [];
      globalThis.showToast = (msg, isPriority) => captured.push({ msg, isPriority: Boolean(isPriority) });
      window.__saveErrorLockUntil = 0;
      localStorage.setItem = () => {
        const err = new Error('quota');
        err.name = 'QuotaExceededError';
        throw err;
      };
      try {
        const ok = saveState();
        assertEq(ok, false, 'saveState returns false on quota error');
        assertTrue(window.__saveErrorLockUntil > Date.now(), 'error lock timestamp set');
        assertTrue(captured.length === 1 && captured[0].isPriority === true, 'priority error toast emitted');
      } finally {
        localStorage.setItem = origSet;
        globalThis.showToast = origToast;
        window.__saveErrorLockUntil = 0;
      }
    });

    test('otaCompareSemver compares 2-part and 3-part versions accurately', () => {
      assertEq(otaCompareSemver('3.21', '3.21.0'), 0, '3.21 == 3.21.0');
      assertTrue(otaCompareSemver('3.22', '3.21.9') > 0, '3.22 > 3.21.9');
      assertTrue(otaCompareSemver('v3.20', '3.21') < 0, 'v3.20 < 3.21');
    });

    test('otaValidateManifest enforces https zipUrl and 64-hex sha256', () => {
      const httpUrl = 'http:' + '//test.local/a.zip';
      const httpsUrl = 'https:' + '//test.local/www-update.zip';
      assertEq(otaValidateManifest({ appVersion: '3.22', zipUrl: httpUrl }), null, 'http rejected');
      const good = otaValidateManifest({
        appVersion: '3.22',
        buildNumber: 4,
        zipUrl: httpsUrl,
        sha256: 'A'.repeat(64)
      });
      assertTrue(good !== null, 'valid manifest accepted');
      assertEq(good.bundleVersion, '3.22-b4', 'bundleVersion synthesized');
      assertEq(good.sha256, 'a'.repeat(64), 'sha256 lowercased');
    });

    test('otaIsUpdateNewer detects newer semver, sha256 change, or higher buildNumber', () => {
      const sha1 = '1'.repeat(64);
      const sha2 = '2'.repeat(64);
      assertTrue(otaIsUpdateNewer({ appVersion: '3.22', buildNumber: 1, sha256: sha1 }, { appVersion: '3.21', appliedSha256: sha1, appliedVersion: '3.21-b1' }), 'higher semver');
      assertEq(otaIsUpdateNewer({ appVersion: '3.21', buildNumber: 1, sha256: sha1 }, { appVersion: '3.21', appliedSha256: sha1, appliedVersion: '3.21-b1' }), false, 'same sha256 not newer');
      assertTrue(otaIsUpdateNewer({ appVersion: '3.21', buildNumber: 2, sha256: sha2 }, { appVersion: '3.21', appliedSha256: sha1, appliedVersion: '3.21-b1' }), 'changed sha256 triggers update');
      assertTrue(otaIsUpdateNewer({ appVersion: '3.21', buildNumber: 3, sha256: '' }, { appVersion: '3.21', appliedSha256: '', appliedVersion: '3.21-b2' }), 'higher buildNumber triggers update');
    });

    test('email validation regex matches backend rule across valid and invalid inputs', () => {
      const validEmail = (raw) => {
        const email = String(raw || '').trim().toLowerCase();
        return /^[^\\s@]+@[^\\s@]+\\.[^\\s@]{2,}$/.test(email) && email.length <= 120;
      };
      assertTrue(validEmail('owner@163.com'), '163 email accepted');
      assertTrue(validEmail(' 123456@QQ.COM '), 'qq email trimmed and lowercased');
      assertEq(validEmail('bad@a.c'), false, '1-char TLD rejected');
      assertEq(validEmail('missing-at.com'), false, 'missing @ rejected');
      assertEq(validEmail('a'.repeat(115) + '@qq.com'), false, 'over 120 chars rejected');
    });

    test('sanitizeAiSettings preserves valid replyMode and enforces HTTPS defaults', () => {
      const a1 = sanitizeAiSettings({ enabled: true, replyMode: 'local', provider: 'openai', apiUrl: 'http:' + '//evil.example.com/v1', apiKey: '  sk-test  ' });
      assertEq(a1.replyMode, 'local', 'local replyMode preserved');
      assertEq(a1.provider, 'openai', 'openai provider preserved');
      assertEq(a1.apiUrl, 'https:' + '//api.openai.com/v1/chat/completions', 'non-https apiUrl falls back to default');
      assertEq(a1.apiKey, 'sk-test', 'apiKey trimmed');

      const a2 = sanitizeAiSettings({ replyMode: 'invalid-mode', provider: 'unknown' });
      assertEq(a2.replyMode, 'auto', 'invalid replyMode falls back to auto');
      assertEq(a2.provider, 'gemini', 'unknown provider falls back to gemini');
    });

    test('loadAiMessages falls back to legacy AI_CHAT_STORAGE_KEY without deleting it', () => {
      const storeId = 'store_test_fallback';
      const scopedKey = getStoreAiChatStorageKey(storeId);
      const legacyPayload = JSON.stringify([
        { role: 'user', text: '旧对话测试' },
        { role: 'ai', text: '已保留' }
      ]);
      const prevScoped = localStorage.getItem(scopedKey);
      const prevLegacy = localStorage.getItem(AI_CHAT_STORAGE_KEY);
      try {
        localStorage.removeItem(scopedKey);
        localStorage.setItem(AI_CHAT_STORAGE_KEY, legacyPayload);
        const loaded = loadAiMessages(storeId);
        assertEq(loaded.length, 2, 'loaded legacy messages count');
        assertEq(loaded[0].text, '旧对话测试', 'legacy message text intact');
        assertEq(localStorage.getItem(AI_CHAT_STORAGE_KEY), legacyPayload, 'legacy key preserved non-destructively');
        assertTrue(Boolean(localStorage.getItem(scopedKey)), 'migrated copy written to scoped key');
      } finally {
        if (prevScoped === null) localStorage.removeItem(scopedKey);
        else localStorage.setItem(scopedKey, prevScoped);
        if (prevLegacy === null) localStorage.removeItem(AI_CHAT_STORAGE_KEY);
        else localStorage.setItem(AI_CHAT_STORAGE_KEY, prevLegacy);
      }
    });

    test('parseNaturalExpiryDraft extracts closing and duration expiry drafts', () => {
      const closing = parseNaturalExpiryDraft('开封珍珠，今晚打烊过期');
      assertTrue(closing !== null, 'closing draft parsed');
      assertEq(closing.expiryMode, 'closing', 'closing mode');
      assertEq(closing.type, 'expiryDraft', 'draft type');

      const duration = parseNaturalExpiryDraft('开封鲜牛奶 4小时 冷藏');
      assertTrue(duration !== null, 'duration draft parsed');
      assertEq(duration.shelfLifeValue, 4, 'duration value');
      assertEq(duration.shelfLifeUnit, 'hour', 'duration unit');
      assertEq(duration.storage, '冷藏', 'storage detected');
    });

    test('sanitizeState round-trips cross-platform contract fields', () => {
      const s = sanitizeState({
        recipes: [{ id: 'r_c', name: '契约测试', category: '奶茶系列', isNew: true, newUntil: '2027-01-10', version: 3 }],
        inventory: [],
        batches: [],
        settings: {
          customBgCleared: true,
          printer: { region: 'intl', enabled: true },
          ai: { enabled: true, replyMode: 'cloud', provider: 'gemini' }
        }
      });
      assertEq(s.recipes[0].isNew, true, 'isNew preserved');
      assertEq(s.recipes[0].version, 3, 'version preserved');
      assertEq(s.settings.customBgCleared, true, 'customBgCleared preserved');
      assertEq(s.settings.printer.region, 'intl', 'printer region preserved');
      assertEq(s.settings.ai.replyMode, 'cloud', 'ai replyMode preserved');
    });

    test('cloud-sync computeCloudSyncChanges handles >500 items, deletes, and baseRev', () => {
      assertEq(CLOUD_SYNC_PULL_BATCH_SIZE, 100, 'pull batch size tuned for 3s function timeout');
      assertEq(CLOUD_SYNC_PUSH_BATCH_SIZE, 25, 'push batch size tuned for 3s function timeout');
      const base = createEmptyCloudBaselinePayload();
      base.recipes.push({ id: 'r_del', name: '待删配方', category: '奶茶系列' });
      base.recipes.push({ id: 'r_upd', name: '旧名', category: '奶茶系列' });
      const cur = createEmptyCloudBaselinePayload();
      cur.recipes.push({ id: 'r_upd', name: '新名', category: '奶茶系列' });
      for (let i = 0; i < 505; i++) {
        cur.recipes.push({ id: 'r_' + i, name: '批量' + i, category: '奶茶系列' });
      }
      const revs = { 'recipe:r_del': 4, 'recipe:r_upd': 7 };
      const changes = computeCloudSyncChanges(base, cur, revs);
      assertEq(changes.length, 507, '505 new + 1 update + 1 delete');
      const delCh = changes.find(c => c.itemId === 'r_del');
      const updCh = changes.find(c => c.itemId === 'r_upd');
      assertEq(delCh.deleted, true, 'delete flag set');
      assertEq(delCh.baseRev, 4, 'delete carries baseRev');
      assertEq(updCh.baseRev, 7, 'update carries baseRev');
      assertEq(Math.ceil(changes.length / CLOUD_SYNC_PUSH_BATCH_SIZE), 21, 'splits into 21 batches of 25');
    });

    test('cloud-sync applyCloudIncrementalItems skips dirty local items and advances only applied', () => {
      const prevState = state;
      const prevSkip = __skipCloudAutoPush;
      try {
        state = sanitizeState({
          recipes: [
            { id: 'r_dirty', name: '本地未推送修改', category: '奶茶系列' },
            { id: 'r_clean', name: '旧云端名', category: '奶茶系列' }
          ],
          inventory: [],
          batches: []
        });
        const items = [
          { entityType: 'recipe', itemId: 'r_dirty', rev: 9, deleted: false, data: { id: 'r_dirty', name: '云端旧值', category: '奶茶系列' } },
          { entityType: 'recipe', itemId: 'r_clean', rev: 10, deleted: false, data: { id: 'r_clean', name: '新云端名', category: '奶茶系列' } }
        ];
        const dirtyKeys = new Set(['recipe:r_dirty']);
        const res = applyCloudIncrementalItems(items, { 'recipe:r_dirty': 2, 'recipe:r_clean': 3 }, createEmptyCloudBaselinePayload(), dirtyKeys);
        assertEq(res.skippedDirtyCount, 1, 'dirty item skipped');
        assertEq(res.itemRevs['recipe:r_dirty'], 2, 'dirty item rev preserved');
        assertEq(res.itemRevs['recipe:r_clean'], 10, 'clean item rev advanced');
        const localDirty = state.recipes.find(r => r.id === 'r_dirty');
        const localClean = state.recipes.find(r => r.id === 'r_clean');
        assertEq(localDirty.name, '本地未推送修改', 'dirty local edit not overwritten');
        assertEq(localClean.name, '新云端名', 'clean item updated from cloud');
      } finally {
        state = prevState;
        __skipCloudAutoPush = prevSkip;
      }
    });

    test('cloud-sync applyItemToCloudBaseline handles upsert, delete, and settings merge', () => {
      const base = createEmptyCloudBaselinePayload();
      applyItemToCloudBaseline(base, 'recipe', 'r_1', false, { id: 'r_1', name: 'A', category: '奶茶系列' });
      assertEq(base.recipes.length, 1, 'inserted');
      applyItemToCloudBaseline(base, 'recipe', 'r_1', false, { id: 'r_1', name: 'B', category: '奶茶系列' });
      assertEq(base.recipes.length, 1, 'updated in place');
      assertEq(base.recipes[0].name, 'B', 'updated value');
      applyItemToCloudBaseline(base, 'recipe', 'r_1', true, null);
      assertEq(base.recipes.length, 0, 'deleted');
      applyItemToCloudBaseline(base, 'settings', 'store_settings', false, { expiryWarningMinutes: 90 });
      assertEq(base.settings.expiryWarningMinutes, 90, 'settings merged');
    });

    test('sanitizeState qty boundaries clamp negative/NaN/Infinity to 0 and keep huge finite', () => {
      const mk = (qty, minQty) => sanitizeState({
        recipes: [],
        inventory: [{ id: 'i_qty', name: '边界原料', category: '乳制品', qty, minQty, unit: '盒' }],
        batches: []
      }).inventory[0];
      assertEq(mk(-5, 0).qty, 0, 'negative qty clamped to 0');
      assertEq(mk(-0.1, 0).qty, 0, 'negative fractional qty clamped to 0');
      assertEq(mk(NaN, 0).qty, 0, 'NaN qty becomes 0');
      assertEq(mk(Infinity, 0).qty, 0, 'Infinity qty becomes 0');
      assertEq(mk(-Infinity, 0).qty, 0, '-Infinity qty becomes 0');
      assertEq(mk('abc', 0).qty, 0, 'non-numeric qty becomes 0');
      assertEq(mk(undefined, 0).qty, 0, 'missing qty becomes 0');
      assertEq(mk(null, 0).qty, 0, 'null qty becomes 0');
      assertEq(mk(0, 0).qty, 0, 'zero qty preserved');
      assertEq(mk(2.5, 0).qty, 2.5, 'decimal qty preserved');
      assertEq(mk('3', 0).qty, 3, 'numeric string qty coerced');
      assertEq(mk(1, -3).minQty, 0, 'negative minQty clamped to 0');
      assertEq(mk(1, NaN).minQty, 0, 'NaN minQty becomes 0');
      assertEq(mk(1, Infinity).minQty, 0, 'Infinity minQty becomes 0');
      // 超大值：sanitizeState 本身目前无上限（导入/云端拉取的有限大值原样保留），
      // 上限钳制在表单入口 sanitizeQtyInput（上限 1e6）。此处断言 sanitizeState
      // 不放大、不产出非有限值；入口函数的精确上限在下方单独断言。
      const huge = mk(1e308, 0).qty;
      assertTrue(Number.isFinite(huge) && huge > 0 && huge <= 1e308, 'huge qty stays finite positive and is not amplified');
      if (typeof sanitizeQtyInput === 'function') {
        assertEq(sanitizeQtyInput(-1), 0, 'sanitizeQtyInput negative clamped to 0');
        assertEq(sanitizeQtyInput(NaN), 0, 'sanitizeQtyInput NaN becomes 0');
        assertEq(sanitizeQtyInput(Infinity), 0, 'sanitizeQtyInput Infinity becomes 0');
        assertEq(sanitizeQtyInput(-Infinity), 0, 'sanitizeQtyInput -Infinity becomes 0');
        assertEq(sanitizeQtyInput('abc'), 0, 'sanitizeQtyInput non-numeric becomes 0');
        assertEq(sanitizeQtyInput(2.5), 2.5, 'sanitizeQtyInput decimal preserved');
        assertEq(sanitizeQtyInput('3'), 3, 'sanitizeQtyInput numeric string coerced');
        assertEq(sanitizeQtyInput(1e6), 1e6, 'sanitizeQtyInput at cap preserved');
        assertEq(sanitizeQtyInput(1e308), 1e6, 'sanitizeQtyInput huge value capped at 1e6');
      }
    });

    test('cloud-sync applyCloudIncrementalItems deleted tombstone removes local item and baseline', () => {
      const prevState = state;
      const prevSkip = __skipCloudAutoPush;
      try {
        state = sanitizeState({
          recipes: [
            { id: 'r_keep', name: '保留配方', category: '奶茶系列' },
            { id: 'r_gone', name: '待删配方', category: '奶茶系列' }
          ],
          inventory: [{ id: 'i_gone', name: '待删原料', category: '乳制品', qty: 5, unit: '盒', minQty: 1 }],
          batches: []
        });
        const baseline = createEmptyCloudBaselinePayload();
        baseline.recipes.push({ id: 'r_keep', name: '保留配方', category: '奶茶系列', origin: 'brand' });
        baseline.recipes.push({ id: 'r_gone', name: '待删配方', category: '奶茶系列', origin: 'brand' });
        baseline.inventory.push({ id: 'i_gone', name: '待删原料', category: '乳制品', qty: 5, unit: '盒', minQty: 1 });
        const items = [
          { entityType: 'recipe', itemId: 'r_gone', rev: 11, deleted: true, data: null },
          { entityType: 'inventory', itemId: 'i_gone', rev: 12, deleted: true, data: null },
          { entityType: 'recipe', itemId: 'r_absent', rev: 13, deleted: true, data: null }
        ];
        const res = applyCloudIncrementalItems(items, { 'recipe:r_gone': 3, 'inventory:i_gone': 4 }, baseline, new Set());
        assertEq(res.changed, true, 'tombstone pull marks changed');
        assertEq(state.recipes.length, 1, 'deleted recipe removed locally');
        assertEq(state.recipes[0].id, 'r_keep', 'kept recipe untouched');
        assertEq(state.inventory.length, 0, 'deleted inventory removed locally');
        assertEq(res.itemRevs['recipe:r_gone'], 11, 'recipe tombstone rev advanced');
        assertEq(res.itemRevs['inventory:i_gone'], 12, 'inventory tombstone rev advanced');
        assertEq(res.itemRevs['recipe:r_absent'], 13, 'absent-item tombstone rev still advanced');
        assertEq(res.baselinePayload.recipes.length, 1, 'baseline recipe tombstone applied');
        assertEq(res.baselinePayload.inventory.length, 0, 'baseline inventory tombstone applied');
        assertTrue(res.appliedKeys.has('recipe:r_gone'), 'tombstone counted as applied');
        assertEq(res.skippedDirtyCount, 0, 'no dirty skips for clean tombstones');
      } finally {
        state = prevState;
        __skipCloudAutoPush = prevSkip;
      }
    });

    test('cloud-sync dirty skip records conflict details for update and tombstone', () => {
      const prevState = state;
      const prevSkip = __skipCloudAutoPush;
      try {
        state = sanitizeState({
          recipes: [
            { id: 'r_dirty', name: '本地未推送名', category: '奶茶系列' },
            { id: 'r_dirty_del', name: '本地保留名', category: '奶茶系列' },
            { id: 'r_clean', name: '旧云端名', category: '奶茶系列' }
          ],
          inventory: [],
          batches: []
        });
        const baseline = createEmptyCloudBaselinePayload();
        baseline.recipes.push({ id: 'r_dirty', name: '基线旧名', category: '奶茶系列', origin: 'brand' });
        const items = [
          { entityType: 'recipe', itemId: 'r_dirty', rev: 9, deleted: false, data: { id: 'r_dirty', name: '云端新名', category: '奶茶系列' } },
          { entityType: 'recipe', itemId: 'r_dirty_del', rev: 10, deleted: true, data: null },
          { entityType: 'recipe', itemId: 'r_clean', rev: 11, deleted: false, data: { id: 'r_clean', name: '新云端名', category: '奶茶系列' } }
        ];
        const dirtyKeys = new Set(['recipe:r_dirty', 'recipe:r_dirty_del']);
        const res = applyCloudIncrementalItems(items, { 'recipe:r_dirty': 2, 'recipe:r_dirty_del': 5, 'recipe:r_clean': 3 }, baseline, dirtyKeys);
        assertEq(res.skippedDirtyCount, 2, 'both dirty rows skipped');
        assertEq(res.skippedDirtyDetails.length, 2, 'conflict detail recorded per dirty row');
        const updDetail = res.skippedDirtyDetails.find(d => d.itemId === 'r_dirty');
        assertTrue(Boolean(updDetail), 'update conflict detail present');
        assertEq(updDetail.entityType, 'recipe', 'detail entityType');
        assertEq(updDetail.baseRev, 2, 'detail carries local baseRev');
        assertEq(updDetail.serverItem.rev, 9, 'detail carries server rev');
        assertEq(updDetail.serverItem.data.name, '云端新名', 'detail carries server data');
        assertEq(updDetail.localData.name, '本地未推送名', 'detail carries local data');
        const delDetail = res.skippedDirtyDetails.find(d => d.itemId === 'r_dirty_del');
        assertTrue(Boolean(delDetail), 'tombstone conflict detail present');
        assertEq(delDetail.baseRev, 5, 'tombstone detail baseRev');
        assertEq(delDetail.serverItem.deleted, true, 'tombstone detail marks deleted');
        assertEq(delDetail.localData.name, '本地保留名', 'tombstone detail carries local data');
        assertTrue(Boolean(state.recipes.find(r => r.id === 'r_dirty_del')), 'dirty local item not deleted by tombstone');
        assertEq(state.recipes.find(r => r.id === 'r_dirty').name, '本地未推送名', 'dirty local edit not overwritten');
        assertEq(state.recipes.find(r => r.id === 'r_clean').name, '新云端名', 'clean item still applied');
        assertEq(res.itemRevs['recipe:r_dirty'], 2, 'dirty rev not advanced');
        assertEq(res.itemRevs['recipe:r_dirty_del'], 5, 'dirty tombstone rev not advanced');
        assertEq(res.itemRevs['recipe:r_clean'], 11, 'clean rev advanced');
        assertEq(res.appliedKeys.has('recipe:r_dirty'), false, 'dirty key not in appliedKeys');
        assertTrue(res.appliedKeys.has('recipe:r_clean'), 'clean key in appliedKeys');
        assertEq(res.baselinePayload.recipes.find(r => r.id === 'r_dirty').name, '基线旧名', 'baseline not advanced for dirty item');
      } finally {
        state = prevState;
        __skipCloudAutoPush = prevSkip;
      }
    });

    test('cloud-sync computeCloudSyncChanges emits tombstones for deletions across scopes', () => {
      const base = createEmptyCloudBaselinePayload();
      base.recipes.push({ id: 'r_keep', name: '保留', category: '奶茶系列', origin: 'brand' });
      base.recipes.push({ id: 'r_del', name: '删配方', category: '奶茶系列', origin: 'brand' });
      base.inventory.push({ id: 'i_del', name: '删原料', category: '乳制品', qty: 1, unit: '盒', minQty: 0 });
      base.batches.push({ id: 'b_del', name: '删批次', storage: '冷藏', expiryDate: offsetDate(1) });
      const cur = createEmptyCloudBaselinePayload();
      cur.recipes.push({ id: 'r_keep', name: '保留', category: '奶茶系列', origin: 'brand' });
      const revs = { 'recipe:r_del': 4, 'inventory:i_del': 6 };
      const changes = computeCloudSyncChanges(base, cur, revs);
      assertEq(changes.length, 3, 'exactly three tombstones, unchanged item produces none');
      const byId = {};
      changes.forEach(c => { byId[c.itemId] = c; });
      assertEq(byId.r_del.deleted, true, 'recipe tombstone deleted flag');
      assertEq(byId.r_del.data, null, 'recipe tombstone data null');
      assertEq(byId.r_del.entityType, 'recipe', 'recipe tombstone entityType');
      assertEq(byId.r_del.scope, 'brand', 'recipe tombstone brand scope');
      assertEq(byId.r_del.baseRev, 4, 'recipe tombstone baseRev carried');
      assertEq(byId.i_del.deleted, true, 'inventory tombstone deleted flag');
      assertEq(byId.i_del.scope, 'store', 'inventory tombstone store scope');
      assertEq(byId.i_del.baseRev, 6, 'inventory tombstone baseRev carried');
      assertEq(byId.b_del.deleted, true, 'batch tombstone deleted flag');
      assertEq(byId.b_del.entityType, 'batch', 'batch tombstone entityType');
      assertEq(byId.b_del.baseRev, undefined, 'tombstone without known rev has undefined baseRev');
      assertEq(computeCloudSyncChanges(createEmptyCloudBaselinePayload(), createEmptyCloudBaselinePayload(), {}).length, 0, 'empty to empty produces no changes');
    });

    console.log('\\nSummary: ' + passed + ' passed, ' + failed + ' failed');
    ({ passed, failed });
    `
  ].join('\n;\n');

  const result = (0, eval)(combinedSource);
  if (!result || result.failed > 0) {
    const count = result ? result.failed : 1;
    if (isNode) process.exit(1);
    throw new Error(`${count} test(s) failed`);
  }
})();

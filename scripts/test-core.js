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
    loadSource('js/components.js'),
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

    test('resolveCustomBgRestoreAction aligns iOS clear / keep / set rules', () => {
      assertEq(resolveCustomBgRestoreAction({}).action, 'keep', 'missing field keeps');
      assertEq(resolveCustomBgRestoreAction(null).action, 'keep', 'missing settings keeps');
      assertEq(resolveCustomBgRestoreAction({ customBg: '' }).action, 'clear', 'empty clears');
      assertEq(resolveCustomBgRestoreAction({ customBg: '   ' }).action, 'clear', 'blank clears');
      assertEq(resolveCustomBgRestoreAction({ customBg: null }).action, 'clear', 'null clears');
      assertEq(resolveCustomBgRestoreAction({ customBg: 'https://example.com/x.png' }).action, 'keep', 'non-data-image keeps');
      assertEq(resolveCustomBgRestoreAction({ customBg: 123 }).action, 'keep', 'non-string keeps');
      const valid = 'data:image/jpeg;base64,T0xEQkc=';
      const setRes = resolveCustomBgRestoreAction({ customBg: '  ' + valid + '  ' });
      assertEq(setRes.action, 'set', 'valid image sets');
      assertEq(setRes.value, valid, 'valid image trimmed');
    });

    test('applyCustomBgRestoreToSettings writes clear / keep / set into target settings', () => {
      const prevBg = 'data:image/jpeg;base64,T0xEQkc=';
      const cleared = { customBg: prevBg, customBgCleared: false };
      assertEq(applyCustomBgRestoreToSettings({ customBg: prevBg }, cleared, { customBg: '' }).action, 'clear', 'clear action');
      assertEq(cleared.customBg, '', 'clear empties bg');
      assertEq(cleared.customBgCleared, true, 'clear sets flag');
      const kept = { customBg: '', customBgCleared: true };
      assertEq(applyCustomBgRestoreToSettings({ customBg: prevBg, customBgCleared: false }, kept, {}).action, 'keep', 'keep action');
      assertEq(kept.customBg, prevBg, 'keep restores prev bg');
      assertEq(kept.customBgCleared, false, 'keep clears flag when bg present');
      const nextBg = 'data:image/png;base64,TkVXQkc=';
      const setTarget = { customBg: prevBg, customBgCleared: true };
      assertEq(applyCustomBgRestoreToSettings({ customBg: prevBg }, setTarget, { customBg: nextBg }).action, 'set', 'set action');
      assertEq(setTarget.customBg, nextBg, 'set writes new bg');
      assertEq(setTarget.customBgCleared, false, 'set clears flag');
    });

    test('resolveWritePermForEntity maps origin and entity permissions', () => {
      assertEq(resolveWritePermForEntity('recipe', 'brand'), 'recipeWrite', 'brand recipe');
      assertEq(resolveWritePermForEntity('recipe', 'store'), 'storeRecipeWrite', 'store recipe');
      assertEq(resolveWritePermForEntity('sop', 'brand'), 'sopWrite', 'brand sop');
      assertEq(resolveWritePermForEntity('sop', 'store'), 'storeSopWrite', 'store sop');
      assertEq(resolveWritePermForEntity('inventory'), 'inventoryWrite', 'inventory');
      assertEq(resolveWritePermForEntity('batch'), 'batchWrite', 'batch');
      assertEq(resolveWritePermForEntity('stocktake'), 'stocktakeSubmit', 'stocktake');
      assertEq(resolveWritePermForEntity('hiddenBrand'), 'storeSettingsManage', 'hidden brand');
      assertEq(resolveWritePermForEntity('brandSettings'), 'brandSettingsWrite', 'brand settings / snippets');
      assertEq(resolveWritePermForEntity('fetchMaterial'), 'inventoryWrite', 'fetch material');
    });

    test('guardCloudWritable enforces per-entity perm and allows offline local mode', () => {
      const prevCfg = localStorage.getItem(CLOUD_CONFIG_KEY);
      const prevToast = globalThis.showToast;
      globalThis.showToast = () => {};
      try {
        localStorage.removeItem(CLOUD_CONFIG_KEY);
        assertEq(guardCloudWritable('修改仓库', 'inventoryWrite'), true, 'signed-out local full access');
        localStorage.setItem(CLOUD_CONFIG_KEY, JSON.stringify({
          token: 'test-token',
          user: { id: 'u1', role: 'staff' },
          store: { storeId: 's1', name: '测试店' },
          role: 'staff',
          permissions: ['batchWrite', 'stocktakeSubmit']
        }));
        assertEq(guardCloudWritable('修改效期', 'batchWrite'), true, 'granted perm passes');
        assertEq(guardCloudWritable('修改仓库', 'inventoryWrite'), false, 'missing perm blocked');
        assertEq(guardCloudWritable('新增配方', ['recipeWrite', 'storeRecipeWrite']), false, 'array perm none granted blocked');
        assertEq(guardCloudWritable('新增内容', ['inventoryWrite', 'batchWrite']), true, 'array perm any granted passes');
        assertEq(guardCloudWritable('修改门店数据'), true, 'readonly guard passes when any write perm held');
      } finally {
        globalThis.showToast = prevToast;
        if (prevCfg === null) localStorage.removeItem(CLOUD_CONFIG_KEY);
        else localStorage.setItem(CLOUD_CONFIG_KEY, prevCfg);
      }
    });

    test('isPrinterPrintReady unifies single and batch print readiness', () => {
      assertEq(isPrinterPrintReady({ sn: '' }, true), false, 'signed in but no SN not ready');
      assertEq(isPrinterPrintReady({ sn: '  ' }, true), false, 'blank SN not ready');
      assertEq(isPrinterPrintReady({ sn: '921500001' }, true), true, 'SN + cloud hosted ready');
      assertEq(isPrinterPrintReady({ sn: '921500001', user: 'u', ukey: 'k' }, false), true, 'SN + direct creds ready');
      assertEq(isPrinterPrintReady({ sn: '921500001' }, false), false, 'SN only without cloud/direct not ready');
      assertEq(isPrinterPrintReady({ user: 'u', ukey: 'k' }, false), false, 'direct creds without SN not ready');
      assertEq(isPrinterPrintReady(null, true), false, 'missing cfg not ready');
    });

    test('shouldAutoRefreshExpiry only refreshes visible expiry tab without interruption', () => {
      const base = { activeTab: 'expiry', documentHidden: false, modalOpen: false, confirmOpen: false, batchActive: false };
      assertEq(shouldAutoRefreshExpiry(base), true, 'expiry visible refreshes');
      assertEq(shouldAutoRefreshExpiry({ ...base, activeTab: 'recipes' }), false, 'other tab no refresh');
      assertEq(shouldAutoRefreshExpiry({ ...base, documentHidden: true }), false, 'background page no refresh');
      assertEq(shouldAutoRefreshExpiry({ ...base, modalOpen: true }), false, 'modal open no refresh');
      assertEq(shouldAutoRefreshExpiry({ ...base, confirmOpen: true }), false, 'confirm open no refresh');
      assertEq(shouldAutoRefreshExpiry({ ...base, batchActive: true }), false, 'batch mode no refresh');
    });

    test('categoryBadgeColor matches iOS semantic rules and hash fallback', () => {
      assertEq(categoryBadgeColor('咖啡系列'), '#A2845E', 'coffee brown');
      assertEq(categoryBadgeColor('现炸小食'), '#FF9500', 'snack orange');
      assertEq(categoryBadgeColor('果茶系列'), '#FF2D55', 'fruit pink before tea');
      assertEq(categoryBadgeColor('纯茶奶盖'), '#5856D6', 'milk cap indigo before tea');
      assertEq(categoryBadgeColor('奶茶系列'), '#30B0C7', 'tea teal');
      assertEq(categoryBadgeColor('季节限定'), categoryBadgeColor('季节限定'), 'hash stable');
      assertTrue(__CATEGORY_BADGE_PALETTE.includes(categoryBadgeColor('季节限定')), 'hash in palette');
    });

    test('buildExportBackupObject honors bg and UKEY options, always strips AI key', () => {
      const prev = JSON.parse(JSON.stringify(state.settings));
      try {
        state.settings.customBg = 'data:image/png;base64,AAAA';
        state.settings.printer = { ...(state.settings.printer || {}), ukey: 'secret-ukey' };
        state.settings.ai = { ...(state.settings.ai || {}), apiKey: 'secret-ai' };
        const def = buildExportBackupObject({});
        assertEq(def.settings.customBg, '', 'default excludes bg');
        assertEq(def.settings.printer.ukey, '', 'default excludes ukey');
        assertEq(def.settings.ai.apiKey, '', 'default excludes ai key');
        const full = buildExportBackupObject({ includeCustomBg: true, includePrinterSecret: true });
        assertEq(full.settings.customBg, 'data:image/png;base64,AAAA', 'opt-in includes bg');
        assertEq(full.settings.printer.ukey, 'secret-ukey', 'opt-in includes ukey');
        assertEq(full.settings.ai.apiKey, '', 'ai key always stripped');
      } finally {
        state.settings = prev;
      }
    });

    test('renameRecipeSnippet renames in place and rejects duplicates', () => {
      const prev = JSON.parse(JSON.stringify(state.settings));
      try {
        state.settings.ingredientSnippets = ['少冰版：', '热饮版：'];
        const ok = renameRecipeSnippet('少冰版：', '去冰版', true);
        assertEq(ok.ok, true, 'rename ok');
        assertEq(ok.tag, '去冰版：', 'colon appended');
        assertEq(getIngredientSnippets()[0], '去冰版：', 'position kept');
        assertEq(renameRecipeSnippet('去冰版：', '热饮版', true).ok, false, 'duplicate rejected');
        assertEq(renameRecipeSnippet('不存在：', '新标签', true).ok, false, 'missing rejected');
      } finally {
        state.settings = prev;
      }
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

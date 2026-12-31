/* eslint-disable no-console */
/**
 * test-server-pure.js — teaspace-api 云函数纯函数行为测试（零依赖，Node.js）
 * 用法：node scripts/test-server-pure.js
 *
 * 加载方式：cloudfunctions/teaspace-api/index.js 目前只导出 exports.main，
 * 纯函数（如 validateSyncChangeData）未导出。为避免为测试改动服务端结构，
 * 这里用 Module._load 拦截 stub 掉 @cloudbase/node-sdk 与 nodemailer，
 * 再把 index.js 源码读入内存、末尾追加一个仅存在于内存副本的导出钩子后编译执行。
 * 被测函数体是服务端源码原文，属于行为测试；磁盘上的 index.js 不被修改。
 * 若服务端将来正式导出这些函数，优先使用正式导出。
 *
 * 文件末尾另有少量 STATIC 静态检查：只断言源码包含关键防护的特征字符串
 * （accessibleStores 校验、dataVersion 锁内重读、批次去重等），
 * 这类检查不执行对应逻辑，不能替代行为/集成测试，失败时表示防护代码
 * 可能被删除或重命名，需人工复核。
 */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Module = require('node:module');

const indexPath = path.join(__dirname, '..', 'cloudfunctions', 'teaspace-api', 'index.js');
const source = fs.readFileSync(indexPath, 'utf8');

const PURE_FN_NAMES = [
  'validateSyncChangeData',
  'computeEffectivePermissions',
  'sanitizePermissionOverrides',
  'validatePermissionOverridesForActor',
  'isValidEmail',
  'normalizeEmail',
  'isValidUsername',
  'normalizeUsername',
  'isDuplicateKeyError',
  'sanitizeUserPrefs',
  'sanitizeAiConfig',
  'sanitizeAiCardValue',
  'sanitizeStore',
  'sanitizeBrand',
  'isStoreDeleted',
  'isStoreUsable',
  'brandContainerId',
  'canonicalJson',
  'sha256Hex',
  'hashPassword',
  'verifyPassword'
];

function loadServerModule() {
  const dbStub = {
    collection() { throw new Error('db access is not allowed in pure-function tests'); },
    command: { in: (v) => v, gt: (v) => v, lt: (v) => v }
  };
  const tcbStub = {
    SYMBOL_CURRENT_ENV: 'test-env',
    init: () => ({
      database: () => dbStub,
      getTempFileURL: async () => ({ fileList: [] })
    })
  };
  const nodemailerStub = {
    createTransport: () => ({ sendMail: async () => ({}) })
  };

  const originalLoad = Module._load;
  Module._load = function patchedLoad(request, ...rest) {
    if (request === '@cloudbase/node-sdk') return tcbStub;
    if (request === 'nodemailer') return nodemailerStub;
    return originalLoad.call(this, request, ...rest);
  };
  try {
    const hook = '\n;try { module.exports.__pureForTest = {'
      + PURE_FN_NAMES.map((n) => `${n}: typeof ${n} === 'function' ? ${n} : undefined`).join(', ')
      + '}; } catch (_) { /* 正式导出存在时以正式导出为准 */ }\n';
    const mod = new Module(indexPath, null);
    mod.filename = indexPath;
    mod.paths = Module._nodeModulePaths(path.dirname(indexPath));
    mod._compile(source + hook, indexPath);
    return mod.exports;
  } finally {
    Module._load = originalLoad;
  }
}

const serverExports = loadServerModule();
const pure = {};
for (const name of PURE_FN_NAMES) {
  pure[name] = typeof serverExports[name] === 'function'
    ? serverExports[name]
    : (serverExports.__pureForTest || {})[name];
}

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

function assertIncludes(arr, value, msg) {
  assertTrue(Array.isArray(arr) && arr.includes(value), (msg || 'missing value') + ' (value=' + JSON.stringify(value) + ', actual=' + JSON.stringify(arr) + ')');
}

function assertExcludes(arr, value, msg) {
  assertTrue(Array.isArray(arr) && !arr.includes(value), (msg || 'unexpected value') + ' (value=' + JSON.stringify(value) + ', actual=' + JSON.stringify(arr) + ')');
}

test('server module loads with stubbed SDK and exposes main + pure functions', () => {
  assertEq(typeof serverExports.main, 'function', 'exports.main is a function');
  for (const name of PURE_FN_NAMES) {
    assertEq(typeof pure[name], 'function', name + ' reachable for behavior tests');
  }
});

test('validateSyncChangeData accepts normal upsert and tombstone, rejects malformed data', () => {
  const v = pure.validateSyncChangeData;
  assertEq(v('recipe', 'r1', false, { id: 'r1', name: '奶茶', category: '奶茶系列' }), null, 'normal recipe accepted');
  assertEq(v('inventory', 'i1', false, { id: 'i1', name: '牛奶', qty: 3 }), null, 'normal inventory accepted');
  assertEq(v('recipe', 'r1', true, null), null, 'tombstone with null data accepted');
  assertEq(v('recipe', 'r1', true, undefined), null, 'tombstone without data accepted');
  assertTrue(v('recipe', 'r1', false, null) !== null, 'upsert without data rejected');
  assertTrue(v('recipe', 'r1', false, [1, 2]) !== null, 'array data rejected');
  assertTrue(v('recipe', 'r1', false, 'text') !== null, 'string data rejected');
  assertTrue(v('recipe', 'r1', false, { id: 'r_other', name: 'x' }) !== null, 'data.id mismatch rejected');
  assertEq(v('recipe', 'r1', false, { name: '无 id 字段' }), null, 'missing data.id tolerated');
});

test('validateSyncChangeData rejects secret fields in sync payloads', () => {
  const v = pure.validateSyncChangeData;
  for (const key of ['ukey', 'apiKey', 'password', 'passwordHash', 'passwordSalt', 'token']) {
    const data = { id: 'i1', name: 'x' };
    data[key] = 'secret-value';
    assertTrue(v('inventory', 'i1', false, data) !== null, 'secret field rejected: ' + key);
  }
});

test('validateSyncChangeData enforces settings whitelists and printer sub-whitelist', () => {
  const v = pure.validateSyncChangeData;
  assertEq(v('brand_settings', 'brand_settings', false, { recipeCategories: ['奶茶系列'] }), null, 'brand setting accepted');
  assertTrue(v('brand_settings', 'brand_settings', false, { printer: {} }) !== null, 'store-only field in brand_settings rejected');
  assertTrue(v('brand_settings', 'wrong_id', false, { recipeCategories: [] }) !== null, 'settings itemId must equal entityType');
  assertEq(v('store_settings', 'store_settings', false, { expiryWarningMinutes: 90 }), null, 'store setting accepted');
  assertTrue(v('store_settings', 'store_settings', false, { recipeCategories: [] }) !== null, 'brand-only field in store_settings rejected');
  assertEq(v('store_settings', 'store_settings', false, { printer: { enabled: true, sn: '9215', copies: 2 } }), null, 'printer whitelisted fields accepted');
  assertTrue(v('store_settings', 'store_settings', false, { printer: { ukey: 'secret' } }) !== null, 'printer ukey rejected');
  assertTrue(v('store_settings', 'store_settings', false, { printer: { user: 'alice' } }) !== null, 'printer user rejected');
  assertTrue(v('store_settings', 'store_settings', false, { printer: 'not-object' }) !== null, 'non-object printer rejected');
});

test('validateSyncChangeData enforces single-item size cap', () => {
  const v = pure.validateSyncChangeData;
  const big = { id: 'r1', name: 'x'.repeat(300 * 1024) };
  assertTrue(v('recipe', 'r1', false, big) !== null, 'oversize item rejected');
  const ok = { id: 'r1', name: 'x'.repeat(1024) };
  assertEq(v('recipe', 'r1', false, ok), null, 'small item accepted');
});

test('computeEffectivePermissions applies overrides but never grants brand-scoped perms to store roles', () => {
  const c = pure.computeEffectivePermissions;
  assertIncludes(c('viewer', null), 'dataRead', 'viewer can read');
  assertExcludes(c('viewer', { brandManage: true }), 'brandManage', 'brand perm override ignored for viewer');
  assertExcludes(c('owner', { brandManage: true, recipeWrite: true }), 'brandManage', 'brand perm override ignored for owner');
  assertExcludes(c('owner', { recipeWrite: true }), 'recipeWrite', 'brand-scoped recipeWrite not granted to owner');
  assertExcludes(c('manager', { inventoryWrite: false }), 'inventoryWrite', 'false override removes role perm');
  assertIncludes(c('manager', { inventoryWrite: false }), 'batchWrite', 'other role perms kept');
  assertIncludes(c('brand_owner', null), 'brandManage', 'brand owner keeps brand perms');
  assertEq(c('unknown_role', null).length, 0, 'unknown role has no perms');
  assertEq(c('viewer', { dataRead: 'yes' }).includes('dataRead'), true, 'non-boolean override ignored');
  assertEq(c('viewer', { notAPerm: true }).includes('notAPerm'), false, 'unknown perm override dropped');
});

test('validatePermissionOverridesForActor blocks privilege escalation', () => {
  const v = pure.validatePermissionOverridesForActor;
  const brandAdmin = { role: 'brand_owner', permissionSet: new Set(['brandManage', 'inventoryWrite']) };
  const storeOwner = { role: 'owner', permissionSet: new Set(['inventoryWrite', 'dataRead']) };
  assertTrue(Boolean(v(brandAdmin, { inventoryWrite: true }, 'brand').error), 'brand-scope overrides rejected');
  assertEq(v(storeOwner, { brandManage: true }, 'store').statusCode, 403, 'store owner cannot grant brand perm');
  assertEq(v(brandAdmin, { brandManage: true }, 'store').statusCode, 403, 'even brand admin cannot grant brand perm to store member');
  assertEq(v(storeOwner, { recipeWrite: false }, 'store').statusCode, 403, 'store owner cannot touch brand perm cleanup');
  assertEq(v(brandAdmin, { recipeWrite: false }, 'store').ok, true, 'brand admin may clean up stale brand perm');
  assertEq(v(storeOwner, { storeManage: true }, 'store').statusCode, 403, 'cannot grant perm actor does not hold');
  assertEq(v(storeOwner, { inventoryWrite: false }, 'store').ok, true, 'removing held perm allowed');
  assertEq(v(brandAdmin, { inventoryWrite: true }, 'store').ok, true, 'brand admin grant allowed');
});

test('email/username normalization and validation match client rules', () => {
  assertEq(pure.normalizeEmail('  Owner@QQ.COM '), 'owner@qq.com', 'email trimmed and lowercased');
  assertTrue(pure.isValidEmail('owner@163.com'), 'valid email accepted');
  assertEq(pure.isValidEmail('bad@a.c'), false, '1-char TLD rejected');
  assertEq(pure.isValidEmail('missing-at.com'), false, 'missing @ rejected');
  assertEq(pure.normalizeUsername('  Alice_01 '), 'alice_01', 'username trimmed and lowercased');
  assertTrue(pure.isValidUsername('alice_01'), 'valid username accepted');
  assertEq(pure.isValidUsername('ab'), false, 'too-short username rejected');
  assertEq(pure.isValidUsername('中文账号'), false, 'non-ascii username rejected');
});

test('isDuplicateKeyError recognizes unique-constraint failures only', () => {
  const d = pure.isDuplicateKeyError;
  assertTrue(d({ code: 11000 }), 'mongo duplicate code');
  assertTrue(d({ code: '23505' }), 'pg unique violation code');
  assertTrue(d(new Error('E11000 duplicate key error')), 'duplicate key message');
  assertEq(d(new Error('network timeout')), false, 'unrelated error not duplicate');
  assertEq(d(null), false, 'null not duplicate');
});

test('sanitize helpers strip unknown fields and coerce types', () => {
  const prefs = pure.sanitizeUserPrefs({ themeMode: 'neon', accentColor: '#FF0000', customBgFileId: 'fid', evil: 1 });
  assertEq(prefs.themeMode, 'auto', 'invalid theme falls back to auto');
  assertEq(prefs.accentColor, '#FF0000', 'accent kept');
  assertEq('evil' in prefs, false, 'unknown pref dropped');

  const ai = pure.sanitizeAiConfig({ enabled: 1, provider: 'unknown', apiUrl: 'https://x.example', model: 'm'.repeat(200) });
  assertEq(ai.enabled, true, 'enabled coerced to boolean');
  assertEq(ai.provider, 'gemini', 'unknown provider falls back to gemini');
  assertEq(ai.model.length, 120, 'model truncated to 120');

  const card = pure.sanitizeAiCardValue({ title: '卡片', apiKey: 'secret', nested: { token: 't', ok: 1 } }, 0);
  assertEq('apiKey' in card, false, 'card secret key stripped');
  assertEq('token' in card.nested, false, 'nested secret key stripped');
  assertEq(card.nested.ok, 1, 'nested normal value kept');
  assertEq(pure.sanitizeAiCardValue({ deep: true }, 99), null, 'over-depth card value dropped');
});

test('store/brand sanitizers coerce dataVersion and usability flags', () => {
  assertEq(pure.sanitizeStore({ storeId: 's1', dataVersion: '7' }).dataVersion, 7, 'store dataVersion coerced to number');
  assertEq(pure.sanitizeStore({ storeId: 's1' }).dataVersion, 0, 'missing store dataVersion becomes 0');
  assertEq(pure.sanitizeBrand({ brandId: 'b1', dataVersion: 3 }).dataVersion, 3, 'brand dataVersion kept');
  assertTrue(pure.isStoreUsable({ storeId: 's1', status: 'active' }), 'active store usable');
  assertEq(pure.isStoreUsable({ storeId: 's1', status: 'archived' }), false, 'archived store not usable');
  assertEq(pure.isStoreUsable({ storeId: 's1', deletedAt: '2026-12-31' }), false, 'deleted store not usable');
  assertTrue(pure.isStoreDeleted({ deletedAt: '2026-12-31' }), 'deletedAt marks deleted');
  assertEq(pure.brandContainerId('b1'), 'brand_b1', 'brand container id format');
});

test('canonicalJson is key-order independent and sha256/password helpers round-trip', () => {
  assertEq(
    pure.canonicalJson({ b: 1, a: { d: 2, c: 3 } }),
    pure.canonicalJson({ a: { c: 3, d: 2 }, b: 1 }),
    'canonical json ignores key order'
  );
  assertEq(pure.sha256Hex('abc'), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad', 'sha256("abc") vector');
  const { salt, hash } = pure.hashPassword('correct horse battery staple');
  assertTrue(pure.verifyPassword('correct horse battery staple', salt, hash), 'password verifies');
  assertEq(pure.verifyPassword('wrong password', salt, hash), false, 'wrong password rejected');
  assertEq(pure.verifyPassword('x', '', ''), false, 'missing salt/hash rejected');
});

// ===== STATIC 静态检查（非行为测试）：只断言关键防护的特征字符串仍在源码中 =====

test('STATIC (source-text guard, not behavior): accessibleStores membership checks present', () => {
  assertTrue(/accessibleStores\.(find|some|filter)/.test(source), 'accessibleStores lookup present');
  assertTrue(/accessibleStores\.some\(\(s\) => s\.storeId ===/.test(source), 'accessibleStores membership check present');
});

test('STATIC (source-text guard, not behavior): dataVersion re-read under sync lock present', () => {
  assertTrue(/acquireSyncLock\(/.test(source), 'sync lock acquisition present');
  assertTrue(/SYNC_BUSY/.test(source), 'sync busy response present');
  assertTrue(/Math\.max\(nextBrandRev, Number\(freshBrand\.dataVersion/.test(source), 'brand dataVersion re-read under lock');
  assertTrue(/Math\.max\(nextStoreRev, Number\(freshStore\.dataVersion/.test(source), 'store dataVersion re-read under lock');
});

test('STATIC (source-text guard, not behavior): batch dedupe and sync data validation wired in push path', () => {
  assertTrue(/seenNewInBatch/.test(source), 'in-batch dedupe set present');
  assertTrue(/validateSyncChangeData\(entityType, itemId, Boolean\(ch\.deleted\), ch\.data\)/.test(source), 'push path validates change data');
  assertTrue(/ENTITY_SCOPE_MAP\[entityType\]/.test(source), 'entity scope whitelist lookup present');
});

console.log('\nSummary: ' + passed + ' passed, ' + failed + ' failed');
if (failed > 0) process.exit(1);

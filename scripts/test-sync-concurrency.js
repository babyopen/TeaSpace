/* eslint-disable no-console */
/**
 * test-sync-concurrency.js — 同步并发行为测试（零依赖）
 * 用内存 mock DB 注入云函数源码（Module._load stub @cloudbase/node-sdk），
 * 真实执行 acquire/renew/ensure/runWriteBatches/writeAuditLog 等服务端函数。
 * 用法：node scripts/test-sync-concurrency.js
 */
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const Module = require('node:module');

const indexPath = path.join(__dirname, '..', 'cloudfunctions', 'teaspace-api', 'index.js');
const source = fs.readFileSync(indexPath, 'utf8');

// ---- 内存 mock DB：支持 where 等值/lt/in、doc、add(唯一键)、update、get、remove ----
function makeDb() {
  const cols = new Map();
  let seq = 0;
  const col = (n) => { if (!cols.has(n)) cols.set(n, []); return cols.get(n); };
  const match = (doc, q) => Object.entries(q).every(([k, v]) => {
    if (v && typeof v === 'object' && v.__op === 'lt') return Number(doc[k] || 0) < v.v;
    if (v && typeof v === 'object' && v.__op === 'in') return v.v.includes(doc[k]);
    return doc[k] === v;
  });
  let auditShouldFail = false;
  const db = {
    command: { lt: (v) => ({ __op: 'lt', v }), in: (v) => ({ __op: 'in', v }), gt: (v) => ({ __op: 'gt', v }), neq: (v) => ({ __op: 'neq', v }) },
    _cols: cols,
    _setAuditFail(v) { auditShouldFail = v; },
    collection(name) {
      const docs = col(name);
      return {
        async add(doc) {
          if (name === 'audit_logs' && auditShouldFail) throw new Error('audit collection unavailable');
          if (name === 'store_items' && docs.some((d) => d.storeId === doc.storeId && d.entityType === doc.entityType && d.itemId === doc.itemId)) {
            const e = new Error('duplicate key'); e.code = 'DUPLICATE'; throw e;
          }
          const d = { _id: `doc${++seq}`, ...doc }; docs.push(d); return { id: d._id };
        },
        where(q) {
          const sel = () => docs.filter((d) => match(d, q));
          return {
            limit() { return this; },
            async get() { return { data: sel().map((d) => ({ ...d })) }; },
            async update(patch) { const s = sel(); s.forEach((d) => Object.assign(d, patch)); return { stats: { updated: s.length } }; },
            async remove() { const s = sel(); s.forEach((d) => docs.splice(docs.indexOf(d), 1)); return { stats: { removed: s.length } }; }
          };
        },
        doc(id) {
          return {
            async update(patch) { const d = docs.find((x) => x._id === id); if (d) Object.assign(d, patch); return { stats: { updated: d ? 1 : 0 } }; },
            async get() { const d = docs.find((x) => x._id === id); return { data: d ? [{ ...d }] : [] }; },
            async remove() { const i = docs.findIndex((x) => x._id === id); if (i >= 0) docs.splice(i, 1); return {}; }
          };
        }
      };
    }
  };
  return db;
}

const db = makeDb();
const tcbStub = { SYMBOL_CURRENT_ENV: 'test', init: () => ({ database: () => db, getTempFileURL: async () => ({ fileList: [] }) }) };
const origLoad = Module._load;
Module._load = function (req, ...rest) {
  if (req === '@cloudbase/node-sdk') return tcbStub;
  if (req === 'nodemailer') return { createTransport: () => ({ sendMail: async () => ({}) }) };
  return origLoad.call(this, req, ...rest);
};
const FNS = ['acquireSyncLock', 'releaseSyncLock', 'renewSyncLock', 'ensureSyncLockFresh',
  'verifySyncLock', 'runWriteBatches', 'writeAuditLog', 'auditFailurePolicy', 'auditWarningFor', 'getUpdateCount'];
const hook = '\n;module.exports.__t = {' + FNS.join(',') + '};\n';
const mod = new Module(indexPath, null);
mod.filename = indexPath; mod.paths = Module._nodeModulePaths(path.dirname(indexPath));
mod._compile(source + hook, indexPath);
Module._load = origLoad;
const T = mod.exports.__t;

let passed = 0; let failed = 0;
async function test(name, fn) {
  try { await fn(); passed += 1; console.log(`ok - ${name}`); }
  catch (e) { failed += 1; console.log(`FAIL - ${name}: ${e.message}`); }
}
function assert(cond, msg) { if (!cond) throw new Error(msg || 'assert'); }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const items = () => db._cols.get('store_items') || [];

(async () => {
  await test('同批10条1条失败：其余9条完成、失败被报告、不启动后续批', async () => {
    const done = [];
    const tasks = Array.from({ length: 15 }, (_, i) => ({
      itemId: `i${i}`,
      run: async () => { await sleep(i === 3 ? 1 : 5); if (i === 3) throw new Error('boom'); done.push(i); }
    }));
    const out = await T.runWriteBatches(tasks, 10);
    assert(out.succeeded === 9, `succeeded=${out.succeeded}`);
    assert(out.failures.length === 1 && out.failures[0].task.itemId === 'i3');
    assert(done.length === 9 && !done.includes(10), '后续批次不应启动');
  });

  await test('写入未完成时锁不释放：allSettled 等齐后才返回', async () => {
    const token = await T.acquireSyncLock('storeA', 'owner1');
    assert(token > 0);
    let releasedAt = 0; let lastWriteAt = 0;
    const tasks = Array.from({ length: 10 }, (_, i) => ({
      itemId: `w${i}`,
      run: async () => { await sleep(i === 0 ? 1 : 40); lastWriteAt = Date.now(); if (i === 0) throw new Error('early fail'); }
    }));
    const out = await T.runWriteBatches(tasks, 10);
    await T.releaseSyncLock('storeA', 'owner1'); releasedAt = Date.now();
    assert(out.failures.length === 1 && out.succeeded === 9);
    assert(releasedAt >= lastWriteAt, '锁必须在全部写入结束后释放');
  });

  await test('锁过期被接管后旧持有者不能续期/保鲜写入', async () => {
    const t1 = await T.acquireSyncLock('storeB', 'old');
    const lock = items().find((d) => d.storeId === 'storeB' && d.entityType === '__sync_lock');
    lock.lockExpiresAt = Date.now() - 1; // 模拟 TTL 过期
    const t2 = await T.acquireSyncLock('storeB', 'new');
    assert(t2 > t1, '接管者 token 应递增');
    assert((await T.renewSyncLock('storeB', 'old', t1)) === 0, '旧持有者续期必须失败');
    assert((await T.ensureSyncLockFresh('storeB', 'old', t1)) === 0, '旧持有者保鲜必须失败');
    assert((await T.verifySyncLock('storeB', 'old')) === false);
    await T.releaseSyncLock('storeB', 'new');
  });

  await test('锁临近过期可续期且 token 递增', async () => {
    const t1 = await T.acquireSyncLock('storeC', 'ownerC');
    const lock = items().find((d) => d.storeId === 'storeC' && d.entityType === '__sync_lock');
    lock.lockExpiresAt = Date.now() + 500;
    const t2 = await T.ensureSyncLockFresh('storeC', 'ownerC', t1);
    assert(t2 === t1 + 1 && lock.lockExpiresAt > Date.now() + 4000);
    await T.releaseSyncLock('storeC', 'ownerC');
  });

  await test('旧延迟写被 rev 条件 fencing 拦截，不覆盖新写', async () => {
    await db.collection('store_items').add({ storeId: 'storeD', entityType: 'inventory', itemId: 'x', rev: 5, data: { qty: 1 } });
    // 新请求已写 rev=8
    await db.collection('store_items').where({ storeId: 'storeD', entityType: 'inventory', itemId: 'x', rev: 5 }).update({ rev: 8, data: { qty: 99 } });
    // 旧持有者延迟写：条件 rev=5 已不成立
    const res = await db.collection('store_items').where({ storeId: 'storeD', entityType: 'inventory', itemId: 'x', rev: 5 }).update({ rev: 6, data: { qty: 2 } });
    assert(T.getUpdateCount(res, 1) === 0, '条件写应被拦截');
    const doc = items().find((d) => d.itemId === 'x');
    assert(doc.rev === 8 && doc.data.qty === 99, '新数据不得被覆盖');
  });

  await test('部分成功后重试收敛且 rev 不重复不倒退', async () => {
    let dataVersion = 0;
    const applied = new Map();
    async function push(ids, failId) {
      const base = dataVersion; dataVersion = base + ids.length; // rev 预留
      const tasks = ids.map((id, i) => ({
        itemId: id,
        run: async () => {
          if (applied.has(id)) return; // 幂等：已应用跳过
          if (id === failId) throw new Error('transient');
          applied.set(id, base + i + 1);
        }
      }));
      return T.runWriteBatches(tasks, 10);
    }
    const first = await push(['a', 'b', 'c'], 'b');
    assert(first.failures.length === 1 && applied.size === 2);
    const dvAfterFirst = dataVersion;
    const retry = await push(['a', 'b', 'c'], null);
    assert(retry.failures.length === 0 && applied.size === 3, '重试应收敛');
    assert(dataVersion >= dvAfterFirst, 'dataVersion 不倒退');
    const revs = [...applied.values()];
    assert(new Set(revs).size === revs.length, 'rev 不重复');
  });

  await test('审计失败按风险策略：delete=block，高危=warn，普通=open', async () => {
    assert(T.auditFailurePolicy('account.delete') === 'block');
    for (const a of ['member.disableAccount', 'brand.transferOwner', 'member.removeFromStore',
      'member.transferStore', 'member.passwordReset', 'account.resetPasswordByEmail']) {
      assert(T.auditFailurePolicy(a) === 'warn', a);
      assert(T.auditWarningFor(a, false).auditWarning, `${a} 失败必须显式告警`);
    }
    assert(T.auditFailurePolicy('store.rename') === 'open');
    assert(!T.auditWarningFor('store.rename', false).auditWarning);
    db._setAuditFail(true);
    const ok = await T.writeAuditLog({ brand: { brandId: 'b' }, user: { userId: 'u' } }, 'member.disableAccount', 'user', 'x', 's', {});
    assert(ok === false, '审计失败应返回 false 供调用方告警/中止');
    db._setAuditFail(false);
    const ok2 = await T.writeAuditLog({ brand: { brandId: 'b' }, user: { userId: 'u' } }, 'member.disableAccount', 'user', 'x', 's', {});
    assert(ok2 === true);
  });

  console.log(`\n${passed} passed, ${failed} failed`);
  process.exit(failed ? 1 : 0);
})();

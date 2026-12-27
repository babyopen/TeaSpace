/**
 * teaspace-api — Tea Space 云端后端（腾讯云开发 CloudBase 云函数 V2）
 *
 * 依赖要求：
 * 1. @cloudbase/node-sdk 4.x
 * 2. 云函数配置 -> 环境变量 -> 开启「API Key 设置」（自动注入 CLOUDBASE_APIKEY）
 * 3. 文档型数据库需提前创建 4 个集合：stores, users, sessions, store_snapshots
 *
 * 角色权限：
 * - owner（店长）：全部读写权限，可创建/管理店员账号、修改门店名称、推送数据快照
 * - viewer（只读）：仅可登录查看、拉取最新门店数据、修改自己密码
 */

const crypto = require('crypto');
const tcb = require('@cloudbase/node-sdk');

const app = tcb.init({
  env: tcb.SYMBOL_CURRENT_ENV
});
const db = app.database();

const COLLECTIONS = ['stores', 'users', 'sessions', 'store_snapshots'];
const SESSION_TTL_MS = 30 * 24 * 60 * 60 * 1000; // 30 天
const VALID_ROLES = new Set(['owner', 'viewer']);

const CORS_HEADERS = {
  'Content-Type': 'application/json; charset=utf-8',
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
  'Access-Control-Allow-Methods': 'POST, GET, OPTIONS'
};

function nowIso() {
  return new Date().toISOString();
}

function randomId(prefix, bytes = 8) {
  return `${prefix}_${crypto.randomBytes(bytes).toString('hex')}`;
}

function normalizeUsername(raw) {
  return String(raw || '').trim().toLowerCase();
}

function isValidUsername(u) {
  return /^[a-z0-9._@-]{3,40}$/.test(u);
}

function hashPassword(password, saltHex) {
  const salt = saltHex || crypto.randomBytes(16).toString('hex');
  const derived = crypto.scryptSync(String(password), salt, 64).toString('hex');
  return { salt, hash: derived };
}

function verifyPassword(password, salt, expectedHash) {
  if (!salt || !expectedHash) return false;
  const derived = crypto.scryptSync(String(password), salt, 64);
  const expected = Buffer.from(String(expectedHash), 'hex');
  if (derived.length !== expected.length) return false;
  return crypto.timingSafeEqual(derived, expected);
}

function sha256Hex(value) {
  return crypto.createHash('sha256').update(String(value)).digest('hex');
}

function sanitizeUser(doc) {
  return {
    userId: doc.userId,
    storeId: doc.storeId,
    username: doc.username,
    displayName: doc.displayName || doc.username,
    role: doc.role,
    active: doc.active !== false,
    createdAt: doc.createdAt || '',
    updatedAt: doc.updatedAt || ''
  };
}

function sanitizeStore(doc) {
  return {
    storeId: doc.storeId,
    name: doc.name || '未命名门店',
    dataVersion: Number(doc.dataVersion || 0),
    createdAt: doc.createdAt || '',
    updatedAt: doc.updatedAt || ''
  };
}

function isHttpEvent(event) {
  return Boolean(event && (event.httpMethod || (event.requestContext && event.requestContext.http)));
}

function formatResponse(body, statusCode = 200, httpMode = false) {
  if (!httpMode) return body;
  return {
    isBase64Encoded: false,
    statusCode,
    headers: CORS_HEADERS,
    body: JSON.stringify(body)
  };
}

function parseInput(event) {
  if (!event || typeof event !== 'object') return {};
  let data = event;
  if (typeof event.body === 'string' && event.body.trim()) {
    try {
      const raw = event.isBase64Encoded
        ? Buffer.from(event.body, 'base64').toString('utf8')
        : event.body;
      data = JSON.parse(raw);
    } catch {
      return { __parseError: '请求体不是合法的 JSON' };
    }
  } else if (event.body && typeof event.body === 'object') {
    data = event.body;
  }

  // 支持从 HTTP Authorization: Bearer <token> 读取 token
  const headers = event.headers || {};
  const authHeader = headers.authorization || headers.Authorization || '';
  if (!data.token && typeof authHeader === 'string' && authHeader.toLowerCase().startsWith('bearer ')) {
    data = { ...data, token: authHeader.slice(7).trim() };
  }
  return data;
}

async function createSession(user) {
  const token = crypto.randomBytes(32).toString('hex');
  const tokenHash = sha256Hex(token);
  const createdAt = nowIso();
  const expiresAt = new Date(Date.now() + SESSION_TTL_MS).toISOString();
  await db.collection('sessions').add({
    tokenHash,
    userId: user.userId,
    storeId: user.storeId,
    role: user.role,
    createdAt,
    expiresAt
  });
  return { token, expiresAt };
}

async function requireAuth(token) {
  if (!token || typeof token !== 'string') {
    return { error: '请先登录', statusCode: 401 };
  }
  const tokenHash = sha256Hex(token.trim());
  const sessRes = await db.collection('sessions').where({ tokenHash }).limit(1).get();
  const sess = (sessRes.data && sessRes.data[0]) || null;
  if (!sess) {
    return { error: '登录已失效，请重新登录', statusCode: 401 };
  }
  if (sess.expiresAt && Date.parse(sess.expiresAt) < Date.now()) {
    await db.collection('sessions').doc(sess._id).remove().catch(() => {});
    return { error: '登录已过期，请重新登录', statusCode: 401 };
  }
  const userRes = await db.collection('users').where({ userId: sess.userId }).limit(1).get();
  const user = (userRes.data && userRes.data[0]) || null;
  if (!user || user.active === false) {
    return { error: '账号不存在或已被停用', statusCode: 403 };
  }
  const storeRes = await db.collection('stores').where({ storeId: user.storeId }).limit(1).get();
  const store = (storeRes.data && storeRes.data[0]) || null;
  if (!store) {
    return { error: '所属门店不存在', statusCode: 404 };
  }
  return { session: sess, user, store };
}

function requireOwner(auth) {
  if (auth.user.role !== 'owner') {
    return { error: '权限不足：仅店长可执行此操作', statusCode: 403 };
  }
  return null;
}

exports.main = async (event) => {
  const httpMode = isHttpEvent(event);
  const method = String((event && (event.httpMethod || (event.requestContext && event.requestContext.http && event.requestContext.http.method))) || '').toUpperCase();

  if (httpMode && method === 'OPTIONS') {
    return {
      isBase64Encoded: false,
      statusCode: 204,
      headers: CORS_HEADERS,
      body: ''
    };
  }

  const input = parseInput(event);
  if (input.__parseError) {
    return formatResponse({ ok: false, error: input.__parseError }, 400, httpMode);
  }

  const action = String(input.action || 'health').trim();

  try {
    // 1. 健康检查
    if (action === 'health') {
      return formatResponse({
        ok: true,
        service: 'teaspace-api',
        version: '2.0.0',
        collections: COLLECTIONS,
        time: nowIso()
      }, 200, httpMode);
    }

    // 2. 注册门店并创建店长账号（owner）
    if (action === 'registerOwner') {
      const storeName = String(input.storeName || '').trim();
      const username = normalizeUsername(input.username);
      const password = String(input.password || '');
      const displayName = String(input.displayName || '店长').trim();

      if (!storeName) {
        return formatResponse({ ok: false, error: '请填写门店名称' }, 400, httpMode);
      }
      if (!isValidUsername(username)) {
        return formatResponse({ ok: false, error: '账号需为 3-40 位字母、数字或 . _ @ -' }, 400, httpMode);
      }
      if (password.length < 6) {
        return formatResponse({ ok: false, error: '密码长度至少 6 位' }, 400, httpMode);
      }

      const existRes = await db.collection('users').where({ username }).limit(1).get();
      if (existRes.data && existRes.data.length > 0) {
        return formatResponse({ ok: false, error: '该账号已存在，请更换账号或直接登录' }, 409, httpMode);
      }

      const now = nowIso();
      const storeId = randomId('st', 6);
      const userId = randomId('u', 6);
      const { salt, hash } = hashPassword(password);

      const storeDoc = {
        storeId,
        name: storeName,
        dataVersion: 0,
        createdAt: now,
        updatedAt: now
      };
      const userDoc = {
        userId,
        storeId,
        username,
        displayName,
        role: 'owner',
        passwordSalt: salt,
        passwordHash: hash,
        active: true,
        createdAt: now,
        updatedAt: now
      };

      await db.collection('stores').add(storeDoc);
      await db.collection('users').add(userDoc);
      const session = await createSession(userDoc);

      return formatResponse({
        ok: true,
        token: session.token,
        expiresAt: session.expiresAt,
        store: sanitizeStore(storeDoc),
        user: sanitizeUser(userDoc)
      }, 200, httpMode);
    }

    // 3. 账号密码登录
    if (action === 'login') {
      const username = normalizeUsername(input.username);
      const password = String(input.password || '');
      if (!username || !password) {
        return formatResponse({ ok: false, error: '请输入账号和密码' }, 400, httpMode);
      }

      const userRes = await db.collection('users').where({ username }).limit(1).get();
      const user = (userRes.data && userRes.data[0]) || null;
      if (!user || !verifyPassword(password, user.passwordSalt, user.passwordHash)) {
        return formatResponse({ ok: false, error: '账号或密码错误' }, 401, httpMode);
      }
      if (user.active === false) {
        return formatResponse({ ok: false, error: '该账号已被停用，请联系店长' }, 403, httpMode);
      }

      const storeRes = await db.collection('stores').where({ storeId: user.storeId }).limit(1).get();
      const store = (storeRes.data && storeRes.data[0]) || null;
      if (!store) {
        return formatResponse({ ok: false, error: '所属门店不存在' }, 404, httpMode);
      }

      const session = await createSession(user);
      return formatResponse({
        ok: true,
        token: session.token,
        expiresAt: session.expiresAt,
        store: sanitizeStore(store),
        user: sanitizeUser(user)
      }, 200, httpMode);
    }

    // ===== 以下接口均需登录 =====
    const auth = await requireAuth(input.token);
    if (auth.error) {
      return formatResponse({ ok: false, error: auth.error }, auth.statusCode, httpMode);
    }

    // 4. 获取当前登录态
    if (action === 'me') {
      return formatResponse({
        ok: true,
        store: sanitizeStore(auth.store),
        user: sanitizeUser(auth.user)
      }, 200, httpMode);
    }

    // 5. 退出登录
    if (action === 'logout') {
      await db.collection('sessions').doc(auth.session._id).remove().catch(() => {});
      return formatResponse({ ok: true }, 200, httpMode);
    }

    // 6. 修改自己密码
    if (action === 'changePassword') {
      const oldPassword = String(input.oldPassword || '');
      const newPassword = String(input.newPassword || '');
      if (!verifyPassword(oldPassword, auth.user.passwordSalt, auth.user.passwordHash)) {
        return formatResponse({ ok: false, error: '原密码不正确' }, 400, httpMode);
      }
      if (newPassword.length < 6) {
        return formatResponse({ ok: false, error: '新密码长度至少 6 位' }, 400, httpMode);
      }
      const { salt, hash } = hashPassword(newPassword);
      await db.collection('users').doc(auth.user._id).update({
        passwordSalt: salt,
        passwordHash: hash,
        updatedAt: nowIso()
      });
      return formatResponse({ ok: true }, 200, httpMode);
    }

    // 7. 拉取门店云端数据快照（所有角色可读）
    if (action === 'pullData') {
      const snapRes = await db.collection('store_snapshots')
        .where({ storeId: auth.store.storeId })
        .limit(1)
        .get();
      const snap = (snapRes.data && snapRes.data[0]) || null;
      return formatResponse({
        ok: true,
        storeId: auth.store.storeId,
        storeName: auth.store.name,
        dataVersion: snap ? Number(snap.dataVersion || 0) : Number(auth.store.dataVersion || 0),
        updatedAt: snap ? (snap.updatedAt || '') : '',
        updatedBy: snap ? (snap.updatedBy || '') : '',
        payload: snap ? (snap.payload || null) : null
      }, 200, httpMode);
    }

    // 7b. 飞鹅云标签打印机代理（解决 Web 端 CORS 跨域；所有已登录门店成员可用）
    if (action === 'feieProxy') {
      const ALLOWED_APIS = new Set(['Open_queryPrinterStatus', 'Open_printLabelMsg']);
      const apiname = String(input.apiname || '').trim();
      if (!ALLOWED_APIS.has(apiname)) {
        return formatResponse({ ok: false, error: '不支持的打印接口' }, 400, httpMode);
      }

      const apiUrl = String(input.apiUrl || process.env.FEIE_API_URL || 'https://api.de.feieyun.com:443/Api/Open/').trim();
      let parsedUrl;
      try {
        parsedUrl = new URL(apiUrl);
      } catch {
        return formatResponse({ ok: false, error: '飞鹅接口地址格式不正确' }, 400, httpMode);
      }
      const host = parsedUrl.hostname.toLowerCase();
      const isAllowedHost = host === 'feieyun.com' || host.endsWith('.feieyun.com') || host === 'feieyun.cn' || host.endsWith('.feieyun.cn');
      if (parsedUrl.protocol !== 'https:' || !isAllowedHost) {
        return formatResponse({ ok: false, error: '仅允许代理官方飞鹅云 HTTPS 接口地址' }, 400, httpMode);
      }

      const user = String(input.user || process.env.FEIE_USER || '').trim();
      const ukey = String(input.ukey || process.env.FEIE_UKEY || '').trim();
      const sn = String(input.sn || process.env.FEIE_SN || '').trim();
      if (!user || !ukey || !sn) {
        return formatResponse({ ok: false, error: '缺少飞鹅 USER、UKEY 或打印机 SN' }, 400, httpMode);
      }

      const stime = String(Math.floor(Date.now() / 1000));
      const sig = crypto.createHash('sha1').update(`${user}${ukey}${stime}`).digest('hex');
      const params = new URLSearchParams({
        user,
        stime,
        sig,
        apiname,
        sn
      });

      if (apiname === 'Open_printLabelMsg') {
        const content = String(input.content || '').trim();
        if (!content) {
          return formatResponse({ ok: false, error: '打印内容不能为空' }, 400, httpMode);
        }
        const timesRaw = Number(input.times || 1);
        const times = Number.isFinite(timesRaw) ? Math.max(1, Math.min(20, Math.round(timesRaw))) : 1;
        params.set('content', content);
        params.set('times', String(times));
      }

      let feieResp;
      try {
        feieResp = await fetch(parsedUrl.toString(), {
          method: 'POST',
          headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
          body: params.toString(),
          signal: AbortSignal.timeout(8000)
        });
      } catch (fetchErr) {
        if (fetchErr && (fetchErr.name === 'TimeoutError' || fetchErr.name === 'AbortError')) {
          return formatResponse({ ok: false, error: '飞鹅接口响应超时（超过 8 秒），请稍后重试' }, 504, httpMode);
        }
        throw fetchErr;
      }
      const text = await feieResp.text();
      let json = null;
      try {
        json = text ? JSON.parse(text) : {};
      } catch {
        return formatResponse({ ok: false, error: `飞鹅接口返回异常（HTTP ${feieResp.status}）` }, 502, httpMode);
      }

      if (json && json.ret === 0) {
        return formatResponse({ ok: true, data: json.data, msg: json.msg || 'ok' }, 200, httpMode);
      }
      const errMsg = (json && json.msg) || `飞鹅返回错误码 ${json ? json.ret : feieResp.status}`;
      return formatResponse({ ok: false, error: errMsg, msg: errMsg, ret: json ? json.ret : feieResp.status }, 200, httpMode);
    }

    // ===== 以下接口仅店长（owner）可调用 =====
    const ownerErr = requireOwner(auth);
    if (ownerErr) {
      return formatResponse({ ok: false, error: ownerErr.error }, ownerErr.statusCode, httpMode);
    }

    // 8. 修改门店名称
    if (action === 'updateStoreName') {
      const name = String(input.name || input.storeName || '').trim();
      if (!name) {
        return formatResponse({ ok: false, error: '门店名称不能为空' }, 400, httpMode);
      }
      const now = nowIso();
      await db.collection('stores').doc(auth.store._id).update({ name, updatedAt: now });
      return formatResponse({
        ok: true,
        store: sanitizeStore({ ...auth.store, name, updatedAt: now })
      }, 200, httpMode);
    }

    // 9. 查看成员列表
    if (action === 'listMembers') {
      const listRes = await db.collection('users')
        .where({ storeId: auth.store.storeId })
        .limit(100)
        .get();
      const members = (listRes.data || []).map(sanitizeUser);
      return formatResponse({ ok: true, members }, 200, httpMode);
    }

    // 10. 店长创建新角色账号
    if (action === 'createMember') {
      const username = normalizeUsername(input.username);
      const password = String(input.password || '');
      const displayName = String(input.displayName || '').trim() || username;
      const role = VALID_ROLES.has(input.role) ? input.role : 'viewer';

      if (!isValidUsername(username)) {
        return formatResponse({ ok: false, error: '账号需为 3-40 位字母、数字或 . _ @ -' }, 400, httpMode);
      }
      if (password.length < 6) {
        return formatResponse({ ok: false, error: '初始密码长度至少 6 位' }, 400, httpMode);
      }

      const existRes = await db.collection('users').where({ username }).limit(1).get();
      if (existRes.data && existRes.data.length > 0) {
        return formatResponse({ ok: false, error: '该账号已存在，请换一个账号名' }, 409, httpMode);
      }

      const now = nowIso();
      const { salt, hash } = hashPassword(password);
      const userDoc = {
        userId: randomId('u', 6),
        storeId: auth.store.storeId,
        username,
        displayName,
        role,
        passwordSalt: salt,
        passwordHash: hash,
        active: true,
        createdAt: now,
        updatedAt: now
      };
      await db.collection('users').add(userDoc);
      return formatResponse({ ok: true, member: sanitizeUser(userDoc) }, 200, httpMode);
    }

    // 11. 店长更新成员信息 / 角色 / 启用状态 / 重置密码
    if (action === 'updateMember') {
      const targetUserId = String(input.userId || '').trim();
      if (!targetUserId) {
        return formatResponse({ ok: false, error: '缺少 userId' }, 400, httpMode);
      }

      const targetRes = await db.collection('users')
        .where({ userId: targetUserId, storeId: auth.store.storeId })
        .limit(1)
        .get();
      const target = (targetRes.data && targetRes.data[0]) || null;
      if (!target) {
        return formatResponse({ ok: false, error: '未找到该成员' }, 404, httpMode);
      }

      const patch = { updatedAt: nowIso() };
      if (input.displayName !== undefined) {
        patch.displayName = String(input.displayName).trim() || target.username;
      }
      if (input.role !== undefined) {
        if (!VALID_ROLES.has(input.role)) {
          return formatResponse({ ok: false, error: '角色仅支持 owner 或 viewer' }, 400, httpMode);
        }
        patch.role = input.role;
      }
      if (input.active !== undefined) {
        patch.active = Boolean(input.active);
      }
      if (input.password !== undefined && String(input.password) !== '') {
        if (String(input.password).length < 6) {
          return formatResponse({ ok: false, error: '密码长度至少 6 位' }, 400, httpMode);
        }
        const { salt, hash } = hashPassword(input.password);
        patch.passwordSalt = salt;
        patch.passwordHash = hash;
      }

      // 防止停用或降级门店最后一个可用店长
      const nextRole = patch.role !== undefined ? patch.role : target.role;
      const nextActive = patch.active !== undefined ? patch.active : (target.active !== false);
      if (target.role === 'owner' && (nextRole !== 'owner' || !nextActive)) {
        const ownersRes = await db.collection('users')
          .where({ storeId: auth.store.storeId, role: 'owner' })
          .limit(50)
          .get();
        const activeOwners = (ownersRes.data || []).filter((u) => u.active !== false);
        if (activeOwners.length <= 1) {
          return formatResponse({ ok: false, error: '不能降级或停用最后一个店长账号' }, 400, httpMode);
        }
      }

      await db.collection('users').doc(target._id).update(patch);
      // 若停用或重置密码，立即注销该成员的历史会话
      if (patch.active === false || patch.passwordHash) {
        await db.collection('sessions').where({ userId: target.userId }).remove().catch(() => {});
      }

      return formatResponse({ ok: true, member: sanitizeUser({ ...target, ...patch }) }, 200, httpMode);
    }

    // 12. 推送门店业务数据快照（带 dataVersion 乐观锁）
    if (action === 'pushData') {
      const payload = input.payload;
      if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
        return formatResponse({ ok: false, error: 'payload 必须为对象' }, 400, httpMode);
      }

      const snapRes = await db.collection('store_snapshots')
        .where({ storeId: auth.store.storeId })
        .limit(1)
        .get();
      const snap = (snapRes.data && snapRes.data[0]) || null;
      const currentVersion = snap ? Number(snap.dataVersion || 0) : Number(auth.store.dataVersion || 0);
      const expectedVersion = input.expectedVersion;

      if (expectedVersion !== undefined && expectedVersion !== null && Number(expectedVersion) !== currentVersion) {
        return formatResponse({
          ok: false,
          code: 'VERSION_CONFLICT',
          error: '云端已有更新版本，请先拉取最新数据后再提交',
          currentVersion
        }, 409, httpMode);
      }

      const nextVersion = currentVersion + 1;
      const now = nowIso();
      const updatedBy = auth.user.displayName || auth.user.username;

      if (snap) {
        await db.collection('store_snapshots').doc(snap._id).update({
          payload,
          dataVersion: nextVersion,
          updatedAt: now,
          updatedBy
        });
      } else {
        await db.collection('store_snapshots').add({
          storeId: auth.store.storeId,
          payload,
          dataVersion: nextVersion,
          updatedAt: now,
          updatedBy
        });
      }
      await db.collection('stores').doc(auth.store._id).update({
        dataVersion: nextVersion,
        updatedAt: now
      });

      return formatResponse({
        ok: true,
        dataVersion: nextVersion,
        updatedAt: now,
        updatedBy
      }, 200, httpMode);
    }

    return formatResponse({ ok: false, error: `未知的 action: ${action}` }, 400, httpMode);
  } catch (err) {
    const msg = err && err.message ? err.message : String(err);
    return formatResponse({ ok: false, error: msg }, 500, httpMode);
  }
};

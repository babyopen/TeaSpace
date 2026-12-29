/**
 * teaspace-api — Tea Space 云端后端（腾讯云开发 CloudBase 云函数 V2）
 *
 * 依赖要求：
 * 1. @cloudbase/node-sdk 4.x
 * 2. 云函数配置 -> 环境变量 -> 开启「API Key 设置」（自动注入 CLOUDBASE_APIKEY）
 * 3. 文档型数据库需提前创建 6 个集合：stores, users, sessions, store_snapshots, store_items, email_codes（store_items 用于增量同步，email_codes 用于邮箱验证码）
 *
 * 角色权限：
 * - owner（店长）：全部读写权限，可创建/管理店员账号、修改门店名称、推送数据快照
 * - viewer（只读）：仅可登录查看、拉取最新门店数据、修改自己密码
 */

const crypto = require('crypto');
const tcb = require('@cloudbase/node-sdk');
const nodemailer = require('nodemailer');

const app = tcb.init({
  env: tcb.SYMBOL_CURRENT_ENV
});
const db = app.database();

const COLLECTIONS = ['stores', 'users', 'sessions', 'store_snapshots', 'store_items', 'email_codes', 'user_ai_messages'];
const MAX_AVATAR_LEN = 260 * 1024; // ~195KB JPEG base64
const MAX_BG_BYTES = 2 * 1024 * 1024; // 2MB
const MAX_AI_MESSAGES = 100;
const VALID_THEME_MODES = new Set(['auto', 'light', 'dark']);
const EMAIL_CODE_TTL_MS = 10 * 60 * 1000; // 10 分钟
const EMAIL_CODE_COOLDOWN_MS = 60 * 1000; // 60 秒发送冷却
const EMAIL_CODE_MAX_ATTEMPTS = 5;
const VALID_EMAIL_PURPOSES = new Set(['bind', 'reset', 'login']);
const SYNC_ENTITY_CONFIG = [
  { key: 'recipes', entityType: 'recipe' },
  { key: 'inventory', entityType: 'inventory' },
  { key: 'batches', entityType: 'batch' },
  { key: 'sopDocs', entityType: 'sopDoc' },
  { key: 'stocktakeLogs', entityType: 'stocktakeLog' }
];
const VALID_ENTITY_TYPES = new Set(['recipe', 'inventory', 'batch', 'sopDoc', 'stocktakeLog', 'settings']);
const SYNC_PAGE_SIZE = 500;
const SESSION_TTL_MS = 30 * 24 * 60 * 60 * 1000; // 30 天
const VALID_ROLES = new Set(['owner', 'viewer']);
const FEIE_REGION_URLS = {
  cn: 'https://api.feieyun.cn/Api/Open/',
  intl: 'https://api.de.feieyun.com:443/Api/Open/'
};

function resolveFeieApiUrl(input) {
  const region = String((input && input.region) || '').trim().toLowerCase();
  if (region && FEIE_REGION_URLS[region]) {
    return FEIE_REGION_URLS[region];
  }
  return String((input && input.apiUrl) || process.env.FEIE_API_URL || FEIE_REGION_URLS.cn).trim();
}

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

function isDuplicateKeyError(err) {
  if (!err) return false;
  const code = String(err.code || err.errCode || (err.originalError && err.originalError.code) || '');
  const msg = String(err.message || err.errMsg || (err.originalError && err.originalError.message) || '');
  return (
    code === '11000' ||
    code === '23505' ||
    code === 'DUPLICATE_KEY' ||
    /E11000|23505|duplicate key|unique constraint/i.test(msg)
  );
}

function normalizeEmail(raw) {
  return String(raw || '').trim().toLowerCase();
}

function isValidEmail(email) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email) && email.length <= 120;
}

function generateEmailCode() {
  return String(crypto.randomInt(100000, 1000000));
}

const __smtpTransporterCache = { key: '', transporter: null, from: '' };
const __emailCooldownMemory = new Map();

function getSmtpTransporter() {
  const host = String(process.env.SMTP_HOST || '').trim();
  const portRaw = Number(process.env.SMTP_PORT || 465);
  const port = Number.isFinite(portRaw) && portRaw > 0 ? portRaw : 465;
  const secureEnv = String(process.env.SMTP_SECURE || '').trim().toLowerCase();
  const secure = secureEnv === 'true' || secureEnv === '1'
    ? true
    : (secureEnv === 'false' || secureEnv === '0' ? false : port === 465);
  const user = String(process.env.SMTP_USER || '').trim();
  const pass = String(process.env.SMTP_PASS || '').trim();
  if (!host || !user || !pass) {
    return { error: '云端未配置 SMTP_HOST / SMTP_USER / SMTP_PASS 环境变量' };
  }
  const fromName = String(process.env.SMTP_FROM_NAME || 'Tea Space').trim() || 'Tea Space';
  const cacheKey = `${host}:${port}:${secure}:${user}:${fromName}`;
  if (__smtpTransporterCache.transporter && __smtpTransporterCache.key === cacheKey) {
    return { transporter: __smtpTransporterCache.transporter, from: __smtpTransporterCache.from };
  }
  const transporter = nodemailer.createTransport({
    host,
    port,
    secure,
    auth: { user, pass },
    connectionTimeout: 8000,
    greetingTimeout: 8000,
    socketTimeout: 10000
  });
  const from = `"${fromName.replace(/["\r\n]/g, '')}" <${user}>`;
  __smtpTransporterCache.key = cacheKey;
  __smtpTransporterCache.transporter = transporter;
  __smtpTransporterCache.from = from;
  return { transporter, from };
}

async function isEmailTakenByOther(email, excludeUserId) {
  const existRes = await db.collection('users')
    .where({ email, emailVerified: true })
    .limit(5)
    .get();
  return (existRes.data || []).some((u) => u.userId !== excludeUserId);
}

async function sendVerificationEmail(toEmail, code, purpose) {
  const smtp = getSmtpTransporter();
  if (smtp.error) {
    throw new Error(smtp.error);
  }
  const purposeLabel = purpose === 'bind'
    ? '绑定邮箱'
    : (purpose === 'reset' ? '重置登录密码' : '邮箱验证码登录');
  await smtp.transporter.sendMail({
    from: smtp.from,
    to: toEmail,
    subject: `【Tea Space】${purposeLabel}验证码：${code}`,
    text: `您正在进行「${purposeLabel}」操作，验证码为：${code}（10 分钟内有效）。如非本人操作，请忽略此邮件。`,
    html: `<div style="font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;line-height:1.6;color:#222;"><p>您正在进行 <strong>${purposeLabel}</strong> 操作，验证码为：</p><p style="font-size:28px;font-weight:700;letter-spacing:4px;color:#007AFF;margin:16px 0;">${code}</p><p style="font-size:13px;color:#666;">验证码 10 分钟内有效。如非本人操作，请忽略此邮件。</p></div>`
  });
}

async function verifyAndConsumeEmailCode(email, purpose, code) {
  const cleanCode = String(code || '').trim();
  if (!/^\d{6}$/.test(cleanCode)) {
    return { ok: false, error: '请输入 6 位数字验证码', statusCode: 400 };
  }
  const res = await db.collection('email_codes')
    .where({ email, purpose, used: false })
    .orderBy('createdAt', 'desc')
    .limit(1)
    .get();
  const record = (res.data && res.data[0]) || null;
  if (!record) {
    return { ok: false, error: '验证码不存在或已使用，请重新获取', statusCode: 400 };
  }
  if (record.expiresAt && Date.parse(record.expiresAt) < Date.now()) {
    await db.collection('email_codes').doc(record._id).update({ used: true }).catch(() => {});
    return { ok: false, error: '验证码已过期，请重新获取', statusCode: 400 };
  }
  const attempts = Number(record.attempts || 0);
  if (attempts >= EMAIL_CODE_MAX_ATTEMPTS) {
    await db.collection('email_codes').doc(record._id).update({ used: true }).catch(() => {});
    return { ok: false, error: '错误次数过多，请重新获取验证码', statusCode: 429 };
  }
  const expected = Buffer.from(String(record.codeHash || ''), 'hex');
  const actual = Buffer.from(sha256Hex(cleanCode), 'hex');
  const match = expected.length === actual.length && crypto.timingSafeEqual(expected, actual);
  if (!match) {
    // 原子自增 attempts，防止并发请求通过"查后写"互相覆盖来绕过错误次数上限
    await db.collection('email_codes')
      .where({ _id: record._id, used: false })
      .update({ attempts: db.command.inc(1) })
      .catch(() => {});
    return { ok: false, error: '验证码不正确', statusCode: 400 };
  }
  // 原子条件消费，防止并发请求重放同一验证码
  const consumeRes = await db.collection('email_codes')
    .where({ _id: record._id, used: false })
    .update({ used: true, usedAt: nowIso() });
  const updatedCount = Number(
    (consumeRes && consumeRes.stats && consumeRes.stats.updated !== undefined)
      ? consumeRes.stats.updated
      : (consumeRes && consumeRes.updated !== undefined ? consumeRes.updated : 1)
  );
  if (updatedCount === 0) {
    return { ok: false, error: '验证码已被使用，请重新获取', statusCode: 400 };
  }
  return { ok: true, record };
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

function getDataEncryptKey() {
  const raw = String(process.env.DATA_ENCRYPT_KEY || process.env.CLOUDBASE_APIKEY || '').trim();
  if (!raw) return null;
  return crypto.createHash('sha256').update(`teaspace_enc_v1:${raw}`).digest();
}

function encryptSecretObj(obj) {
  if (!obj || typeof obj !== 'object') return null;
  const key = getDataEncryptKey();
  if (!key) {
    return { alg: 'plain', data: obj };
  }
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
  const json = JSON.stringify(obj);
  const enc = Buffer.concat([cipher.update(json, 'utf8'), cipher.final()]);
  const tag = cipher.getAuthTag();
  return {
    alg: 'aes-256-gcm',
    iv: iv.toString('base64'),
    tag: tag.toString('base64'),
    ct: enc.toString('base64')
  };
}

function decryptSecretObj(enc) {
  if (!enc || typeof enc !== 'object') return null;
  if (enc.alg === 'plain' && enc.data && typeof enc.data === 'object') return enc.data;
  if (enc.alg !== 'aes-256-gcm' || !enc.iv || !enc.tag || !enc.ct) return null;
  const key = getDataEncryptKey();
  if (!key) return null;
  try {
    const decipher = crypto.createDecipheriv('aes-256-gcm', key, Buffer.from(enc.iv, 'base64'));
    decipher.setAuthTag(Buffer.from(enc.tag, 'base64'));
    const dec = Buffer.concat([decipher.update(Buffer.from(enc.ct, 'base64')), decipher.final()]);
    const parsed = JSON.parse(dec.toString('utf8'));
    return parsed && typeof parsed === 'object' ? parsed : null;
  } catch {
    return null;
  }
}

function sanitizeAvatarDataUrl(raw) {
  const s = String(raw || '').trim();
  if (!s) return '';
  if (!/^data:image\/(png|jpe?g|webp|gif);base64,/i.test(s)) return '';
  if (s.length > MAX_AVATAR_LEN) return '';
  return s;
}

function sanitizeUserPrefs(raw) {
  const p = raw && typeof raw === 'object' ? raw : {};
  const themeMode = VALID_THEME_MODES.has(p.themeMode) ? p.themeMode : 'auto';
  const accentColor = String(p.accentColor || '').trim().slice(0, 32);
  const customBgFileId = String(p.customBgFileId || '').trim().slice(0, 300);
  return { themeMode, accentColor, customBgFileId };
}

function sanitizeAiConfig(raw) {
  const a = raw && typeof raw === 'object' ? raw : {};
  const provider = a.provider === 'openai' ? 'openai' : 'gemini';
  return {
    enabled: Boolean(a.enabled),
    provider,
    apiUrl: String(a.apiUrl || '').trim().slice(0, 300),
    apiKey: String(a.apiKey || '').trim().slice(0, 300),
    model: String(a.model || '').trim().slice(0, 120)
  };
}

function sanitizeAiMessages(raw) {
  if (!Array.isArray(raw)) return [];
  const sliced = raw.slice(-MAX_AI_MESSAGES);
  return sliced.map((m) => {
    if (!m || typeof m !== 'object') return null;
    const item = {
      id: String(m.id || randomId('msg', 4)).slice(0, 80),
      role: m.role === 'user' || m.isUser ? 'user' : 'assistant',
      isUser: Boolean(m.isUser || m.role === 'user'),
      text: String(m.text || '').slice(0, 16000),
      source: m.source === 'cloud' ? 'cloud' : 'local',
      time: String(m.time || nowIso()).slice(0, 48)
    };
    if (Array.isArray(m.cards) && m.cards.length > 0) {
      item.cards = m.cards.slice(0, 20);
    }
    return item;
  }).filter(Boolean);
}

async function getTempBgUrl(fileId) {
  const fid = String(fileId || '').trim();
  if (!fid) return '';
  try {
    const res = await app.getTempFileURL({ fileList: [fid] });
    const item = res && Array.isArray(res.fileList) ? res.fileList[0] : null;
    if (item && item.tempFileURL) return String(item.tempFileURL);
    return '';
  } catch (err) {
    console.warn('[teaspace-api] getTempBgUrl failed:', err && err.message ? err.message : err);
    return '';
  }
}

// 校验云存储 fileID 是否属于当前用户的背景图目录，防止跨用户读/删他人文件
function isOwnedBgFileId(fileId, userId) {
  const fid = String(fileId || '').trim();
  const uid = String(userId || '').trim();
  if (!fid || !uid) return false;
  // CloudBase fileID 形如：cloudbase://env-id/xxx 或 fileId 内含存储路径 user-bg/{uid}/...
  // 兼容两种写法：直接路径 或 包含 user-bg/{uid} 片段
  const expectedSeg = `user-bg/${uid}/`;
  return fid.includes(expectedSeg);
}

function sanitizeUser(doc) {
  return {
    userId: doc.userId,
    storeId: doc.storeId,
    username: doc.username,
    displayName: doc.displayName || doc.username,
    phone: String(doc.phone || ''),
    avatar: sanitizeAvatarDataUrl(doc.avatar),
    role: doc.role,
    email: doc.email || '',
    emailVerified: Boolean(doc.emailVerified),
    active: doc.active !== false,
    createdAt: doc.createdAt || '',
    updatedAt: doc.updatedAt || ''
  };
}

async function buildSelfUserPayload(doc) {
  const base = sanitizeUser(doc);
  const prefs = sanitizeUserPrefs(doc.prefs);
  // 仅当 fileID 属于当前用户时才生成临时下载 URL，防止跨用户读他人文件
  const customBgFileId = prefs.customBgFileId && isOwnedBgFileId(prefs.customBgFileId, base.userId)
    ? prefs.customBgFileId
    : '';
  const customBgUrl = customBgFileId ? await getTempBgUrl(customBgFileId) : '';
  const decryptedAi = doc.aiConfigEnc ? decryptSecretObj(doc.aiConfigEnc) : null;
  return {
    ...base,
    prefs: {
      themeMode: prefs.themeMode,
      accentColor: prefs.accentColor,
      customBgFileId,
      customBgUrl
    },
    aiConfig: decryptedAi ? sanitizeAiConfig(decryptedAi) : null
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

  // 支持从 HTTP Authorization: Bearer <token>（大小写不敏感）读取 token
  const headers = event.headers || {};
  const authKey = Object.keys(headers).find((k) => k.toLowerCase() === 'authorization');
  const authHeader = (authKey && headers[authKey]) || '';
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
        version: '2.4.0',
        capabilities: ['snapshot', 'incrementalSync', 'feieProxy', 'bindPrinter', 'emailAuth', 'userSync', 'cloudStorageBg'],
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

      const storeAddRes = await db.collection('stores').add(storeDoc);
      try {
        await db.collection('users').add(userDoc);
      } catch (userAddErr) {
        if (storeAddRes && storeAddRes.id) {
          await db.collection('stores').doc(storeAddRes.id).remove().catch((rbErr) => {
            console.warn('[teaspace-api] registerOwner rollback store failed:', rbErr && rbErr.message ? rbErr.message : rbErr);
          });
        }
        if (isDuplicateKeyError(userAddErr)) {
          return formatResponse({ ok: false, error: '该账号已存在，请更换账号或直接登录' }, 409, httpMode);
        }
        throw userAddErr;
      }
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
        user: await buildSelfUserPayload(user)
      }, 200, httpMode);
    }

    // 3b. 发送邮箱验证码（bind 需登录，reset/login 免登录）
    if (action === 'sendEmailCode') {
      const purpose = String(input.purpose || '').trim();
      const email = normalizeEmail(input.email);
      if (!VALID_EMAIL_PURPOSES.has(purpose)) {
        return formatResponse({ ok: false, error: '无效的验证码用途' }, 400, httpMode);
      }
      if (!isValidEmail(email)) {
        return formatResponse({ ok: false, error: '请输入有效的邮箱地址' }, 400, httpMode);
      }

      if (purpose === 'bind') {
        const bindAuth = await requireAuth(input.token);
        if (bindAuth.error) {
          return formatResponse({ ok: false, error: bindAuth.error }, bindAuth.statusCode, httpMode);
        }
        const takenByOther = await isEmailTakenByOther(email, bindAuth.user.userId);
        if (takenByOther) {
          return formatResponse({ ok: false, error: '该邮箱已被其他账号绑定' }, 409, httpMode);
        }
      }

      // 60 秒发送冷却（同时维护内存冷却，避免未绑定邮箱不写库导致的枚举差异）
      const cooldownKey = `${email}:${purpose}`;
      const memLastTs = __emailCooldownMemory.get(cooldownKey) || 0;
      const memElapsed = Date.now() - memLastTs;
      if (memLastTs && memElapsed < EMAIL_CODE_COOLDOWN_MS) {
        const waitSec = Math.max(1, Math.ceil((EMAIL_CODE_COOLDOWN_MS - memElapsed) / 1000));
        return formatResponse({ ok: false, error: `发送过于频繁，请 ${waitSec} 秒后重试` }, 429, httpMode);
      }
      const lastRes = await db.collection('email_codes')
        .where({ email, purpose })
        .orderBy('createdAt', 'desc')
        .limit(1)
        .get()
        .catch(() => ({ data: [] }));
      const last = (lastRes.data || [])[0];
      if (last && last.createdAt) {
        const elapsed = Date.now() - Date.parse(last.createdAt);
        if (Number.isFinite(elapsed) && elapsed < EMAIL_CODE_COOLDOWN_MS) {
          const waitSec = Math.max(1, Math.ceil((EMAIL_CODE_COOLDOWN_MS - elapsed) / 1000));
          return formatResponse({ ok: false, error: `发送过于频繁，请 ${waitSec} 秒后重试` }, 429, httpMode);
        }
      }

      if (purpose === 'reset' || purpose === 'login') {
        const uRes = await db.collection('users')
          .where({ email, emailVerified: true })
          .limit(1)
          .get();
        const target = (uRes.data || [])[0];
        if (!target) {
          // 防枚举：记录内存冷却并返回统一成功文案，不实际发信
          __emailCooldownMemory.set(cooldownKey, Date.now());
          return formatResponse({ ok: true, message: '若该邮箱已绑定账号，验证码已发送至邮箱' }, 200, httpMode);
        }
      }

      // 顺手清理该邮箱已过期的历史验证码记录
      const nowMs = Date.now();
      const now = nowIso();
      await db.collection('email_codes')
        .where({ email, expiresAt: db.command.lt(now) })
        .remove()
        .catch(() => {});

      const code = generateEmailCode();
      const addRes = await db.collection('email_codes').add({
        email,
        purpose,
        codeHash: sha256Hex(code),
        attempts: 0,
        used: false,
        createdAt: now,
        expiresAt: new Date(nowMs + EMAIL_CODE_TTL_MS).toISOString()
      });

      try {
        await sendVerificationEmail(email, code, purpose);
        __emailCooldownMemory.set(cooldownKey, Date.now());
      } catch (mailErr) {
        if (addRes && addRes.id) {
          await db.collection('email_codes').doc(addRes.id).remove().catch(() => {});
        }
        console.error('[teaspace-api] sendVerificationEmail failed:', mailErr && mailErr.message ? mailErr.message : mailErr);
        return formatResponse({ ok: false, error: '验证码邮件发送失败，请检查 SMTP 配置或稍后重试' }, 500, httpMode);
      }

      return formatResponse({
        ok: true,
        message: purpose === 'bind' ? '验证码已发送至邮箱，请注意查收' : '若该邮箱已绑定账号，验证码已发送至邮箱'
      }, 200, httpMode);
    }

    // 3c. 通过邮箱验证码重置密码（免登录）
    if (action === 'resetPasswordByEmail') {
      const email = normalizeEmail(input.email);
      const newPassword = String(input.newPassword || '');
      if (!isValidEmail(email)) {
        return formatResponse({ ok: false, error: '请输入有效的邮箱地址' }, 400, httpMode);
      }
      if (newPassword.length < 6) {
        return formatResponse({ ok: false, error: '新密码长度至少 6 位' }, 400, httpMode);
      }
      const uRes = await db.collection('users')
        .where({ email, emailVerified: true })
        .limit(1)
        .get();
      const user = (uRes.data || [])[0];
      if (!user) {
        return formatResponse({ ok: false, error: '验证码无效或已过期' }, 400, httpMode);
      }
      const verify = await verifyAndConsumeEmailCode(email, 'reset', input.code);
      if (!verify.ok) {
        return formatResponse({ ok: false, error: verify.error }, verify.statusCode || 400, httpMode);
      }
      const { salt, hash } = hashPassword(newPassword);
      await db.collection('users').doc(user._id).update({
        passwordSalt: salt,
        passwordHash: hash,
        updatedAt: nowIso()
      });
      // 重置密码后失效该账号全部旧会话
      await db.collection('sessions').where({ userId: user.userId }).remove().catch((err) => {
        console.warn('[teaspace-api] resetPasswordByEmail revoke sessions failed:', err && err.message ? err.message : err);
      });
      return formatResponse({ ok: true, message: '密码已重置，请使用新密码登录' }, 200, httpMode);
    }

    // 3d. 通过邮箱验证码直接登录（免登录）
    if (action === 'loginByEmailCode') {
      const email = normalizeEmail(input.email);
      if (!isValidEmail(email)) {
        return formatResponse({ ok: false, error: '请输入有效的邮箱地址' }, 400, httpMode);
      }
      const verify = await verifyAndConsumeEmailCode(email, 'login', input.code);
      if (!verify.ok) {
        return formatResponse({ ok: false, error: verify.error }, verify.statusCode || 400, httpMode);
      }
      const uRes = await db.collection('users')
        .where({ email, emailVerified: true })
        .limit(1)
        .get();
      const user = (uRes.data || [])[0];
      if (!user) {
        // 统一文案，避免枚举"该邮箱是否已注册"
        return formatResponse({ ok: false, error: '验证码无效或已过期' }, 401, httpMode);
      }
      if (user.active === false) {
        return formatResponse({ ok: false, error: '该账号已被停用' }, 403, httpMode);
      }
      const sRes = await db.collection('stores').where({ storeId: user.storeId }).limit(1).get();
      const store = (sRes.data || [])[0];
      if (!store) {
        return formatResponse({ ok: false, error: '所属门店不存在' }, 404, httpMode);
      }
      const session = await createSession(user);
      return formatResponse({
        ok: true,
        token: session.token,
        expiresAt: session.expiresAt,
        store: sanitizeStore(store),
        user: await buildSelfUserPayload(user)
      }, 200, httpMode);
    }

    // ===== 以下接口均需登录 =====
    const auth = await requireAuth(input.token);
    if (auth.error) {
      return formatResponse({ ok: false, error: auth.error }, auth.statusCode, httpMode);
    }

    // 4. 获取当前登录态（包含个人资料、外观偏好、临时背景图链接、解密后的个人 AI 配置）
    if (action === 'me') {
      return formatResponse({
        ok: true,
        store: sanitizeStore(auth.store),
        user: await buildSelfUserPayload(auth.user)
      }, 200, httpMode);
    }

    // 4b. 更新本人资料（昵称、电话、头像）— 所有登录成员可用
    if (action === 'updateProfile') {
      const patch = { updatedAt: nowIso() };
      if (input.displayName !== undefined) {
        patch.displayName = String(input.displayName || '').trim().slice(0, 40) || auth.user.username;
      }
      if (input.phone !== undefined) {
        patch.phone = String(input.phone || '').trim().slice(0, 32);
      }
      if (input.avatar !== undefined) {
        const rawAvatar = String(input.avatar || '').trim();
        if (!rawAvatar) {
          patch.avatar = '';
        } else {
          const safeAvatar = sanitizeAvatarDataUrl(rawAvatar);
          if (!safeAvatar) {
            return formatResponse({ ok: false, error: '头像格式不支持或体积超过限制（需 ≤195KB）' }, 400, httpMode);
          }
          patch.avatar = safeAvatar;
        }
      }
      await db.collection('users').doc(auth.user._id).update(patch);
      return formatResponse({
        ok: true,
        user: await buildSelfUserPayload({ ...auth.user, ...patch })
      }, 200, httpMode);
    }

    // 4c. 上传/清除本人自定义背景图（CloudBase 云存储私有读）— 所有登录成员可用
    if (action === 'uploadUserBg') {
      const prevPrefs = sanitizeUserPrefs(auth.user.prefs);
      const oldFileId = prevPrefs.customBgFileId;
      const updatedAt = nowIso();

      if (input.clear === true || !input.dataUrl) {
        // 仅当旧文件确实属于当前用户时才删除，防止通过篡改 prefs 跨用户删文件
        if (oldFileId && isOwnedBgFileId(oldFileId, auth.user.userId)) {
          await app.deleteFile({ fileList: [oldFileId] }).catch(() => {});
        }
        const nextPrefs = { ...prevPrefs, customBgFileId: '' };
        await db.collection('users').doc(auth.user._id).update({ prefs: nextPrefs, updatedAt });
        return formatResponse({
          ok: true,
          customBgFileId: '',
          customBgUrl: '',
          prefs: { ...nextPrefs, customBgUrl: '' }
        }, 200, httpMode);
      }

      const rawDataUrl = String(input.dataUrl || '').trim();
      const m = rawDataUrl.match(/^data:image\/(png|jpe?g|webp);base64,([A-Za-z0-9+/=\s]+)$/i);
      if (!m) {
        return formatResponse({ ok: false, error: '背景图格式仅支持 JPG / PNG / WebP' }, 400, httpMode);
      }
      const ext = m[1].toLowerCase() === 'png' ? 'png' : (m[1].toLowerCase() === 'webp' ? 'webp' : 'jpg');
      const fileContent = Buffer.from(m[2].replace(/\s+/g, ''), 'base64');
      if (!fileContent.length || fileContent.length > MAX_BG_BYTES) {
        return formatResponse({ ok: false, error: '背景图大小不能超过 2MB' }, 400, httpMode);
      }

      const cloudPath = `user-bg/${auth.user.userId}/${Date.now()}.${ext}`;
      const uploadRes = await app.uploadFile({ cloudPath, fileContent });
      const newFileId = uploadRes && uploadRes.fileID ? String(uploadRes.fileID) : '';
      if (!newFileId) {
        return formatResponse({ ok: false, error: '背景图上传云存储失败' }, 500, httpMode);
      }
      if (oldFileId && oldFileId !== newFileId && isOwnedBgFileId(oldFileId, auth.user.userId)) {
        await app.deleteFile({ fileList: [oldFileId] }).catch(() => {});
      }
      const nextPrefs = { ...prevPrefs, customBgFileId: newFileId };
      await db.collection('users').doc(auth.user._id).update({ prefs: nextPrefs, updatedAt });
      const customBgUrl = await getTempBgUrl(newFileId);
      return formatResponse({
        ok: true,
        customBgFileId: newFileId,
        customBgUrl,
        prefs: { ...nextPrefs, customBgUrl }
      }, 200, httpMode);
    }

    // 4d. 更新本人外观偏好与 AI 配置（AES-256-GCM 加密存储 apiKey）— 所有登录成员可用
    if (action === 'updateUserPrefs') {
      const patch = { updatedAt: nowIso() };
      const prevPrefs = sanitizeUserPrefs(auth.user.prefs);
      let nextPrefs = { ...prevPrefs };
      let prefsChanged = false;

      if (input.themeMode !== undefined) {
        nextPrefs.themeMode = VALID_THEME_MODES.has(input.themeMode) ? input.themeMode : 'auto';
        prefsChanged = true;
      }
      if (input.accentColor !== undefined) {
        nextPrefs.accentColor = String(input.accentColor || '').trim().slice(0, 32);
        prefsChanged = true;
      }
      if (input.customBgFileId !== undefined) {
        const nextFileId = String(input.customBgFileId || '').trim().slice(0, 300);
        if (!nextFileId && prevPrefs.customBgFileId && isOwnedBgFileId(prevPrefs.customBgFileId, auth.user.userId)) {
          // 仅当旧文件属于当前用户时才删除，防止跨用户删文件
          await app.deleteFile({ fileList: [prevPrefs.customBgFileId] }).catch(() => {});
        }
        // 拒绝把不属于当前用户的 fileID 写入 prefs（防止把他人 fileID 当自己背景图拉取临时 URL）
        nextPrefs.customBgFileId = (nextFileId && isOwnedBgFileId(nextFileId, auth.user.userId)) ? nextFileId : '';
        prefsChanged = true;
      }
      if (prefsChanged) {
        patch.prefs = nextPrefs;
      }
      if (input.aiConfig !== undefined) {
        const cleanAi = sanitizeAiConfig(input.aiConfig);
        // 若无加密密钥且配置了 apiKey，则拒绝保存，避免明文凭据落库
        if (cleanAi.apiKey && !getDataEncryptKey()) {
          return formatResponse({
            ok: false,
            error: '服务端未配置 DATA_ENCRYPT_KEY，为保护 API 密钥安全暂无法保存 AI 配置，请联系管理员'
          }, 500, httpMode);
        }
        patch.aiConfigEnc = encryptSecretObj(cleanAi);
      }
      await db.collection('users').doc(auth.user._id).update(patch);
      return formatResponse({
        ok: true,
        user: await buildSelfUserPayload({ ...auth.user, ...patch })
      }, 200, httpMode);
    }

    // 4e. 同步本人 AI 聊天记录（拉取或推送，最近 100 条纯文本/卡片）— 所有登录成员可用
    if (action === 'syncUserAiMessages') {
      const userId = auth.user.userId;
      const existRes = await db.collection('user_ai_messages').where({ userId }).limit(1).get();
      const existing = (existRes.data && existRes.data[0]) || null;
      const mode = input.mode === 'push' || Array.isArray(input.messages) ? 'push' : 'pull';

      if (mode === 'pull') {
        return formatResponse({
          ok: true,
          rev: existing ? Number(existing.rev || 0) : 0,
          updatedAt: existing ? String(existing.updatedAt || '') : '',
          messages: existing && Array.isArray(existing.messages) ? existing.messages : []
        }, 200, httpMode);
      }

      const cleanMessages = sanitizeAiMessages(input.messages);
      const now = nowIso();
      const nextRev = (existing ? Number(existing.rev || 0) : 0) + 1;
      if (existing) {
        await db.collection('user_ai_messages').doc(existing._id).update({
          messages: cleanMessages,
          rev: nextRev,
          updatedAt: now
        });
      } else {
        await db.collection('user_ai_messages').add({
          userId,
          messages: cleanMessages,
          rev: nextRev,
          updatedAt: now
        });
      }
      return formatResponse({
        ok: true,
        rev: nextRev,
        updatedAt: now,
        count: cleanMessages.length
      }, 200, httpMode);
    }

    // 5. 退出登录
    if (action === 'logout') {
      await db.collection('sessions').doc(auth.session._id).remove().catch((err) => {
        console.warn('[teaspace-api] logout remove session failed:', err && err.message ? err.message : err);
      });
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
      // 修改密码后保留当前设备会话，失效该账号其他设备的旧会话
      await db.collection('sessions')
        .where({ userId: auth.user.userId, _id: db.command.neq(auth.session._id) })
        .remove()
        .catch((err) => {
          console.warn('[teaspace-api] changePassword revoke other sessions failed:', err && err.message ? err.message : err);
        });
      return formatResponse({ ok: true }, 200, httpMode);
    }

    // 6b. 绑定或更换已验证邮箱（需登录）
    if (action === 'bindEmail') {
      const email = normalizeEmail(input.email);
      if (!isValidEmail(email)) {
        return formatResponse({ ok: false, error: '请输入有效的邮箱地址' }, 400, httpMode);
      }
      const takenByOther = await isEmailTakenByOther(email, auth.user.userId);
      if (takenByOther) {
        return formatResponse({ ok: false, error: '该邮箱已被其他账号绑定' }, 409, httpMode);
      }
      const verify = await verifyAndConsumeEmailCode(email, 'bind', input.code);
      if (!verify.ok) {
        return formatResponse({ ok: false, error: verify.error }, verify.statusCode || 400, httpMode);
      }
      const updatedAt = nowIso();
      await db.collection('users').doc(auth.user._id).update({
        email,
        emailVerified: true,
        updatedAt
      });
      return formatResponse({
        ok: true,
        user: await buildSelfUserPayload({ ...auth.user, email, emailVerified: true, updatedAt })
      }, 200, httpMode);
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

    // 7a. 按条目增量拉取（第三阶段；首次调用会自动从旧版 store_snapshots 无痛迁移）
    if (action === 'syncPull') {
      const storeId = auth.store.storeId;
      const rawSince = Number(input.sinceRev || 0);
      const sinceRev = Number.isFinite(rawSince) && rawSince > 0 ? Math.floor(rawSince) : 0;
      const sinceEntityType = String(input.sinceEntityType || '').trim();
      const sinceItemId = String(input.sinceItemId || '').trim();
      const limitRaw = Number(input.limit || SYNC_PAGE_SIZE);
      const limit = Number.isFinite(limitRaw) ? Math.max(1, Math.min(SYNC_PAGE_SIZE, Math.floor(limitRaw))) : SYNC_PAGE_SIZE;

      let seededFromSnapshot = false;
      if (sinceRev === 0 && !sinceItemId) {
        const existingCheck = await db.collection('store_items').where({ storeId }).limit(1).get();
        const hasItems = existingCheck.data && existingCheck.data.length > 0;
        if (!hasItems) {
          const snapRes = await db.collection('store_snapshots').where({ storeId }).limit(1).get();
          const snap = (snapRes.data && snapRes.data[0]) || null;
          if (snap && snap.payload && typeof snap.payload === 'object') {
            let nextSeedRev = Math.max(0, Number(snap.dataVersion || auth.store.dataVersion || 0));
            const seedAt = snap.updatedAt || nowIso();
            const seedBy = snap.updatedBy || 'system-migration';
            const seedDocs = [];
            for (const cfg of SYNC_ENTITY_CONFIG) {
              const arr = Array.isArray(snap.payload[cfg.key]) ? snap.payload[cfg.key] : [];
              for (const item of arr) {
                if (!item || typeof item !== 'object' || !item.id) continue;
                nextSeedRev += 1;
                seedDocs.push({
                  storeId,
                  entityType: cfg.entityType,
                  itemId: String(item.id),
                  data: item,
                  deleted: false,
                  rev: nextSeedRev,
                  updatedAt: seedAt,
                  updatedBy: seedBy,
                  clientId: 'migration'
                });
              }
            }
            if (snap.payload.settings && typeof snap.payload.settings === 'object') {
              nextSeedRev += 1;
              seedDocs.push({
                storeId,
                entityType: 'settings',
                itemId: 'store_settings',
                data: snap.payload.settings,
                deleted: false,
                rev: nextSeedRev,
                updatedAt: seedAt,
                updatedBy: seedBy,
                clientId: 'migration'
              });
            }
            for (const doc of seedDocs) {
              await db.collection('store_items').add(doc);
            }
            if (nextSeedRev > Number(auth.store.dataVersion || 0)) {
              await db.collection('stores').doc(auth.store._id).update({ dataVersion: nextSeedRev, updatedAt: seedAt });
              auth.store.dataVersion = nextSeedRev;
            }
            seededFromSnapshot = seedDocs.length > 0;
          }
        }
      }

      const _ = db.command;
      const hasCompositeCursor = sinceRev > 0 && Boolean(sinceItemId);
      const whereClause = hasCompositeCursor
        ? _.and([
            { storeId },
            _.or([
              { rev: _.gt(sinceRev) },
              ...(sinceEntityType
                ? [
                    { rev: sinceRev, entityType: _.gt(sinceEntityType) },
                    { rev: sinceRev, entityType: sinceEntityType, itemId: _.gt(sinceItemId) }
                  ]
                : [{ rev: sinceRev, itemId: _.gt(sinceItemId) }])
            ])
          ])
        : { storeId, rev: _.gt(sinceRev) };

      const itemsRes = await db.collection('store_items')
        .where(whereClause)
        .orderBy('rev', 'asc')
        .orderBy('entityType', 'asc')
        .orderBy('itemId', 'asc')
        .limit(limit + 1)
        .get();
      const rows = itemsRes.data || [];
      const hasMore = rows.length > limit;
      const pageRows = hasMore ? rows.slice(0, limit) : rows;
      const items = pageRows.map((d) => ({
        entityType: d.entityType,
        itemId: d.itemId,
        data: d.deleted ? null : (d.data || null),
        deleted: Boolean(d.deleted),
        rev: Number(d.rev || 0),
        updatedAt: d.updatedAt || '',
        updatedBy: d.updatedBy || '',
        clientId: d.clientId || ''
      }));
      const lastItem = items.length > 0 ? items[items.length - 1] : null;
      const lastItemRev = lastItem ? lastItem.rev : sinceRev;
      const nextSinceEntityType = lastItem ? lastItem.entityType : sinceEntityType;
      const nextSinceItemId = lastItem ? lastItem.itemId : sinceItemId;
      const currentRev = Math.max(Number(auth.store.dataVersion || 0), lastItemRev);

      return formatResponse({
        ok: true,
        storeId,
        storeName: auth.store.name,
        currentRev,
        nextSinceRev: lastItemRev,
        nextSinceEntityType,
        nextSinceItemId,
        hasMore,
        seededFromSnapshot,
        items
      }, 200, httpMode);
    }

    // ===== 以下接口仅店长（owner）可调用 =====
    const ownerErr = requireOwner(auth);
    if (ownerErr) {
      return formatResponse({ ok: false, error: ownerErr.error }, ownerErr.statusCode, httpMode);
    }

    // 7b. 飞鹅云标签打印机代理（解决 Web 端 CORS 跨域；owner 校验通过后才允许，viewer 只读不可打印）
    if (action === 'feieProxy') {
      const ALLOWED_APIS = new Set(['Open_queryPrinterStatus', 'Open_printLabelMsg']);
      const apiname = String(input.apiname || '').trim();
      if (!ALLOWED_APIS.has(apiname)) {
        return formatResponse({ ok: false, error: '不支持的打印接口' }, 400, httpMode);
      }

      const apiUrl = resolveFeieApiUrl(input);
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

    // 7c. 店长绑定飞鹅云标签打印机（使用云端环境变量 FEIE_USER / FEIE_UKEY，绝不下发到客户端）
    if (action === 'bindPrinter') {
      const sn = String(input.sn || '').trim();
      const key = String(input.key || '').trim();
      const remark = String(input.remark || auth.store.name || 'Tea Space').trim().slice(0, 40);
      const region = String(input.region || '').trim().toLowerCase() === 'intl' ? 'intl' : 'cn';
      if (!sn || !key) {
        return formatResponse({ ok: false, error: '请填写打印机编号（SN）和识别码（KEY）' }, 400, httpMode);
      }

      const apiUrl = resolveFeieApiUrl({ region });
      const user = String(process.env.FEIE_USER || '').trim();
      const ukey = String(process.env.FEIE_UKEY || '').trim();
      if (!user || !ukey) {
        return formatResponse({ ok: false, error: '云端未配置 FEIE_USER 或 FEIE_UKEY 环境变量' }, 500, httpMode);
      }

      const stime = String(Math.floor(Date.now() / 1000));
      const sig = crypto.createHash('sha1').update(`${user}${ukey}${stime}`).digest('hex');
      const params = new URLSearchParams({
        user,
        stime,
        sig,
        apiname: 'Open_printerAddlist',
        printerContent: `${sn}#${key}#${remark}`
      });

      let feieResp;
      try {
        feieResp = await fetch(apiUrl, {
          method: 'POST',
          headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
          body: params.toString(),
          signal: AbortSignal.timeout(8000)
        });
      } catch (fetchErr) {
        if (fetchErr && (fetchErr.name === 'TimeoutError' || fetchErr.name === 'AbortError')) {
          return formatResponse({ ok: false, error: '飞鹅绑定接口响应超时（超过 8 秒），请稍后重试' }, 504, httpMode);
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

      if (json && json.ret === 0 && json.data && typeof json.data === 'object') {
        const okList = Array.isArray(json.data.ok) ? json.data.ok : [];
        const noList = Array.isArray(json.data.no) ? json.data.no : [];
        if (okList.length > 0) {
          return formatResponse({ ok: true, region, sn, msg: '打印机绑定成功' }, 200, httpMode);
        }
        const errDetail = noList.join('；') || json.msg || '绑定未通过，请核对 SN 和 KEY 是否正确';
        const alreadyBound = /已添加|已经被添加|已存在|already/i.test(errDetail);
        if (alreadyBound) {
          return formatResponse({ ok: true, region, sn, alreadyBound: true, msg: '该打印机已在当前账号下绑定' }, 200, httpMode);
        }
        return formatResponse({ ok: false, error: errDetail, msg: errDetail, ret: json.ret }, 200, httpMode);
      }
      const errMsg = (json && json.msg) || `飞鹅返回错误码 ${json ? json.ret : feieResp.status}`;
      return formatResponse({ ok: false, error: errMsg, msg: errMsg, ret: json ? json.ret : feieResp.status }, 200, httpMode);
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
      try {
        await db.collection('users').add(userDoc);
      } catch (memberAddErr) {
        if (isDuplicateKeyError(memberAddErr)) {
          return formatResponse({ ok: false, error: '该账号已存在，请换一个账号名' }, 409, httpMode);
        }
        throw memberAddErr;
      }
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
        await db.collection('sessions').where({ userId: target.userId }).remove().catch((err) => {
          console.warn('[teaspace-api] updateMember revoke sessions failed:', err && err.message ? err.message : err);
        });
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
      const forceOverride = input.force === true;

      // 乐观锁校验：除非显式 force，否则 expectedVersion 必填且必须匹配当前版本，防止并发覆盖
      if (!forceOverride) {
        if (expectedVersion === undefined || expectedVersion === null || !Number.isFinite(Number(expectedVersion))) {
          return formatResponse({
            ok: false,
            code: 'VERSION_CONFLICT',
            error: '缺少 expectedVersion，请先拉取最新数据后再提交',
            currentVersion
          }, 409, httpMode);
        }
        if (Number(expectedVersion) !== currentVersion) {
          return formatResponse({
            ok: false,
            code: 'VERSION_CONFLICT',
            error: '云端已有更新版本，请先拉取最新数据后再提交',
            currentVersion
          }, 409, httpMode);
        }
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

    // 13. 按条目增量推送（仅店长 owner；条目级乐观锁，不同条目互不冲突）
    if (action === 'syncPush') {
      const storeId = auth.store.storeId;
      const rawChanges = Array.isArray(input.changes) ? input.changes : [];
      if (rawChanges.length === 0) {
        return formatResponse({
          ok: true,
          currentRev: Number(auth.store.dataVersion || 0),
          applied: [],
          conflicts: []
        }, 200, httpMode);
      }
      if (rawChanges.length > 500) {
        return formatResponse({ ok: false, error: '单次增量推送不能超过 500 条' }, 400, httpMode);
      }

      const clientId = String(input.clientId || '').trim().slice(0, 64);
      const now = nowIso();
      const updatedBy = auth.user.displayName || auth.user.username;
      let nextRev = Number(auth.store.dataVersion || 0);
      const applied = [];
      const conflicts = [];

      for (const ch of rawChanges) {
        if (!ch || typeof ch !== 'object') continue;
        const entityType = String(ch.entityType || '').trim();
        const itemId = String(ch.itemId || '').trim();
        if (!VALID_ENTITY_TYPES.has(entityType) || !itemId || itemId.length > 120) continue;

        const deleted = Boolean(ch.deleted);
        const hasBaseRev = ch.baseRev !== undefined && ch.baseRev !== null && Number.isFinite(Number(ch.baseRev));
        const baseRev = hasBaseRev ? Number(ch.baseRev) : null;

        const existRes = await db.collection('store_items')
          .where({ storeId, entityType, itemId })
          .limit(1)
          .get();
        const existing = (existRes.data && existRes.data[0]) || null;
        const serverRev = existing ? Number(existing.rev || 0) : 0;

        // 冲突检测：条目已存在时，必须带 baseRev 且 serverRev <= baseRev 才允许覆盖；
        // 无 baseRev 或 serverRev > baseRev 均判冲突，防止并发覆盖他人改动。
        // 仅当条目不存在（新增）或客户端显式 force 时才跳过冲突检测。
        const forceItem = ch.force === true;
        if (existing && !forceItem) {
          if (baseRev === null) {
            conflicts.push({
              entityType,
              itemId,
              baseRev: null,
              serverItem: {
                entityType: existing.entityType,
                itemId: existing.itemId,
                data: existing.deleted ? null : (existing.data || null),
                deleted: Boolean(existing.deleted),
                rev: serverRev,
                updatedAt: existing.updatedAt || '',
                updatedBy: existing.updatedBy || '',
                clientId: existing.clientId || ''
              }
            });
            continue;
          }
          if (serverRev > baseRev) {
            conflicts.push({
              entityType,
              itemId,
              baseRev,
              serverItem: {
                entityType: existing.entityType,
                itemId: existing.itemId,
                data: existing.deleted ? null : (existing.data || null),
                deleted: Boolean(existing.deleted),
                rev: serverRev,
                updatedAt: existing.updatedAt || '',
                updatedBy: existing.updatedBy || '',
                clientId: existing.clientId || ''
              }
            });
            continue;
          }
        }

        nextRev += 1;
        const docPatch = {
          data: deleted ? null : (ch.data && typeof ch.data === 'object' ? ch.data : null),
          deleted,
          rev: nextRev,
          updatedAt: now,
          updatedBy,
          clientId
        };

        if (existing) {
          await db.collection('store_items').doc(existing._id).update(docPatch);
        } else {
          await db.collection('store_items').add({
            storeId,
            entityType,
            itemId,
            ...docPatch
          });
        }
        applied.push({ entityType, itemId, rev: nextRev, deleted });
      }

      if (applied.length > 0) {
        await db.collection('stores').doc(auth.store._id).update({
          dataVersion: nextRev,
          updatedAt: now
        });
      }

      return formatResponse({
        ok: true,
        currentRev: nextRev,
        applied,
        conflicts,
        updatedAt: now,
        updatedBy
      }, 200, httpMode);
    }

    return formatResponse({ ok: false, error: `未知的 action: ${action}` }, 400, httpMode);
  } catch (err) {
    // 详细错误仅记录到服务端日志，对外返回通用错误码，避免泄露数据库/网络内部细节
    console.error('[teaspace-api] unhandled error:', err && err.stack ? err.stack : (err && err.message ? err.message : err));
    return formatResponse({ ok: false, error: '服务器内部错误，请稍后重试' }, 500, httpMode);
  }
};

/**
 * teaspace-api — Tea Space 云端后端 v3.0（B1 多门店 + 角色权限 + 账号注销）
 *
 * 依赖要求：
 * 1. @cloudbase/node-sdk 4.x
 * 2. 云函数配置 -> 环境变量 -> 开启「API Key 设置」（自动注入 CLOUDBASE_APIKEY）
 * 3. 文档型数据库（PostgreSQL / pgdoc）需提前创建集合：
 *    brands, stores, users, memberships, sessions, store_items, email_codes, user_ai_messages, auth_rate_limits,
 *    audit_logs（审计日志；未创建时审计写入 fail-open 打日志，部署时必须建集合+索引）
 *
 * 推荐唯一/普通索引：
 * - brands:       uniq_brandId (brandId 唯一)
 * - stores:       uniq_storeId (storeId 唯一), idx_brandId (brandId 普通)
 * - users:        uniq_userId (userId 唯一), uniq_username (username 唯一)
 * - memberships:  uniq_user_scope (userId + scopeType + scopeId 唯一), idx_scope (scopeType + scopeId 普通)
 * - sessions:     uniq_tokenHash (tokenHash 唯一), idx_userId (userId 普通)
 * - store_items:  uniq_item (storeId + entityType + itemId 唯一), idx_store_rev (storeId + rev 普通)
 * - auth_rate_limits: uniq_key (key 唯一) —— 登录/注册限流依赖，部署前必须创建集合与索引
 * - audit_logs:       idx_brand_created (brandId + createdAt 普通), idx_store_created (storeId + createdAt 普通)
 *
 * 数据分层（B1 单份品牌主数据 + 双游标增量同步）：
 * - brand 作用域（虚拟 storeId = brand_<brandId>）：recipe, sopDoc, brand_settings
 * - store 作用域（真实 storeId）：inventory, batch, stocktakeLog, store_settings
 *
 * 角色体系：
 * - brand_owner（总账号/品牌主）：全部权限，可新建/停用门店、管理全品牌成员、发布配方/SOP、转让总账号、解散品牌
 * - owner（单店店长）：本店库存/效期/盘点/设置/绑定打印/本店成员管理，品牌配方与 SOP 只读
 * - manager（主管/副店长）：库存/效期/盘点读写、打印标签，品牌配方与 SOP 只读
 * - staff（店员）：效期批次、盘点提交、打印标签，配方/SOP/库存只读
 * - viewer（只读/巡检）：全可读不可写
 */

const crypto = require('crypto');
const tcb = require('@cloudbase/node-sdk');
const nodemailer = require('nodemailer');

const app = tcb.init({
  env: tcb.SYMBOL_CURRENT_ENV
});
const db = app.database();

const COLLECTIONS = [
  'brands',
  'stores',
  'users',
  'memberships',
  'sessions',
  'store_items',
  'email_codes',
  'user_ai_messages',
  'auth_rate_limits',
  'audit_logs'
];

const MAX_AVATAR_LEN = 260 * 1024; // ~195KB JPEG base64
const MAX_BG_BYTES = 2 * 1024 * 1024; // 2MB
const MAX_AI_MESSAGES = 100;
const VALID_THEME_MODES = new Set(['auto', 'light', 'dark']);
const EMAIL_CODE_TTL_MS = 10 * 60 * 1000; // 10 分钟
const EMAIL_CODE_COOLDOWN_MS = 60 * 1000; // 60 秒发送冷却
const EMAIL_CODE_MAX_ATTEMPTS = 5;
const VALID_EMAIL_PURPOSES = new Set(['bind', 'reset', 'login']);
const SYNC_PAGE_SIZE = 500;
const SESSION_TTL_MS = 7 * 24 * 60 * 60 * 1000; // 7 天（P1 修复：缩短被盗 token 窗口，活跃会话滑动续期）
const MIN_PASSWORD_LENGTH = 8; // 新设密码下限（存量密码登录不受影响）
const SCHEMA_VERSION = 1;

// ===== 预留扩展点 1：数据分层映射表 =====
const ENTITY_SCOPE_MAP = {
  recipe: { scope: 'brand', writePerm: 'recipeWrite' },
  sopDoc: { scope: 'brand', writePerm: 'sopWrite' },
  brand_settings: { scope: 'brand', writePerm: 'brandSettingsWrite' },
  materialCatalog: { scope: 'brand', writePerm: 'brandSettingsWrite' },
  storeRecipe: { scope: 'store', writePerm: 'storeRecipeWrite' },
  storeSopDoc: { scope: 'store', writePerm: 'storeSopWrite' },
  inventory: { scope: 'store', writePerm: 'inventoryWrite' },
  batch: { scope: 'store', writePerm: 'batchWrite' },
  stocktakeLog: { scope: 'store', writePerm: 'stocktakeSubmit' },
  store_settings: { scope: 'store', writePerm: 'storeSettingsManage' }
};
const VALID_ENTITY_TYPES = new Set(Object.keys(ENTITY_SCOPE_MAP));
// 服务端同步数据校验（P1 修复）：客户端白名单只是体验层，服务端才是边界
const BRAND_SETTING_KEYS = new Set(['recipeCategories', 'inventoryCategories', 'prepCategories', 'ingredientSnippets', 'stepSnippets']);
const STORE_SETTING_KEYS = new Set(['expiryWarningMinutes', 'expiryWarningDays', 'hiddenBrandRecipeIds', 'hiddenBrandSopIds', 'printer']);
const PRINTER_SETTING_KEYS = new Set(['enabled', 'region', 'sn', 'paperWidth', 'paperHeight', 'direction', 'copies']);
const SYNC_SECRET_KEYS = new Set(['ukey', 'apiKey', 'password', 'passwordHash', 'passwordSalt', 'token']);
// 递归敏感键扫描（大小写/下划线/连字符不敏感）：顶层白名单挡不住嵌套在
// revisions/printer 等子对象里的 apiKey/ukey/password/token，命中整条拒绝。
const SYNC_SECRET_KEYS_NORMALIZED = new Set([
  'apikey', 'ukey', 'password', 'passwordhash', 'passwordsalt',
  'token', 'accesstoken', 'refreshtoken', 'secret', 'clientsecret', 'privatekey'
]);
const MAX_SYNC_ITEM_BYTES = 256 * 1024;
const MAX_SYNC_BATCH_BYTES = 2 * 1024 * 1024;

function findSyncSensitiveKey(value, depth) {
  if (depth > 32) return '__too_deep__';
  if (Array.isArray(value)) {
    for (const v of value) {
      const hit = findSyncSensitiveKey(v, depth + 1);
      if (hit) return hit;
    }
    return null;
  }
  if (value && typeof value === 'object') {
    for (const [k, v] of Object.entries(value)) {
      if (SYNC_SECRET_KEYS_NORMALIZED.has(String(k).toLowerCase().replace(/[_-]/g, ''))) return k;
      const hit = findSyncSensitiveKey(v, depth + 1);
      if (hit) return hit;
    }
  }
  return null;
}

// 服务端数值字段校验：字段名按客户端实体实际结构（inventory qty/minQty、
// batch shelfLifeValue 可为 null、stocktakeLog 计数与 diffs 明细）。
// 客户端 sanitize 后均为 number，字符串数字严格拒绝；只校验存在的字段。
const SYNC_NUMERIC_FIELDS = {
  inventory: ['qty', 'minQty'],
  batch: ['shelfLifeValue'],
  stocktakeLog: ['total', 'counted', 'diffCount', 'gainCount', 'lossCount']
};
function checkSyncNumericField(obj, field, allowNull = false, min = 0) {
  if (!(field in obj)) return null;
  const v = obj[field];
  if (v === null && allowNull) return null;
  if (typeof v !== 'number' || !Number.isFinite(v) || v < min || v > 1e6) {
    return `${field} 必须是 ${min}~1000000 范围内的有限数字`;
  }
  return null;
}

function validateSyncChangeData(entityType, itemId, deleted, data) {
  if (deleted) return null;
  if (!data || typeof data !== 'object' || Array.isArray(data)) return 'data 必须是对象';
  if (data.id !== undefined && String(data.id) !== itemId) return 'data.id 与 itemId 不一致';
  const sensitiveKey = findSyncSensitiveKey(data, 0);
  if (sensitiveKey === '__too_deep__') return 'data 嵌套层级过深';
  if (sensitiveKey) return `不允许同步敏感字段 ${sensitiveKey}`;
  if (entityType === 'brand_settings' || entityType === 'store_settings') {
    if (itemId !== entityType) return 'settings 的 itemId 必须与 entityType 一致';
    const allowed = entityType === 'brand_settings' ? BRAND_SETTING_KEYS : STORE_SETTING_KEYS;
    for (const [k, v] of Object.entries(data)) {
      if (!allowed.has(k)) return `settings 不允许字段 ${k}`;
      if (k === 'printer') {
        if (!v || typeof v !== 'object' || Array.isArray(v)) return 'printer 必须是对象';
        for (const pk of Object.keys(v)) {
          if (!PRINTER_SETTING_KEYS.has(pk)) return `printer 不允许字段 ${pk}`;
        }
      }
    }
  }
  for (const field of (SYNC_NUMERIC_FIELDS[entityType] || [])) {
    const numErr = checkSyncNumericField(data, field, entityType === 'batch');
    if (numErr) return numErr;
  }
  if (entityType === 'stocktakeLog' && data.diffs !== undefined) {
    if (!Array.isArray(data.diffs)) return 'diffs 必须是数组';
    for (const d of data.diffs) {
      if (!d || typeof d !== 'object' || Array.isArray(d)) return 'diffs 条目必须是对象';
      for (const field of ['bookQty', 'actualQty']) {
        const numErr = checkSyncNumericField(d, field);
        if (numErr) return `diffs.${numErr}`;
      }
      // diffQty 为实盘-账面，盘亏为负，下限放宽到 -1e6
      const diffErr = checkSyncNumericField(d, 'diffQty', false, -1e6);
      if (diffErr) return `diffs.${diffErr}`;
    }
  }
  let bytes = 0;
  try { bytes = Buffer.byteLength(JSON.stringify(data), 'utf8'); } catch { return 'data 无法序列化'; }
  if (bytes > MAX_SYNC_ITEM_BYTES) return '单条数据超过 256KB 上限';
  return null;
}

// ===== 预留扩展点 2：角色权限矩阵与成员级覆盖 =====
const STORE_ROLES = new Set(['owner', 'manager', 'staff', 'viewer']);
const VALID_ROLES = new Set(['brand_owner', 'owner', 'manager', 'staff', 'viewer']);
const VALID_STORE_STATUSES = new Set(['active', 'archived']);
const BRAND_SCOPED_PERMISSIONS = new Set([
  'brandManage',
  'storeCreate',
  'recipeWrite',
  'sopWrite',
  'brandSettingsWrite'
]);

const ROLE_PERMISSIONS = {
  brand_owner: [
    'brandManage',
    'storeCreate',
    'storeManage',
    'memberManage',
    'recipeWrite',
    'sopWrite',
    'brandSettingsWrite',
    'storeRecipeWrite',
    'storeSopWrite',
    'inventoryWrite',
    'stocktakeSubmit',
    'batchWrite',
    'storeSettingsManage',
    'printerBind',
    'labelPrint',
    'dataRead'
  ],
  owner: [
    'storeManage',
    'memberManage',
    'storeRecipeWrite',
    'storeSopWrite',
    'inventoryWrite',
    'stocktakeSubmit',
    'batchWrite',
    'storeSettingsManage',
    'printerBind',
    'labelPrint',
    'dataRead'
  ],
  manager: [
    'inventoryWrite',
    'stocktakeSubmit',
    'batchWrite',
    'labelPrint',
    'dataRead'
  ],
  staff: [
    'stocktakeSubmit',
    'batchWrite',
    'labelPrint',
    'dataRead'
  ],
  viewer: [
    'dataRead'
  ]
};

const ALL_PERMISSION_KEYS = new Set(ROLE_PERMISSIONS.brand_owner);

const FEIE_REGION_URLS = {
  cn: 'https://api.feieyun.cn/Api/Open/',
  intl: 'https://api.de.feieyun.com:443/Api/Open/'
};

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

function brandContainerId(brandId) {
  return `brand_${brandId}`;
}

function resolveFeieApiUrl(input) {
  const region = String((input && input.region) || '').trim().toLowerCase();
  if (region && FEIE_REGION_URLS[region]) {
    return FEIE_REGION_URLS[region];
  }
  return String((input && input.apiUrl) || process.env.FEIE_API_URL || FEIE_REGION_URLS.cn).trim();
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

function sanitizePermissionOverrides(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {};
  const clean = {};
  for (const [k, v] of Object.entries(raw)) {
    if (ALL_PERMISSION_KEYS.has(k) && typeof v === 'boolean') {
      clean[k] = v;
    }
  }
  return clean;
}

function isBrandOwnerAuth(auth) {
  return Boolean(auth && auth.role === 'brand_owner');
}

function validatePermissionOverridesForActor(auth, overrides, targetScopeType = 'store') {
  const clean = sanitizePermissionOverrides(overrides);
  if (targetScopeType === 'brand') {
    return { error: '品牌总账号权限不可通过个人覆盖修改', statusCode: 400 };
  }
  // 品牌级权限只随 brand_owner 角色存在，任何人都不能通过个人覆盖
  // 授予单店成员（此前总账号可覆盖授予 brandManage，被授者可凭此
  // 转让总账号接管品牌）。设为 false 仅用于清理存量覆盖，允许总账号执行。
  const isBrandAdmin = isBrandOwnerAuth(auth);
  for (const [k, v] of Object.entries(clean)) {
    if (BRAND_SCOPED_PERMISSIONS.has(k)) {
      if (v === true) {
        return { error: `品牌级权限（${k}）不可通过个人覆盖授予单店成员，仅品牌总账号角色拥有`, statusCode: 403 };
      }
      if (!isBrandAdmin) {
        return { error: `权限不足：单店店长不能授权或修改品牌级权限（${k}）`, statusCode: 403 };
      }
      continue;
    }
    if (!isBrandAdmin && v === true && !hasPermission(auth, k)) {
      return { error: `权限不足：不能授予自己未拥有的权限（${k}）`, statusCode: 403 };
    }
  }
  return { ok: true, clean };
}

function computeEffectivePermissions(role, overrides) {
  const set = new Set(ROLE_PERMISSIONS[role] || []);
  const ov = sanitizePermissionOverrides(overrides);
  for (const [k, v] of Object.entries(ov)) {
    // 存量覆盖里的品牌级 true 对非 brand_owner 一律不生效，
    // 部署后历史误授立即失效，无需先清理数据库。
    if (v === true && role !== 'brand_owner' && BRAND_SCOPED_PERMISSIONS.has(k)) continue;
    if (v === true) set.add(k);
    else set.delete(k);
  }
  return Array.from(set).sort();
}

function hasPermission(auth, permKey) {
  if (!auth || !auth.permissionSet) return false;
  return auth.permissionSet.has(permKey);
}

function requirePermission(auth, permKey, message) {
  if (!hasPermission(auth, permKey)) {
    return { error: message || `权限不足：缺少 ${permKey} 权限`, statusCode: 403 };
  }
  return null;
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
    subject: `【Tea Space】${purposeLabel}验证码`, // 验证码不进标题，避免通知/日志泄露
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
  // 新记录带随机盐且绑定 email+purpose；无盐的旧记录（10 分钟内在途）走兼容路径
  const actualHex = record.codeSalt
    ? sha256Hex(`${record.codeSalt}:${email}:${purpose}:${cleanCode}`)
    : sha256Hex(cleanCode);
  const actual = Buffer.from(actualHex, 'hex');
  const match = expected.length === actual.length && crypto.timingSafeEqual(expected, actual);
  if (!match) {
    await db.collection('email_codes')
      .where({ _id: record._id, used: false })
      .update({ attempts: db.command.inc(1) })
      .catch(() => {});
    return { ok: false, error: '验证码不正确', statusCode: 400 };
  }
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

// AI 卡片深清洗（P2）：限深度/字符串长度/键数，剔除敏感键，防止任意载荷入库回传
function sanitizeAiCardValue(value, depth) {
  if (depth > 4) return null;
  if (typeof value === 'string') return value.slice(0, 2000);
  if (typeof value === 'number' || typeof value === 'boolean' || value === null) return value;
  if (Array.isArray(value)) {
    return value.slice(0, 20).map((v) => sanitizeAiCardValue(v, depth + 1)).filter((v) => v !== null);
  }
  if (typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value).slice(0, 40)) {
      if (SYNC_SECRET_KEYS.has(k)) continue;
      const clean = sanitizeAiCardValue(v, depth + 1);
      if (clean !== null) out[String(k).slice(0, 64)] = clean;
    }
    return out;
  }
  return null;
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
      item.cards = m.cards.slice(0, 20).map((c) => sanitizeAiCardValue(c, 0)).filter((c) => c !== null);
      if (item.cards.length === 0) delete item.cards;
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

function isOwnedBgFileId(fileId, userId) {
  const fid = String(fileId || '').trim();
  const uid = String(userId || '').trim();
  if (!fid || !uid) return false;
  return fid.includes(`user-bg/${uid}/`);
}

function sanitizeBrand(doc) {
  return {
    brandId: doc.brandId,
    name: doc.name || '未命名品牌',
    ownerUserId: doc.ownerUserId || '',
    dataVersion: Number(doc.dataVersion || 0),
    createdAt: doc.createdAt || '',
    updatedAt: doc.updatedAt || ''
  };
}

function isStoreDeleted(doc) {
  return Boolean(doc && doc.deletedAt);
}
function isStoreUsable(doc) {
  return Boolean(doc) && !doc.deletedAt && doc.status !== 'archived';
}
function sanitizeStore(doc) {
  return {
    storeId: doc.storeId,
    brandId: doc.brandId || '',
    name: doc.name || '未命名门店',
    status: doc.status === 'archived' ? 'archived' : 'active',
    deletedAt: doc.deletedAt || '',
    dataVersion: Number(doc.dataVersion || 0),
    createdAt: doc.createdAt || '',
    updatedAt: doc.updatedAt || ''
  };
}

function sanitizeUser(doc, extra = {}) {
  return {
    userId: doc.userId,
    brandId: extra.brandId !== undefined ? extra.brandId : (doc.brandId || ''),
    storeId: extra.storeId !== undefined ? extra.storeId : (doc.storeId || ''),
    username: doc.username,
    displayName: doc.displayName || doc.username,
    phone: String(doc.phone || ''),
    avatar: sanitizeAvatarDataUrl(doc.avatar),
    role: extra.role !== undefined ? extra.role : (doc.role || 'viewer'),
    email: doc.email || '',
    emailVerified: Boolean(doc.emailVerified),
    active: doc.active !== false,
    lastStoreId: doc.lastStoreId || '',
    createdAt: doc.createdAt || '',
    updatedAt: doc.updatedAt || ''
  };
}

async function buildSelfUserPayload(doc, extra = {}) {
  const base = sanitizeUser(doc, extra);
  const prefs = sanitizeUserPrefs(doc.prefs);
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

  const headers = event.headers || {};
  const authKey = Object.keys(headers).find((k) => k.toLowerCase() === 'authorization');
  const authHeader = (authKey && headers[authKey]) || '';
  if (!data.token && typeof authHeader === 'string' && authHeader.toLowerCase().startsWith('bearer ')) {
    data = { ...data, token: authHeader.slice(7).trim() };
  }
  return data;
}

// ===== 门店隔离定版：审计 / 会话吊销 / 上次门店 =====
// audit_logs 集合未创建时默认 fail-open 打日志，不阻断主流程；部署必须建集合+索引。
// 返回是否写入成功：高危操作（deleteAccount 删除前/transferBrandOwner/
// disableAccount）据此中止或在响应中带 auditWarning。detail 不得含
// 密码/Key/token/邮箱全文。auth 可为 {brand:{brandId}, user:{...}} 伪上下文
// （login/register/reset 等未登录路径）。
// 审计风险分级：block=删除类不可逆操作，审计失败在执行前中止；
// warn=高危但已执行后审计，失败必须在响应带 auditWarning 显式告警；
// open=普通操作 fail-open 仅打日志。
const AUDIT_BLOCK_ACTIONS = new Set(['account.delete']);
const AUDIT_WARN_ACTIONS = new Set([
  'member.disableAccount', 'member.removeFromStore', 'member.transferStore',
  'member.passwordReset', 'member.disableInStore', 'brand.transferOwner',
  'account.resetPasswordByEmail', 'account.changePassword', 'inventory.syncPush'
]);
function auditFailurePolicy(action) {
  if (AUDIT_BLOCK_ACTIONS.has(action)) return 'block';
  if (AUDIT_WARN_ACTIONS.has(action)) return 'warn';
  return 'open';
}
function auditWarningFor(action, auditOk) {
  if (auditOk || auditFailurePolicy(action) === 'open') return {};
  return { auditWarning: '审计日志写入失败，操作已执行，请联系管理员核查 audit_logs' };
}
async function writeAuditLog(auth, action, targetType, targetId, storeId, detail) {
  try {
    await db.collection('audit_logs').add({
      brandId: auth && auth.brand ? auth.brand.brandId : '',
      actorId: auth && auth.user ? auth.user.userId : '',
      actorName: auth && auth.user ? (auth.user.displayName || auth.user.username || '') : '',
      action: String(action || ''),
      targetType: String(targetType || ''),
      targetId: String(targetId || ''),
      storeId: String(storeId || ''),
      detail: detail && typeof detail === 'object' ? detail : { note: String(detail || '') },
      createdAt: nowIso()
    });
    return true;
  } catch (err) {
    console.error('[teaspace-api] audit log write failed (fail-open, 请确认 audit_logs 集合与索引已创建):',
      err && err.message ? err.message : err);
    return false;
  }
}

async function revokeUserSessions(userId, exceptTokenHash) {
  try {
    if (!exceptTokenHash) {
      await db.collection('sessions').where({ userId }).remove();
      return;
    }
    const res = await db.collection('sessions').where({ userId }).limit(200).get();
    for (const sess of (res.data || [])) {
      if (sess.tokenHash !== exceptTokenHash && sess._id) {
        await db.collection('sessions').doc(sess._id).remove().catch(() => {});
      }
    }
  } catch (err) {
    console.error('[teaspace-api] revoke sessions failed:', err && err.message ? err.message : err);
  }
}

async function rememberLastStore(user, storeId) {
  if (!user || !user._id || !storeId) return;
  if (user.lastStoreId === storeId && user.storeId === storeId) return;
  user.lastStoreId = storeId;
  user.storeId = storeId;
  await db.collection('users').doc(user._id)
    .update({ lastStoreId: storeId, storeId, updatedAt: nowIso() })
    .catch((err) => console.error('[teaspace-api] rememberLastStore failed:', err && err.message ? err.message : err));
}

async function getBrandStores(brandId) {
  const res = await db.collection('stores').where({ brandId }).limit(200).get();
  return (res.data || []).sort((a, b) => String(a.createdAt || '').localeCompare(String(b.createdAt || '')));
}

function memberRow(u, m, brandId, storeObj, fallbackStoreId, brandName) {
  return {
    ...sanitizeUser(u, {
      brandId,
      storeId: m.scopeType === 'store' ? m.scopeId : (fallbackStoreId || ''),
      role: m.role
    }),
    accountActive: u.active !== false,
    membershipId: m._id,
    scopeType: m.scopeType,
    scopeId: m.scopeId,
    storeId: m.scopeType === 'store' ? m.scopeId : (fallbackStoreId || ''),
    storeName: m.scopeType === 'store' ? (storeObj ? storeObj.name : '') : (brandName || ''),
    isBrandOwner: m.scopeType === 'brand' && m.role === 'brand_owner',
    permissions: sanitizePermissionOverrides(m.permissions),
    effectivePermissions: computeEffectivePermissions(m.role, m.permissions),
    membershipActive: m.active !== false
  };
}

// 查询用户在品牌/门店体系下的有效上下文（memberships 为唯一权限源）
async function resolveUserContext(user, preferredStoreId = '') {
  const memRes = await db.collection('memberships')
    .where({ userId: user.userId, active: true })
    .limit(200)
    .get();
  const memberships = (memRes.data || []).filter((m) => m.active !== false);
  if (memberships.length === 0) {
    return { error: '该账号尚未绑定任何品牌或门店，请联系管理员', statusCode: 403 };
  }

  // 优先取 brand_owner 身份
  const brandOwnerMem = memberships.find((m) => m.scopeType === 'brand' && m.role === 'brand_owner');
  let activeBrandId = '';
  let activeStoreId = '';
  let activeMembership = null;
  let effectiveRole = 'viewer';
  let accessibleStores = [];

  if (brandOwnerMem) {
    activeBrandId = brandOwnerMem.scopeId;
    activeMembership = brandOwnerMem;
    effectiveRole = 'brand_owner';
    const allStores = await getBrandStores(activeBrandId);
    // 已软删除门店不进可访问列表（走 listDeletedStores）；停用店保留供总账号恢复
    accessibleStores = allStores.filter((s) => !isStoreDeleted(s));
    const wanted = preferredStoreId || user.lastStoreId || user.storeId || '';
    // 停用/删除店不可进：上次门店不可用时自动落其他可用店
    const matched = accessibleStores.find((s) => s.storeId === wanted && isStoreUsable(s))
      || accessibleStores.find((s) => isStoreUsable(s))
      || null;
    if (!matched) {
      return { error: '品牌下暂无可用门店（门店已停用或删除）', statusCode: 404 };
    }
    activeStoreId = matched.storeId;
  } else {
    const storeMems = memberships.filter((m) => m.scopeType === 'store');
    if (storeMems.length === 0) {
      return { error: '该账号暂无可访问的门店', statusCode: 403 };
    }
    const wanted = preferredStoreId || user.lastStoreId || user.storeId || '';
    let chosenMem = storeMems.find((m) => m.scopeId === wanted) || storeMems[0];

    const storeDocs = [];
    for (const m of storeMems) {
      const sRes = await db.collection('stores').where({ storeId: m.scopeId }).limit(1).get();
      const sDoc = (sRes.data && sRes.data[0]) || null;
      // 停用/软删除门店成员不可进；多店时自动落其他可用店
      if (sDoc && isStoreUsable(sDoc)) {
        storeDocs.push({ store: sDoc, membership: m });
      }
    }
    if (storeDocs.length === 0) {
      return { error: '所属门店已停用或不存在', statusCode: 404 };
    }
    const chosenEntry = storeDocs.find((e) => e.membership.scopeId === chosenMem.scopeId) || storeDocs[0];
    activeMembership = chosenEntry.membership;
    activeStoreId = chosenEntry.store.storeId;
    activeBrandId = chosenEntry.store.brandId;
    effectiveRole = activeMembership.role || 'viewer';
    accessibleStores = storeDocs.map((e) => e.store);
  }

  const brandRes = await db.collection('brands').where({ brandId: activeBrandId }).limit(1).get();
  const brand = (brandRes.data && brandRes.data[0]) || null;
  if (!brand) {
    return { error: '所属品牌不存在', statusCode: 404 };
  }
  const store = accessibleStores.find((s) => s.storeId === activeStoreId) || accessibleStores[0];
  const permissions = computeEffectivePermissions(effectiveRole, activeMembership.permissions);

  return {
    brand,
    store,
    accessibleStores,
    membership: activeMembership,
    memberships,
    role: effectiveRole,
    permissions,
    permissionSet: new Set(permissions)
  };
}

async function createSession(user, ctx) {
  const token = crypto.randomBytes(32).toString('hex');
  const tokenHash = sha256Hex(token);
  const createdAt = nowIso();
  const expiresAt = new Date(Date.now() + SESSION_TTL_MS).toISOString();
  await db.collection('sessions').add({
    tokenHash,
    userId: user.userId,
    activeBrandId: ctx.brand.brandId,
    activeStoreId: ctx.store.storeId,
    role: ctx.role,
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
  // 滑动续期：剩余不足 1 天时延长到完整 TTL，活跃用户不被 7 天上限打断
  if (sess.expiresAt && Date.parse(sess.expiresAt) - Date.now() < 24 * 60 * 60 * 1000) {
    await db.collection('sessions').doc(sess._id)
      .update({ expiresAt: new Date(Date.now() + SESSION_TTL_MS).toISOString() })
      .catch(() => {});
  }
  const userRes = await db.collection('users').where({ userId: sess.userId }).limit(1).get();
  const user = (userRes.data && userRes.data[0]) || null;
  if (!user || user.active === false) {
    return { error: '账号不存在或已被停用', statusCode: 403 };
  }
  const ctx = await resolveUserContext(user, sess.activeStoreId || user.lastStoreId || user.storeId || '');
  if (ctx.error) {
    return ctx;
  }
  // 会话门店已停用/删除/被移出时 resolve 已落其他可用店，同步会话与上次门店
  if (ctx.store.storeId !== sess.activeStoreId) {
    await db.collection('sessions').doc(sess._id).update({
      activeBrandId: ctx.brand.brandId,
      activeStoreId: ctx.store.storeId,
      role: ctx.role
    }).catch(() => {});
    sess.activeStoreId = ctx.store.storeId;
    await rememberLastStore(user, ctx.store.storeId);
  }
  return { session: sess, user, ...ctx };
}

// 清理某个用户个人的全部数据（云存储背景图、AI 消息、验证码、会话、memberships、user 记录）
async function purgeUserPersonalData(userDoc) {
  const userId = userDoc.userId;
  const prefs = sanitizeUserPrefs(userDoc.prefs);
  if (prefs.customBgFileId && isOwnedBgFileId(prefs.customBgFileId, userId)) {
    await app.deleteFile({ fileList: [prefs.customBgFileId] }).catch(() => {});
  }
  await db.collection('user_ai_messages').where({ userId }).remove().catch(() => {});
  if (userDoc.email) {
    await db.collection('email_codes').where({ email: normalizeEmail(userDoc.email) }).remove().catch(() => {});
  }
  await db.collection('sessions').where({ userId }).remove().catch(() => {});
  await db.collection('memberships').where({ userId }).remove().catch(() => {});
  await db.collection('users').doc(userDoc._id).remove();
}


// ===== 登录/注册限流（P1 修复）=====
// 计数存 auth_rate_limits 集合（key 唯一索引）。集合未创建时 fail-open 并打日志，
// 避免部署遗漏直接锁死登录；部署检查清单必须包含建集合+唯一索引。
function getClientIp(event) {
  const headers = (event && event.headers) || {};
  const xffKey = Object.keys(headers).find((k) => k.toLowerCase() === 'x-forwarded-for');
  const xff = xffKey ? String(headers[xffKey] || '').split(',')[0].trim() : '';
  if (xff) return xff.slice(0, 64);
  const rc = (event && event.requestContext) || {};
  return String(rc.sourceIp || (rc.http && rc.http.sourceIp) || 'unknown').slice(0, 64);
}

async function checkRateLimit(key, maxAttempts, windowMs) {
  try {
    const res = await db.collection('auth_rate_limits').where({ key }).limit(1).get();
    const doc = (res.data && res.data[0]) || null;
    if (!doc) return { limited: false };
    const windowStart = Number(doc.windowStart || 0);
    if (Date.now() - windowStart >= windowMs) return { limited: false };
    if (Number(doc.count || 0) >= maxAttempts) {
      const retryAfterSec = Math.max(1, Math.ceil((windowStart + windowMs - Date.now()) / 1000));
      return { limited: true, retryAfterSec };
    }
    return { limited: false };
  } catch (err) {
    console.error('[teaspace-api] rate limit check failed (fail-open):', err && err.message ? err.message : err);
    return { limited: false };
  }
}

async function recordRateAttempt(key, windowMs) {
  try {
    const res = await db.collection('auth_rate_limits').where({ key }).limit(1).get();
    const doc = (res.data && res.data[0]) || null;
    const nowMs = Date.now();
    if (!doc) {
      await db.collection('auth_rate_limits').add({
        key, count: 1, windowStart: nowMs, updatedAt: nowIso()
      }).catch(async (err) => {
        if (!isDuplicateKeyError(err)) throw err;
        await db.collection('auth_rate_limits').where({ key })
          .update({ count: db.command.inc(1), updatedAt: nowIso() });
      });
      return;
    }
    if (nowMs - Number(doc.windowStart || 0) >= windowMs) {
      await db.collection('auth_rate_limits')
        .where({ _id: doc._id, windowStart: Number(doc.windowStart || 0) })
        .update({ count: 1, windowStart: nowMs, updatedAt: nowIso() });
      return;
    }
    await db.collection('auth_rate_limits').where({ _id: doc._id })
      .update({ count: db.command.inc(1), updatedAt: nowIso() });
  } catch (err) {
    console.error('[teaspace-api] rate limit record failed (fail-open):', err && err.message ? err.message : err);
  }
}

async function clearRateLimit(key) {
  await db.collection('auth_rate_limits').where({ key }).remove().catch(() => {});
}

// ===== 同步推送串行化（P0 修复）=====
// 背景：rev 原先从登录快照的 dataVersion 在内存中分配并无条件写回，并发推送会
// 分配相同 rev、dataVersion 倒退、复合游标漏拉；冲突检测先查后写也不是原子的。
// 修法：以 store_items 中的锁文档（entityType='__sync_lock'，rev 恒为 0，
// 因此不会被 syncPull 拉到）串行化同一作用域的推送。锁的获取依赖
// uniq_item (storeId + entityType + itemId 唯一) 索引的 add 冲突与
// lockVersion 条件更新（CAS）；部署前请确认该唯一索引已创建。
const SYNC_LOCK_ENTITY = '__sync_lock';
const SYNC_LOCK_ITEM_ID = '__lock';
const SYNC_LOCK_TTL_MS = 5000; // 云函数超时上限 3 秒，锁 TTL 覆盖单次执行即可
const SYNC_LOCK_WAIT_MS = 600; // 3 秒超时预算内短等，超时返回 SYNC_BUSY 由客户端重试

function sleepMs(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

// 规范化 JSON（键排序），用于判断重试推送的数据是否与服务端已应用数据一致
function canonicalJson(value) {
  if (value === null || typeof value !== 'object') {
    return JSON.stringify(value === undefined ? null : value);
  }
  if (Array.isArray(value)) {
    return `[${value.map((v) => canonicalJson(v)).join(',')}]`;
  }
  const keys = Object.keys(value).sort();
  return `{${keys.map((k) => `${JSON.stringify(k)}:${canonicalJson(value[k])}`).join(',')}}`;
}

async function tryAcquireSyncLock(containerId, owner) {
  const expiresAt = Date.now() + SYNC_LOCK_TTL_MS;
  try {
    await db.collection('store_items').add({
      storeId: containerId,
      entityType: SYNC_LOCK_ENTITY,
      itemId: SYNC_LOCK_ITEM_ID,
      scope: containerId.startsWith('brand_') ? 'brand' : 'store',
      schemaVersion: SCHEMA_VERSION,
      data: null,
      deleted: true,
      rev: 0,
      lockVersion: 1,
      lockOwner: owner,
      lockExpiresAt: expiresAt,
      updatedAt: nowIso(),
      updatedBy: '',
      clientId: ''
    });
    return 1;
  } catch (err) {
    if (!isDuplicateKeyError(err)) throw err;
  }
  const lockRes = await db.collection('store_items')
    .where({ storeId: containerId, entityType: SYNC_LOCK_ENTITY, itemId: SYNC_LOCK_ITEM_ID })
    .limit(1)
    .get();
  const lock = (lockRes.data && lockRes.data[0]) || null;
  if (!lock) return 0;
  if (Number(lock.lockExpiresAt || 0) > Date.now() && lock.lockOwner !== owner) {
    return 0;
  }
  const casRes = await db.collection('store_items')
    .where({ _id: lock._id, lockVersion: Number(lock.lockVersion || 0) })
    .update({
      lockVersion: Number(lock.lockVersion || 0) + 1,
      lockOwner: owner,
      lockExpiresAt: expiresAt,
      rev: 0,
      updatedAt: nowIso()
    });
  // SDK 的 update 返回形状不稳定：新版为顶层 {updated}，旧版为
  // {stats:{updated}}（与上方邮箱验证码消费的双路兜底一致）。
  // 只认 stats 会把已成功的 CAS 误判为失败并毒化锁（2026-12-30 线上事故）。
  const updated = Number(
    (casRes && casRes.stats && casRes.stats.updated !== undefined)
      ? casRes.stats.updated
      : (casRes && casRes.updated !== undefined ? casRes.updated : 0)
  );
  console.log('[sync-lock] cas', JSON.stringify({
    scope: containerId.startsWith('brand_') ? 'brand' : 'store',
    keys: casRes && typeof casRes === 'object' ? Object.keys(casRes) : [],
    statsKeys: casRes && casRes.stats && typeof casRes.stats === 'object' ? Object.keys(casRes.stats) : [],
    updated
  }));
  if (updated === 1) return Number(lock.lockVersion || 0) + 1;
  // 兜底核实：owner 为本次请求唯一值，若锁文档已写成自己即确已持锁，
  // 不受返回值形状影响。
  const verifyRes = await db.collection('store_items')
    .where({ storeId: containerId, entityType: SYNC_LOCK_ENTITY, itemId: SYNC_LOCK_ITEM_ID })
    .limit(1)
    .get()
    .catch(() => null);
  const verified = verifyRes && verifyRes.data && verifyRes.data[0];
  return (verified && verified.lockOwner === owner
    && Number(verified.lockExpiresAt || 0) > Date.now())
    ? Number(verified.lockVersion || 0) : 0;
}

async function acquireSyncLock(containerId, owner) {
  const deadline = Date.now() + SYNC_LOCK_WAIT_MS;
  try {
    for (;;) {
      const token = await tryAcquireSyncLock(containerId, owner);
      if (token) return token;
      if (Date.now() >= deadline) break;
      await sleepMs(80);
    }
  } catch (err) {
    // 异常路径同样不能残留自己续上的锁
    await releaseSyncLock(containerId, owner);
    throw err;
  }
  // 超时失败：若锁文档属主是自己（CAS 已写入但判定失败等），先释放再返回，
  // 避免毒化残留到 TTL 到期、期间挡住所有推送。release 按 owner 条件更新，
  // 不会误放他人的锁。
  await releaseSyncLock(containerId, owner);
  return 0;
}

// SDK update 返回形状不稳定（顶层 {updated} / 旧版 {stats:{updated}}），
// 形状未知时返回 fallback，由调用方决定默认按成功还是失败处理。
function getUpdateCount(res, fallback) {
  if (res && res.stats && res.stats.updated !== undefined) return Number(res.stats.updated);
  if (res && res.updated !== undefined) return Number(res.updated);
  return fallback;
}

// 锁 fencing（最小版）：预留 dataVersion 前回读锁文档，确认自己仍是属主
// 且未过期。锁 TTL 只有 5 秒，持锁期间若被他人接管，继续分配/预留 rev
// 会与接管者的 rev 撞号，必须中止本次推送由客户端重试。查询失败按失效处理。
async function verifySyncLock(containerId, owner) {
  try {
    const lockRes = await db.collection('store_items')
      .where({ storeId: containerId, entityType: SYNC_LOCK_ENTITY, itemId: SYNC_LOCK_ITEM_ID })
      .limit(1)
      .get();
    const lock = (lockRes.data && lockRes.data[0]) || null;
    return Boolean(lock && lock.lockOwner === owner
      && Number(lock.lockExpiresAt || 0) > Date.now());
  } catch (err) {
    console.warn('[sync-lock] verify failed', JSON.stringify({
      scope: containerId.startsWith('brand_') ? 'brand' : 'store',
      error: String((err && err.message) || err || '').slice(0, 200)
    }));
    return false;
  }
}

// 锁续期：仅当前属主且 fencing token（lockVersion）匹配时 CAS 续期并
// 递增 token。锁已被接管/过期被他人持有时续期失败，调用方必须中止写入。
async function renewSyncLock(containerId, owner, token) {
  const res = await db.collection('store_items')
    .where({
      storeId: containerId, entityType: SYNC_LOCK_ENTITY, itemId: SYNC_LOCK_ITEM_ID,
      lockOwner: owner, lockVersion: token
    })
    .update({ lockVersion: token + 1, lockExpiresAt: Date.now() + SYNC_LOCK_TTL_MS, rev: 0, updatedAt: nowIso() });
  return getUpdateCount(res, 0) === 1 ? token + 1 : 0;
}

// 写前保鲜：剩余有效期不足阈值时续期；续期/校验失败返回 0，调用方中止，
// 过期持有者不得继续写入。返回最新 token。
async function ensureSyncLockFresh(containerId, owner, token, renewThresholdMs) {
  const threshold = renewThresholdMs === undefined ? 1500 : renewThresholdMs;
  try {
    const lockRes = await db.collection('store_items')
      .where({ storeId: containerId, entityType: SYNC_LOCK_ENTITY, itemId: SYNC_LOCK_ITEM_ID })
      .limit(1).get();
    const lock = (lockRes.data && lockRes.data[0]) || null;
    if (!lock || lock.lockOwner !== owner || Number(lock.lockVersion || 0) !== token) return 0;
    if (Number(lock.lockExpiresAt || 0) - Date.now() > threshold) return token;
    if (Number(lock.lockExpiresAt || 0) <= Date.now()) return 0; // 已过期不复活
    return renewSyncLock(containerId, owner, token);
  } catch (err) { return 0; }
}

// 批量写入执行器：allSettled 等当前批全部 DB 操作结束才返回（锁在调用方
// finally 释放，因此不会出现失败先 reject、其余写入仍在飞时释放锁）。
// 一批有失败则不再启动后续批次；已成功保留，失败明细返回调用方进恢复逻辑。
async function runWriteBatches(tasks, batchSize, beforeBatch) {
  const failures = [];
  let succeeded = 0;
  for (let i = 0; i < tasks.length; i += batchSize) {
    if (beforeBatch && !(await beforeBatch())) {
      failures.push({ index: i, error: 'SYNC_LOCK_LOST' });
      break;
    }
    const batch = tasks.slice(i, i + batchSize);
    const results = await Promise.allSettled(batch.map((t) => t.run()));
    results.forEach((r, j) => {
      if (r.status === 'fulfilled') succeeded += 1;
      else failures.push({ index: i + j, task: batch[j], error: String((r.reason && r.reason.message) || r.reason || 'write failed') });
    });
    if (failures.length > 0) break;
  }
  return { succeeded, failures };
}

async function releaseSyncLock(containerId, owner) {
  await db.collection('store_items')
    .where({
      storeId: containerId,
      entityType: SYNC_LOCK_ENTITY,
      itemId: SYNC_LOCK_ITEM_ID,
      lockOwner: owner
    })
    .update({ lockOwner: '', lockExpiresAt: 0, rev: 0, updatedAt: nowIso() })
    .catch((err) => {
      console.warn('[sync-lock] release failed', JSON.stringify({
        scope: containerId.startsWith('brand_') ? 'brand' : 'store',
        error: String((err && err.message) || err || '').slice(0, 200)
      }));
    });
}

// 按复合游标分页拉取单个 storeId 容器（brand_<brandId> 或真实 storeId）
async function pullScopeItems(scopeStoreId, sinceRev, sinceEntityType, sinceItemId, limit) {
  const _ = db.command;
  const cleanSinceRev = Number.isFinite(Number(sinceRev)) && Number(sinceRev) > 0 ? Math.floor(Number(sinceRev)) : 0;
  const cleanEntityType = String(sinceEntityType || '').trim();
  const cleanItemId = String(sinceItemId || '').trim();
  const hasCompositeCursor = cleanSinceRev > 0 && Boolean(cleanItemId);

  const whereClause = hasCompositeCursor
    ? _.and([
        { storeId: scopeStoreId },
        _.or([
          { rev: _.gt(cleanSinceRev) },
          ...(cleanEntityType
            ? [
                { rev: cleanSinceRev, entityType: _.gt(cleanEntityType) },
                { rev: cleanSinceRev, entityType: cleanEntityType, itemId: _.gt(cleanItemId) }
              ]
            : [{ rev: cleanSinceRev, itemId: _.gt(cleanItemId) }])
        ])
      ])
    : { storeId: scopeStoreId, rev: _.gt(cleanSinceRev) };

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
    scope: d.scope || (scopeStoreId.startsWith('brand_') ? 'brand' : 'store'),
    entityType: d.entityType,
    itemId: d.itemId,
    data: d.deleted ? null : (d.data || null),
    deleted: Boolean(d.deleted),
    rev: Number(d.rev || 0),
    schemaVersion: Number(d.schemaVersion || SCHEMA_VERSION),
    updatedAt: d.updatedAt || '',
    updatedBy: d.updatedBy || '',
    clientId: d.clientId || ''
  }));

  const last = items.length > 0 ? items[items.length - 1] : null;
  const nextCursor = {
    sinceRev: last ? last.rev : cleanSinceRev,
    sinceEntityType: last ? last.entityType : cleanEntityType,
    sinceItemId: last ? last.itemId : cleanItemId
  };

  return { items, hasMore, nextCursor, lastRev: nextCursor.sinceRev };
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
        version: '3.0.0',
        architecture: 'B1-brand-store-dual-cursor',
        capabilities: [
          'multiStore',
          'rbac',
          'brandDualCursorSync',
          'accountDeletion',
          'transferBrandOwner',
          'feieProxy',
          'bindPrinter',
          'emailAuth',
          'userSync',
          'cloudStorageBg',
          'storeIsolation',
          'auditLogs',
          'softDeleteStore'
        ],
        time: nowIso()
      }, 200, httpMode);
    }

    // 2. 注册品牌总账号（brand_owner）并自动创建第一家门店
    if (action === 'registerOwner') {
      const storeName = String(input.storeName || '').trim();
      const brandName = String(input.brandName || storeName || '').trim();
      const username = normalizeUsername(input.username);
      const password = String(input.password || '');
      const displayName = String(input.displayName || '品牌主').trim();

      if (!storeName) {
        return formatResponse({ ok: false, error: '请填写首家门店名称' }, 400, httpMode);
      }
      if (!isValidUsername(username)) {
        return formatResponse({ ok: false, error: '账号需为 3-40 位字母、数字或 . _ @ -' }, 400, httpMode);
      }
      if (password.length < MIN_PASSWORD_LENGTH) {
        return formatResponse({ ok: false, error: '密码长度至少 8 位' }, 400, httpMode);
      }

      const registerRateKey = `register:${getClientIp(event)}`;
      const registerLimit = await checkRateLimit(registerRateKey, 5, 60 * 60 * 1000);
      if (registerLimit.limited) {
        return formatResponse({ ok: false, code: 'RATE_LIMITED', error: `注册过于频繁，请 ${registerLimit.retryAfterSec} 秒后重试` }, 429, httpMode);
      }
      await recordRateAttempt(registerRateKey, 60 * 60 * 1000);

      const existRes = await db.collection('users').where({ username }).limit(1).get();
      if (existRes.data && existRes.data.length > 0) {
        return formatResponse({ ok: false, error: '该账号已存在，请更换账号或直接登录' }, 409, httpMode);
      }

      const now = nowIso();
      const brandId = randomId('br', 6);
      const storeId = randomId('st', 6);
      const userId = randomId('u', 6);
      const { salt, hash } = hashPassword(password);

      const brandDoc = {
        brandId,
        name: brandName,
        ownerUserId: userId,
        dataVersion: 0,
        createdAt: now,
        updatedAt: now
      };
      const storeDoc = {
        storeId,
        brandId,
        name: storeName,
        status: 'active',
        dataVersion: 0,
        createdAt: now,
        updatedAt: now
      };
      const userDoc = {
        userId,
        brandId,
        storeId,
        username,
        displayName,
        role: 'brand_owner',
        lastStoreId: storeId,
        passwordSalt: salt,
        passwordHash: hash,
        active: true,
        createdAt: now,
        updatedAt: now
      };
      const membershipDoc = {
        userId,
        scopeType: 'brand',
        scopeId: brandId,
        role: 'brand_owner',
        permissions: {},
        active: true,
        createdAt: now,
        updatedAt: now
      };

      const brandAddRes = await db.collection('brands').add(brandDoc);
      let storeAddRes = null;
      let userAddRes = null;
      try {
        storeAddRes = await db.collection('stores').add(storeDoc);
        userAddRes = await db.collection('users').add(userDoc);
        await db.collection('memberships').add(membershipDoc);
      } catch (err) {
        if (userAddRes && userAddRes.id) await db.collection('users').doc(userAddRes.id).remove().catch(() => {});
        if (storeAddRes && storeAddRes.id) await db.collection('stores').doc(storeAddRes.id).remove().catch(() => {});
        if (brandAddRes && brandAddRes.id) await db.collection('brands').doc(brandAddRes.id).remove().catch(() => {});
        if (isDuplicateKeyError(err)) {
          return formatResponse({ ok: false, error: '该账号已存在，请更换账号或直接登录' }, 409, httpMode);
        }
        throw err;
      }

      const permissions = computeEffectivePermissions('brand_owner', {});
      const ctx = {
        brand: brandDoc,
        store: storeDoc,
        accessibleStores: [storeDoc],
        membership: membershipDoc,
        role: 'brand_owner',
        permissions,
        permissionSet: new Set(permissions)
      };
      const session = await createSession(userDoc, ctx);
      await writeAuditLog(
        { brand: { brandId }, user: userDoc },
        'account.registerOwner', 'user', userId, storeId,
        { username, brandName, storeName }
      );

      return formatResponse({
        ok: true,
        token: session.token,
        expiresAt: session.expiresAt,
        brand: sanitizeBrand(brandDoc),
        store: sanitizeStore(storeDoc),
        stores: [sanitizeStore(storeDoc)],
        role: 'brand_owner',
        permissions,
        user: sanitizeUser(userDoc, { brandId, storeId, role: 'brand_owner' })
      }, 200, httpMode);
    }

    // 3. 账号密码登录
    if (action === 'login') {
      const username = normalizeUsername(input.username);
      const password = String(input.password || '');
      if (!username || !password) {
        return formatResponse({ ok: false, error: '请输入账号和密码' }, 400, httpMode);
      }

      const clientIp = getClientIp(event);
      const loginUserKey = `login:${username}:${clientIp}`;
      const loginIpKey = `login-ip:${clientIp}`;
      const loginWindowMs = 15 * 60 * 1000;
      const userLimit = await checkRateLimit(loginUserKey, 10, loginWindowMs);
      const ipLimit = userLimit.limited ? userLimit : await checkRateLimit(loginIpKey, 30, loginWindowMs);
      if (ipLimit.limited) {
        return formatResponse({ ok: false, code: 'RATE_LIMITED', error: `登录尝试过于频繁，请 ${ipLimit.retryAfterSec} 秒后重试` }, 429, httpMode);
      }

      const userRes = await db.collection('users').where({ username }).limit(1).get();
      const user = (userRes.data && userRes.data[0]) || null;
      if (!user || !verifyPassword(password, user.passwordSalt, user.passwordHash)) {
        await recordRateAttempt(loginUserKey, loginWindowMs);
        await recordRateAttempt(loginIpKey, loginWindowMs);
        // 登录失败审计（限流拦截不写，避免攻击者刷爆 audit_logs）
        await writeAuditLog(
          { brand: { brandId: user ? (user.brandId || '') : '' }, user: user || { userId: '', username } },
          'account.login', 'user', user ? user.userId : '', '',
          { result: 'failure', reason: 'bad_credentials', username }
        );
        return formatResponse({ ok: false, error: '账号或密码错误' }, 401, httpMode);
      }
      await clearRateLimit(loginUserKey);
      if (user.active === false) {
        await writeAuditLog(
          { brand: { brandId: user.brandId || '' }, user },
          'account.login', 'user', user.userId, '',
          { result: 'failure', reason: 'account_disabled', username }
        );
        return formatResponse({ ok: false, error: '该账号已被停用，请联系管理员' }, 403, httpMode);
      }

      const ctx = await resolveUserContext(user, String(input.storeId || '').trim());
      if (ctx.error) {
        await writeAuditLog(
          { brand: { brandId: user.brandId || '' }, user },
          'account.login', 'user', user.userId, '',
          { result: 'failure', reason: 'no_context', username }
        );
        return formatResponse({ ok: false, error: ctx.error }, ctx.statusCode, httpMode);
      }

      const session = await createSession(user, ctx);
      await rememberLastStore(user, ctx.store.storeId);
      await writeAuditLog(
        { brand: ctx.brand, user },
        'account.login', 'user', user.userId, ctx.store.storeId,
        { result: 'success', username }
      );
      return formatResponse({
        ok: true,
        token: session.token,
        expiresAt: session.expiresAt,
        brand: sanitizeBrand(ctx.brand),
        store: sanitizeStore(ctx.store),
        stores: ctx.accessibleStores.map(sanitizeStore),
        role: ctx.role,
        permissions: ctx.permissions,
        user: await buildSelfUserPayload(user, {
          brandId: ctx.brand.brandId,
          storeId: ctx.store.storeId,
          role: ctx.role
        })
      }, 200, httpMode);
    }

    // 3b. 发送邮箱验证码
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
          __emailCooldownMemory.set(cooldownKey, Date.now());
          return formatResponse({ ok: true, message: '若该邮箱已绑定账号，验证码已发送至邮箱' }, 200, httpMode);
        }
      }

      const nowMs = Date.now();
      const now = nowIso();
      await db.collection('email_codes')
        .where({ email, expiresAt: db.command.lt(now) })
        .remove()
        .catch(() => {});

      const code = generateEmailCode();
      const codeSalt = crypto.randomBytes(16).toString('hex');
      const addRes = await db.collection('email_codes').add({
        email,
        purpose,
        codeSalt,
        codeHash: sha256Hex(`${codeSalt}:${email}:${purpose}:${code}`),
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

    // 3c. 通过邮箱验证码重置密码
    if (action === 'resetPasswordByEmail') {
      const email = normalizeEmail(input.email);
      const newPassword = String(input.newPassword || '');
      if (!isValidEmail(email)) {
        return formatResponse({ ok: false, error: '请输入有效的邮箱地址' }, 400, httpMode);
      }
      if (newPassword.length < MIN_PASSWORD_LENGTH) {
        return formatResponse({ ok: false, error: '新密码长度至少 8 位' }, 400, httpMode);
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
      await db.collection('sessions').where({ userId: user.userId }).remove().catch(() => {});
      const resetAuditOk = await writeAuditLog(
        { brand: { brandId: user.brandId || '' }, user },
        'account.resetPasswordByEmail', 'user', user.userId, '',
        { method: 'emailCode' }
      );
      return formatResponse({ ok: true, message: '密码已重置，请使用新密码登录',
        ...auditWarningFor('account.resetPasswordByEmail', resetAuditOk) }, 200, httpMode);
    }

    // 3d. 通过邮箱验证码直接登录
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
        return formatResponse({ ok: false, error: '验证码无效或已过期' }, 401, httpMode);
      }
      if (user.active === false) {
        return formatResponse({ ok: false, error: '该账号已被停用' }, 403, httpMode);
      }
      const ctx = await resolveUserContext(user, String(input.storeId || '').trim());
      if (ctx.error) {
        return formatResponse({ ok: false, error: ctx.error }, ctx.statusCode, httpMode);
      }
      const session = await createSession(user, ctx);
      await rememberLastStore(user, ctx.store.storeId);
      await writeAuditLog(
        { brand: ctx.brand, user },
        'account.login', 'user', user.userId, ctx.store.storeId,
        { result: 'success', method: 'emailCode', username: user.username }
      );
      return formatResponse({
        ok: true,
        token: session.token,
        expiresAt: session.expiresAt,
        brand: sanitizeBrand(ctx.brand),
        store: sanitizeStore(ctx.store),
        stores: ctx.accessibleStores.map(sanitizeStore),
        role: ctx.role,
        permissions: ctx.permissions,
        user: await buildSelfUserPayload(user, {
          brandId: ctx.brand.brandId,
          storeId: ctx.store.storeId,
          role: ctx.role
        })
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
        brand: sanitizeBrand(auth.brand),
        store: sanitizeStore(auth.store),
        stores: auth.accessibleStores.map(sanitizeStore),
        role: auth.role,
        permissions: auth.permissions,
        user: await buildSelfUserPayload(auth.user, {
          brandId: auth.brand.brandId,
          storeId: auth.store.storeId,
          role: auth.role
        })
      }, 200, httpMode);
    }

    // 4b. 更新本人资料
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
        user: await buildSelfUserPayload({ ...auth.user, ...patch }, {
          brandId: auth.brand.brandId,
          storeId: auth.store.storeId,
          role: auth.role
        })
      }, 200, httpMode);
    }

    // 4c. 上传/清除本人自定义背景图
    if (action === 'uploadUserBg') {
      const prevPrefs = sanitizeUserPrefs(auth.user.prefs);
      const oldFileId = prevPrefs.customBgFileId;
      const updatedAt = nowIso();

      if (input.clear === true || !input.dataUrl) {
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

    // 4d. 更新本人外观偏好与 AI 配置
    if (action === 'updateUserPrefs') {
      const patch = { updatedAt: nowIso() };
      let aiConfigAudit = null;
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
          await app.deleteFile({ fileList: [prevPrefs.customBgFileId] }).catch(() => {});
        }
        nextPrefs.customBgFileId = (nextFileId && isOwnedBgFileId(nextFileId, auth.user.userId)) ? nextFileId : '';
        prefsChanged = true;
      }
      if (prefsChanged) {
        patch.prefs = nextPrefs;
      }
      if (input.aiConfig !== undefined) {
        const cleanAi = sanitizeAiConfig(input.aiConfig);
        if (cleanAi.apiKey && !getDataEncryptKey()) {
          return formatResponse({
            ok: false,
            error: '服务端未配置 DATA_ENCRYPT_KEY，为保护 API 密钥安全暂无法保存 AI 配置，请联系管理员'
          }, 500, httpMode);
        }
        patch.aiConfigEnc = encryptSecretObj(cleanAi);
        // 只记已设置/已清除 + provider，绝不记 Key 本身
        aiConfigAudit = { status: cleanAi.apiKey ? 'set' : 'cleared', provider: cleanAi.provider };
      }
      await db.collection('users').doc(auth.user._id).update(patch);
      if (aiConfigAudit) {
        await writeAuditLog(auth, 'account.aiConfigChange', 'user', auth.user.userId,
          auth.store.storeId, aiConfigAudit);
      }
      return formatResponse({
        ok: true,
        user: await buildSelfUserPayload({ ...auth.user, ...patch }, {
          brandId: auth.brand.brandId,
          storeId: auth.store.storeId,
          role: auth.role
        })
      }, 200, httpMode);
    }

    // 4e. 同步本人 AI 聊天记录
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

      const incoming = sanitizeAiMessages(input.messages);
      // 并集合并而非整表覆盖（P2）：双设备并发推送不互相吞记录。
      // 匹配键优先稳定 id，Web 端无 id 时用 role+text 多重集匹配；
      // 明确清空需 input.clear=true，空数组推送默认不清空（防误清）。
      let cleanMessages;
      if (input.clear === true) {
        cleanMessages = [];
      } else if (existing && Array.isArray(existing.messages) && existing.messages.length > 0) {
        const existingClean = sanitizeAiMessages(existing.messages);
        const unmatched = [...existingClean];
        const appended = [];
        for (const msg of incoming) {
          const idx = unmatched.findIndex((e) => (
            (msg.id && e.id && msg.id === e.id)
            || (e.role === msg.role && e.text === msg.text)
          ));
          if (idx >= 0) unmatched.splice(idx, 1);
          else appended.push(msg);
        }
        cleanMessages = [...existingClean, ...appended].slice(-MAX_AI_MESSAGES);
      } else {
        cleanMessages = incoming;
      }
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
      await db.collection('sessions').doc(auth.session._id).remove().catch(() => {});
      return formatResponse({ ok: true }, 200, httpMode);
    }

    // 6. 修改自己密码
    if (action === 'changePassword') {
      const oldPassword = String(input.oldPassword || '');
      const newPassword = String(input.newPassword || '');
      if (!verifyPassword(oldPassword, auth.user.passwordSalt, auth.user.passwordHash)) {
        await writeAuditLog(auth, 'account.changePassword', 'user', auth.user.userId,
          auth.store.storeId, { result: 'failure', reason: 'bad_old_password' });
        return formatResponse({ ok: false, error: '原密码不正确' }, 400, httpMode);
      }
      if (newPassword.length < MIN_PASSWORD_LENGTH) {
        return formatResponse({ ok: false, error: '新密码长度至少 8 位' }, 400, httpMode);
      }
      const { salt, hash } = hashPassword(newPassword);
      await db.collection('users').doc(auth.user._id).update({
        passwordSalt: salt,
        passwordHash: hash,
        updatedAt: nowIso()
      });
      await db.collection('sessions')
        .where({ userId: auth.user.userId, _id: db.command.neq(auth.session._id) })
        .remove()
        .catch(() => {});
      const changeAuditOk = await writeAuditLog(auth, 'account.changePassword', 'user', auth.user.userId,
        auth.store.storeId, { result: 'success' });
      return formatResponse({ ok: true,
        ...auditWarningFor('account.changePassword', changeAuditOk) }, 200, httpMode);
    }

    // 6b. 绑定或更换已验证邮箱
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
      // 只记邮箱域名，不记全文
      await writeAuditLog(auth, 'account.bindEmail', 'user', auth.user.userId,
        auth.store.storeId, { emailDomain: email.split('@')[1] || '' });
      return formatResponse({
        ok: true,
        user: await buildSelfUserPayload({ ...auth.user, email, emailVerified: true, updatedAt }, {
          brandId: auth.brand.brandId,
          storeId: auth.store.storeId,
          role: auth.role
        })
      }, 200, httpMode);
    }

    // 7. 列出我可访问的门店
    if (action === 'listMyStores') {
      return formatResponse({
        ok: true,
        brand: sanitizeBrand(auth.brand),
        activeStoreId: auth.store.storeId,
        stores: auth.accessibleStores.map(sanitizeStore)
      }, 200, httpMode);
    }

    // 7b. 切换当前门店
    if (action === 'switchStore') {
      const targetStoreId = String(input.storeId || '').trim();
      if (!targetStoreId) {
        return formatResponse({ ok: false, error: '缺少 storeId' }, 400, httpMode);
      }
      const targetStore = auth.accessibleStores.find((s) => s.storeId === targetStoreId);
      if (!targetStore) {
        return formatResponse({ ok: false, error: '无权访问该门店或门店不存在' }, 403, httpMode);
      }
      if (!isStoreUsable(targetStore)) {
        return formatResponse({ ok: false, error: '该门店已停用或删除，不能切换进入' }, 403, httpMode);
      }
      const nextCtx = await resolveUserContext(auth.user, targetStoreId);
      if (nextCtx.error) {
        return formatResponse({ ok: false, error: nextCtx.error }, nextCtx.statusCode, httpMode);
      }
      if (nextCtx.store.storeId !== targetStoreId) {
        return formatResponse({ ok: false, error: '无权访问该门店或门店已停用' }, 403, httpMode);
      }
      await db.collection('sessions').doc(auth.session._id).update({
        activeBrandId: nextCtx.brand.brandId,
        activeStoreId: nextCtx.store.storeId,
        role: nextCtx.role
      });
      await rememberLastStore(auth.user, nextCtx.store.storeId);
      return formatResponse({
        ok: true,
        brand: sanitizeBrand(nextCtx.brand),
        store: sanitizeStore(nextCtx.store),
        stores: nextCtx.accessibleStores.map(sanitizeStore),
        role: nextCtx.role,
        permissions: nextCtx.permissions
      }, 200, httpMode);
    }

    // 8. 双游标增量拉取（品牌主数据 + 当前门店数据）
    if (action === 'syncPull') {
      const clientStoreId = String(input.storeId || '').trim();
      if (clientStoreId && clientStoreId !== auth.store.storeId) {
        return formatResponse({
          ok: false, code: 'STORE_MISMATCH',
          error: '客户端门店与登录会话门店不一致，请先切换门店对齐后再同步',
          serverStoreId: auth.store.storeId, storeId: auth.store.storeId
        }, 409, httpMode);
      }
      const permErr = requirePermission(auth, 'dataRead', '权限不足：当前账号无数据读取权限');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const brandId = auth.brand.brandId;
      const storeId = auth.store.storeId;
      const limitRaw = Number(input.limit || SYNC_PAGE_SIZE);
      const limit = Number.isFinite(limitRaw) ? Math.max(1, Math.min(SYNC_PAGE_SIZE, Math.floor(limitRaw))) : SYNC_PAGE_SIZE;

      const [brandPage, storePage] = await Promise.all([
        pullScopeItems(
          brandContainerId(brandId),
          input.brandSinceRev || 0,
          input.brandSinceEntityType || '',
          input.brandSinceItemId || '',
          limit
        ),
        pullScopeItems(
          storeId,
          input.storeSinceRev !== undefined ? input.storeSinceRev : (input.sinceRev || 0),
          input.storeSinceEntityType || input.sinceEntityType || '',
          input.storeSinceItemId || input.sinceItemId || '',
          limit
        )
      ]);

      const brandRev = Math.max(Number(auth.brand.dataVersion || 0), brandPage.lastRev);
      const storeRev = Math.max(Number(auth.store.dataVersion || 0), storePage.lastRev);

      return formatResponse({
        ok: true,
        brandId,
        brandName: auth.brand.name,
        storeId,
        storeName: auth.store.name,
        role: auth.role,
        permissions: auth.permissions,
        brandRev,
        storeRev,
        nextBrandCursor: brandPage.nextCursor,
        nextStoreCursor: storePage.nextCursor,
        hasMoreBrand: brandPage.hasMore,
        hasMoreStore: storePage.hasMore,
        brandItems: brandPage.items,
        storeItems: storePage.items
      }, 200, httpMode);
    }

    // 9. 按权限校验的双作用域增量推送
    if (action === 'syncPush') {
      const clientStoreId = String(input.storeId || '').trim();
      if (clientStoreId && clientStoreId !== auth.store.storeId) {
        return formatResponse({
          ok: false, code: 'STORE_MISMATCH',
          error: '客户端门店与登录会话门店不一致，请先切换门店对齐后再同步',
          serverStoreId: auth.store.storeId, storeId: auth.store.storeId
        }, 409, httpMode);
      }
      const rawChanges = Array.isArray(input.changes) ? input.changes : [];
      if (rawChanges.length === 0) {
        return formatResponse({
          ok: true,
          storeId: auth.store.storeId,
          brandRev: Number(auth.brand.dataVersion || 0),
          storeRev: Number(auth.store.dataVersion || 0),
          applied: [],
          conflicts: [],
          rejected: []
        }, 200, httpMode);
      }
      if (rawChanges.length > 500) {
        return formatResponse({ ok: false, error: '单次增量推送不能超过 500 条' }, 400, httpMode);
      }
      let batchBytes = 0;
      try { batchBytes = Buffer.byteLength(JSON.stringify(rawChanges), 'utf8'); } catch { batchBytes = MAX_SYNC_BATCH_BYTES + 1; }
      if (batchBytes > MAX_SYNC_BATCH_BYTES) {
        return formatResponse({ ok: false, error: '单次增量推送数据总量超过 2MB 上限' }, 413, httpMode);
      }

      const brandId = auth.brand.brandId;
      const storeId = auth.store.storeId;
      const clientId = String(input.clientId || '').trim().slice(0, 64);
      const now = nowIso();
      const updatedBy = auth.user.displayName || auth.user.username;

      let nextBrandRev = Number(auth.brand.dataVersion || 0);
      let nextStoreRev = Number(auth.store.dataVersion || 0);
      let brandDirty = false;
      let storeDirty = false;

      const applied = [];
      const conflicts = [];
      const rejected = [];

      const validChanges = [];
      const lookupGroups = new Map();

      // 同批重复条目去重：按 (container, entityType, itemId) 只保留最后一条，
      // rev 只分配一次，避免同批两条写同一条目互相覆盖且游标多跳。
      // entityType/itemId 不合法的条目用唯一键保留，照常走下方 rejected。
      const dedupedByKey = new Map();
      rawChanges.forEach((ch, idx) => {
        const entityType = ch && typeof ch === 'object' ? String(ch.entityType || '').trim() : '';
        const itemId = ch && typeof ch === 'object' ? String(ch.itemId || '').trim() : '';
        const rule = ENTITY_SCOPE_MAP[entityType];
        const key = rule && itemId
          ? `${rule.scope === 'brand' ? brandContainerId(brandId) : storeId}::${entityType}::${itemId}`
          : `__invalid_${idx}`;
        dedupedByKey.delete(key);
        dedupedByKey.set(key, ch);
      });
      const dedupedChanges = Array.from(dedupedByKey.values());

      for (const ch of dedupedChanges) {
        if (!ch || typeof ch !== 'object') continue;
        const entityType = String(ch.entityType || '').trim();
        const itemId = String(ch.itemId || '').trim();
        const rule = ENTITY_SCOPE_MAP[entityType];
        if (!rule || !itemId || itemId.length > 120) {
          rejected.push({ entityType, itemId, reason: 'INVALID_ENTITY' });
          continue;
        }
        if (!hasPermission(auth, rule.writePerm)) {
          rejected.push({ entityType, itemId, reason: 'FORBIDDEN', requiredPerm: rule.writePerm });
          continue;
        }
        const dataErr = validateSyncChangeData(entityType, itemId, Boolean(ch.deleted), ch.data);
        if (dataErr) {
          rejected.push({ entityType, itemId, reason: 'INVALID_DATA', detail: dataErr });
          continue;
        }

        const targetContainerId = rule.scope === 'brand' ? brandContainerId(brandId) : storeId;
        const groupKey = `${targetContainerId}::${entityType}`;
        if (!lookupGroups.has(groupKey)) {
          lookupGroups.set(groupKey, { storeId: targetContainerId, entityType, ids: new Set() });
        }
        lookupGroups.get(groupKey).ids.add(itemId);
        validChanges.push({ ch, entityType, itemId, rule, targetContainerId });
      }

      // 串行化同一作用域的并发推送（P0 修复）：固定 brand -> store 加锁顺序防死锁。
      // 锁内重读 dataVersion 分配 rev，冲突检测与写入因此不会被其他推送插入。
      const lockOwner = randomId('synclock', 12);
      const lockedContainers = [];
      const lockTokens = new Map(); // containerId -> fencing token (lockVersion)
      // 响应先存变量、锁释放后再返回：墓碑清理要移到锁外执行（见 try 后）
      let pushResponse = null;
      let pushAppliedOk = false;
      const needBrandLock = validChanges.some((e) => e.rule.scope === 'brand');
      const needStoreLock = validChanges.some((e) => e.rule.scope === 'store');
      const lockWaitStart = Date.now();
      let lockAcquiredAt = 0;
      // try/finally 覆盖加锁阶段：第二把锁失败/抛异常时 finally 释放第一把，
      // 不再泄漏到 TTL。
      try {
      if (needBrandLock) {
        const brandToken = await acquireSyncLock(brandContainerId(brandId), lockOwner);
        if (!brandToken) {
          return formatResponse({ ok: false, code: 'SYNC_BUSY', error: '云端同步繁忙，请稍后重试' }, 409, httpMode);
        }
        lockedContainers.push(brandContainerId(brandId));
        lockTokens.set(brandContainerId(brandId), brandToken);
      }
      if (needStoreLock) {
        const storeToken = await acquireSyncLock(storeId, lockOwner);
        if (!storeToken) {
          return formatResponse({ ok: false, code: 'SYNC_BUSY', error: '云端同步繁忙，请稍后重试' }, 409, httpMode);
        }
        lockedContainers.push(storeId);
        lockTokens.set(storeId, storeToken);
      }
      lockAcquiredAt = Date.now();
      console.log('[sync-lock] acquired', JSON.stringify({
        locks: lockedContainers.length,
        waitMs: lockAcquiredAt - lockWaitStart
      }));

      // 锁内重读最新 dataVersion，登录快照可能已被其他推送推进
      if (needBrandLock) {
        const freshBrandRes = await db.collection('brands').where({ brandId }).limit(1).get();
        const freshBrand = (freshBrandRes.data && freshBrandRes.data[0]) || null;
        if (freshBrand) nextBrandRev = Math.max(nextBrandRev, Number(freshBrand.dataVersion || 0));
      }
      if (needStoreLock) {
        const freshStoreRes = await db.collection('stores').where({ storeId }).limit(1).get();
        const freshStore = (freshStoreRes.data && freshStoreRes.data[0]) || null;
        if (freshStore) nextStoreRev = Math.max(nextStoreRev, Number(freshStore.dataVersion || 0));
      }

      // 批量并发查询已存在记录，避免逐条串行 DB 往返突破 3 秒云函数超时
      const existingMap = new Map();
      const lookupTasks = [];
      for (const group of lookupGroups.values()) {
        const allIds = Array.from(group.ids);
        for (let i = 0; i < allIds.length; i += 50) {
          const chunkIds = allIds.slice(i, i + 50);
          lookupTasks.push(async () => {
            const existRes = await db.collection('store_items')
              .where({
                storeId: group.storeId,
                entityType: group.entityType,
                itemId: db.command.in(chunkIds)
              })
              .limit(chunkIds.length)
              .get();
            for (const doc of (existRes.data || [])) {
              existingMap.set(`${doc.storeId}::${doc.entityType}::${doc.itemId}`, doc);
            }
          });
        }
      }
      for (let i = 0; i < lookupTasks.length; i += 8) {
        const lookupResults = await Promise.allSettled(lookupTasks.slice(i, i + 8).map((fn) => fn()));
        const lookupFailure = lookupResults.find((r) => r.status === 'rejected');
        if (lookupFailure) throw lookupFailure.reason;
      }

      const writeTasks = [];
      const seenNewInBatch = new Set();
      // 库存流水（汇总一条事件，明细上限 50 条，见写入后审计）
      const inventoryAuditChanges = [];

      for (const entry of validChanges) {
        const { ch, entityType, itemId, rule, targetContainerId } = entry;
        const mapKey = `${targetContainerId}::${entityType}::${itemId}`;
        const existing = existingMap.get(mapKey) || null;
        const deleted = Boolean(ch.deleted);
        const hasBaseRev = ch.baseRev !== undefined && ch.baseRev !== null && Number.isFinite(Number(ch.baseRev));
        const baseRev = hasBaseRev ? Number(ch.baseRev) : null;
        const serverRev = existing ? Number(existing.rev || 0) : 0;

        // 幂等重试（P0 修复）：服务端已是本次要写的数据（上次推送已应用但
        // 响应丢失/部分失败后原样重试），直接按已应用返回，不产生伪冲突、不分配新 rev
        const incomingData = deleted ? null : (ch.data && typeof ch.data === 'object' ? ch.data : null);
        if (existing && Boolean(existing.deleted) === deleted
          && canonicalJson(existing.deleted ? null : (existing.data || null)) === canonicalJson(incomingData)) {
          applied.push({ scope: rule.scope, entityType, itemId, rev: serverRev, deleted });
          continue;
        }

        const forceItem = ch.force === true;
        // 冲突判定（幂等相同数据分支已先行返回）：
        // - 服务端更新（serverRev > baseRev）或无基线：真并发冲突；
        // - baseRev > serverRev：客户端基线超前于服务端（服务端数据被回滚/
        //   换库/墓碑已清理），不能静默覆盖，报冲突；
        // - baseRev > 0 但服务端无此条目：条目已被删除且墓碑过期清理，
        //   旧客户端编辑不能让它复活，报冲突（serverItem 以墓碑形态返回，
        //   兼容客户端冲突处理；用户显式 force 仍可恢复）。
        if (!forceItem && ((existing && (baseRev === null || serverRev !== baseRev))
          || (!existing && baseRev !== null && baseRev > 0))) {
          conflicts.push({
            scope: rule.scope,
            entityType,
            itemId,
            baseRev,
            reason: !existing
              ? 'SERVER_MISSING'
              : (baseRev !== null && baseRev > serverRev ? 'BASE_REV_AHEAD' : 'SERVER_NEWER'),
            serverItem: existing ? {
              scope: rule.scope,
              entityType: existing.entityType,
              itemId: existing.itemId,
              data: existing.deleted ? null : (existing.data || null),
              deleted: Boolean(existing.deleted),
              rev: serverRev,
              updatedAt: existing.updatedAt || '',
              updatedBy: existing.updatedBy || '',
              clientId: existing.clientId || ''
            } : {
              scope: rule.scope,
              entityType,
              itemId,
              data: null,
              deleted: true,
              rev: 0,
              updatedAt: '',
              updatedBy: '',
              clientId: ''
            }
          });
          continue;
        }

        let newRev;
        if (rule.scope === 'brand') {
          nextBrandRev += 1;
          newRev = nextBrandRev;
          brandDirty = true;
        } else {
          nextStoreRev += 1;
          newRev = nextStoreRev;
          storeDirty = true;
        }

        const docPatch = {
          scope: rule.scope,
          schemaVersion: SCHEMA_VERSION,
          data: deleted ? null : (ch.data && typeof ch.data === 'object' ? ch.data : null),
          deleted,
          rev: newRev,
          updatedAt: now,
          updatedBy,
          clientId
        };

        // 条件写 fencing：更新只在服务端 rev 仍为写入前值（或低于新 rev）时
        // 生效，过期锁持有者的延迟写无法覆盖接管者已写的新 rev；条件不满足
        // 按写入失败处理，客户端重试走冲突/幂等收敛。
        const taskMeta = { scope: rule.scope, entityType, itemId, rev: newRev };
        const conditionalUpdate = (query) => async () => {
          const res = await db.collection('store_items').where(query).update(docPatch);
          if (getUpdateCount(res, 1) === 0) throw new Error('SYNC_WRITE_FENCED');
          return res;
        };
        if (existing) {
          existingMap.set(mapKey, { ...existing, ...docPatch });
          writeTasks.push({ ...taskMeta, run: conditionalUpdate(existing._id
            ? { _id: existing._id, rev: serverRev }
            : { storeId: targetContainerId, entityType, itemId, rev: serverRev }) });
        } else if (seenNewInBatch.has(mapKey)) {
          writeTasks.push({ ...taskMeta, run: conditionalUpdate({
            storeId: targetContainerId, entityType, itemId, rev: db.command.lt(newRev)
          }) });
        } else {
          seenNewInBatch.add(mapKey);
          existingMap.set(mapKey, { storeId: targetContainerId, entityType, itemId, ...docPatch });
          writeTasks.push({ ...taskMeta, run: () => db.collection('store_items').add({
            storeId: targetContainerId,
            entityType,
            itemId,
            ...docPatch
          }) });
        }
        applied.push({ scope: rule.scope, entityType, itemId, rev: newRev, deleted });
        if (entityType === 'inventory') {
          const oldQty = existing && !existing.deleted && existing.data
            && typeof existing.data.qty === 'number' && Number.isFinite(existing.data.qty)
            ? existing.data.qty : null;
          const newQty = !deleted && ch.data && typeof ch.data.qty === 'number'
            ? ch.data.qty : null;
          inventoryAuditChanges.push({ itemId, oldQty, newQty, rev: newRev, deleted });
        }
      }

      // rev 预留（P0 修复）：分配完 rev 后、写条目前，先把 dataVersion 推进到
      // 已分配上限再写条目。旧顺序（先写条目后推进、推进失败被吞）会让已落盘
      // 条目的 rev 被下一次推送复用，复合游标漏拉；预留后条目写入失败只在
      // rev 序列留空洞（游标按 > 比较，空洞无害）。无实际变更（brandDirty/
      // storeDirty 均为 false，如全幂等/全冲突）不推进。
      let reserveFailed = false;
      if (brandDirty || storeDirty) {
        // 锁 fencing：预留前回读锁文档确认属主未过期，失效中止返回 409
        const containersToVerify = [];
        if (brandDirty) containersToVerify.push(brandContainerId(brandId));
        if (storeDirty) containersToVerify.push(storeId);
        for (const containerId of containersToVerify) {
          if (!(await verifySyncLock(containerId, lockOwner))) {
            reserveFailed = true;
            break;
          }
        }
        if (reserveFailed) {
          pushResponse = formatResponse({
            ok: false, code: 'SYNC_LOCK_LOST',
            error: '云端同步锁已失效，请稍后重试'
          }, 409, httpMode);
        } else {
          const reserveScopes = [];
          if (brandDirty) {
            reserveScopes.push({
              collection: 'brands', docId: auth.brand._id, query: { brandId }, nextRev: nextBrandRev
            });
          }
          if (storeDirty) {
            reserveScopes.push({
              collection: 'stores', docId: auth.store._id, query: { storeId }, nextRev: nextStoreRev
            });
          }
          for (const scope of reserveScopes) {
            // 条件推进（dataVersion < 已分配上限才写），防止锁失效竞态下把
            // 接管者已推进的 dataVersion 写回去造成倒退。
            const reserveRes = await db.collection(scope.collection)
              .where({ _id: scope.docId, dataVersion: db.command.lt(scope.nextRev) })
              .update({ dataVersion: scope.nextRev, updatedAt: now });
            if (getUpdateCount(reserveRes, 1) === 0) {
              // 未推进：回读确认是已被他人推进到 >= 上限（rev 可能撞号，中止）
              // 还是存量文档缺 dataVersion 字段（无条件补写后继续）。
              const curRes = await db.collection(scope.collection).where(scope.query).limit(1).get();
              const curDoc = (curRes.data && curRes.data[0]) || null;
              const curRev = curDoc ? Number(curDoc.dataVersion || 0) : 0;
              if (curRev >= scope.nextRev) {
                reserveFailed = true;
                pushResponse = formatResponse({
                  ok: false, code: 'SYNC_LOCK_LOST',
                  error: '云端数据版本已被其他推送推进，请稍后重试'
                }, 409, httpMode);
                break;
              }
              await db.collection(scope.collection).doc(scope.docId)
                .update({ dataVersion: scope.nextRev, updatedAt: now });
            }
          }
        }
      }

      if (!reserveFailed) {
        // 分批并发写入（每批 10 条）：allSettled 等整批结束才继续/释放锁；
        // 每批前校验并按需续期锁，失锁中止后续批次。部分失败保留已成功
        // 数据并返回 SYNC_PARTIAL_FAILURE，客户端原样重试幂等收敛。
        const writeOutcome = await runWriteBatches(writeTasks, 10, async () => {
          for (const containerId of lockedContainers) {
            const fresh = await ensureSyncLockFresh(containerId, lockOwner, lockTokens.get(containerId));
            if (!fresh) return false;
            lockTokens.set(containerId, fresh);
          }
          return true;
        });
        if (writeOutcome.failures.length > 0) {
          const failedKeys = new Set(writeOutcome.failures
            .filter((f) => f.task)
            .map((f) => `${f.task.scope}::${f.task.entityType}::${f.task.itemId}`));
          pushResponse = formatResponse({
            ok: false,
            code: 'SYNC_PARTIAL_FAILURE',
            error: '部分数据写入失败，请重试同步',
            applied: applied.filter((a) => !failedKeys.has(`${a.scope}::${a.entityType}::${a.itemId}`)),
            failed: writeOutcome.failures.map((f) => f.task
              ? { scope: f.task.scope, entityType: f.task.entityType, itemId: f.task.itemId, error: f.error }
              : { error: f.error }),
            conflicts,
            rejected,
            brandRev: nextBrandRev,
            storeRev: nextStoreRev
          }, 500, httpMode);
        } else {

        // 库存流水：锁内写一条汇总审计（actor 在审计文档 actorId/actorName），
        // 明细上限 50 条，避免逐条写拖慢持锁。审计失败不回滚已应用数据，
        // 响应带 auditWarning 提示核查。
        let syncAuditWarning = '';
        if (inventoryAuditChanges.length > 0) {
          const auditOk = await writeAuditLog(auth, 'inventory.syncPush', 'inventory', storeId, storeId, {
            count: inventoryAuditChanges.length,
            truncated: inventoryAuditChanges.length > 50,
            changes: inventoryAuditChanges.slice(0, 50)
          });
          if (!auditOk) {
            syncAuditWarning = '库存流水审计写入失败，数据已同步，请联系管理员核查 audit_logs';
          }
        }

        if (applied.length === 0 && conflicts.length === 0 && rejected.length > 0 && rejected.every((r) => r.reason === 'FORBIDDEN')) {
          pushResponse = formatResponse({
            ok: false,
            code: 'FORBIDDEN',
            error: '权限不足：当前角色无权修改这些数据',
            rejected
          }, 403, httpMode);
        } else {
          pushAppliedOk = true;
          pushResponse = formatResponse({
            ok: true,
            storeId: storeId,
            brandRev: nextBrandRev,
            storeRev: nextStoreRev,
            applied,
            conflicts,
            rejected,
            updatedAt: now,
            updatedBy,
            ...(syncAuditWarning ? { auditWarning: syncAuditWarning } : {})
          }, 200, httpMode);
        }
        }
      }
      } catch (pushErr) {
        // 部分失败兜底：正常路径已在写条目前预留 dataVersion，此处仅处理
        // 预留本身中途失败等情形。回读确认当前值仍小于已分配上限才推进，
        // 避免无条件写回把接管者推进的 dataVersion 写倒退；预留已成功时
        // 当前值 == 上限，自动跳过，失败条目只留 rev 空洞。
        // 客户端原样重试时，已应用条目走上方幂等分支收敛。
        const salvageScopes = [];
        if (brandDirty) {
          salvageScopes.push({
            collection: 'brands', docId: auth.brand._id, query: { brandId }, nextRev: nextBrandRev
          });
        }
        if (storeDirty) {
          salvageScopes.push({
            collection: 'stores', docId: auth.store._id, query: { storeId }, nextRev: nextStoreRev
          });
        }
        for (const scope of salvageScopes) {
          try {
            const curRes = await db.collection(scope.collection).where(scope.query).limit(1).get();
            const curDoc = (curRes.data && curRes.data[0]) || null;
            if (curDoc && Number(curDoc.dataVersion || 0) < scope.nextRev) {
              await db.collection(scope.collection).doc(scope.docId)
                .update({ dataVersion: scope.nextRev, updatedAt: now });
            }
          } catch { /* 兜底失败不掩盖原始错误 */ }
        }
        throw pushErr;
      } finally {
        if (lockAcquiredAt) {
          console.log('[sync-lock] hold', JSON.stringify({
            locks: lockedContainers.length,
            holdMs: Date.now() - lockAcquiredAt
          }));
        }
        for (const c of lockedContainers) await releaseSyncLock(c, lockOwner);
      }

      // 墓碑过期清理（P2）：删除超过 180 天的墓碑，避免全量拉取无限膨胀。
      // 已移出同步锁外并概率触发（10%），不再延长持锁时间挡住其他推送；
      // 代价不变：离线超过 180 天的客户端可能错过删除并保留本地旧条目
      // （编辑后会因 baseRev>0 且服务端无条目报冲突，不再静默复活）。
      if (pushAppliedOk && lockedContainers.length > 0 && Math.random() < 0.1) {
        const tombstoneCutoff = new Date(Date.now() - 180 * 24 * 60 * 60 * 1000).toISOString();
        for (const containerId of lockedContainers) {
          await db.collection('store_items')
            .where({ storeId: containerId, deleted: true, updatedAt: db.command.lt(tombstoneCutoff) })
            .remove()
            .catch(() => {});
        }
      }
      return pushResponse || formatResponse(
        { ok: false, error: '服务器内部错误，请稍后重试' }, 500, httpMode);
    }

    // 10. 飞鹅云标签打印代理（拆分出独立 labelPrint 权限，店员/主管/店长/品牌主均可打印）
    if (action === 'feieProxy') {
      const permErr = requirePermission(auth, 'labelPrint', '权限不足：当前账号无打印标签权限');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }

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

      const usingOwnCreds = Boolean(String(input.user || '').trim() && String(input.ukey || '').trim());
      const user = String(input.user || process.env.FEIE_USER || '').trim();
      const ukey = String(input.ukey || process.env.FEIE_UKEY || '').trim();
      const sn = String(input.sn || process.env.FEIE_SN || '').trim();
      if (!user || !ukey || !sn) {
        return formatResponse({ ok: false, error: '缺少飞鹅 USER、UKEY 或打印机 SN' }, 400, httpMode);
      }
      // 使用云端环境凭据时，sn 必须是本店已绑定打印机（store_settings.printer.sn）
      // 或环境变量指定的默认打印机，防止店员往其他门店打印机打标签
      if (!usingOwnCreds) {
        const settingsRes = await db.collection('store_items')
          .where({ storeId: auth.store.storeId, entityType: 'store_settings', itemId: 'store_settings' })
          .limit(1)
          .get()
          .catch(() => ({ data: [] }));
        const settingsDoc = (settingsRes.data && settingsRes.data[0]) || null;
        const boundSn = settingsDoc && settingsDoc.data && settingsDoc.data.printer
          ? String(settingsDoc.data.printer.sn || '').trim()
          : '';
        const envSn = String(process.env.FEIE_SN || '').trim();
        if (sn !== boundSn && sn !== envSn) {
          return formatResponse({ ok: false, error: '该打印机未绑定当前门店，无法使用云端凭据打印' }, 403, httpMode);
        }
      }

      const stime = String(Math.floor(Date.now() / 1000));
      const sig = crypto.createHash('sha1').update(`${user}${ukey}${stime}`).digest('hex');
      const params = new URLSearchParams({ user, stime, sig, apiname, sn });

      if (apiname === 'Open_printLabelMsg') {
        const content = String(input.content || '').trim();
        if (!content) {
          return formatResponse({ ok: false, error: '打印内容不能为空' }, 400, httpMode);
        }
        if (Buffer.byteLength(content, 'utf8') > 100 * 1024) {
          return formatResponse({ ok: false, error: '打印内容超过 100KB 上限' }, 413, httpMode);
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

    // 11. 绑定飞鹅云标签打印机（独立 printerBind 权限，仅店长/总账号）
    if (action === 'bindPrinter') {
      const permErr = requirePermission(auth, 'printerBind', '权限不足：仅店长或总账号可绑定打印机');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }

      const sn = String(input.sn || '').trim();
      const key = String(input.key || '').trim();
      const remark = String(input.remark || auth.store.name || 'Tea Space').trim().slice(0, 40);
      const region = String(input.region || '').trim().toLowerCase() === 'intl' ? 'intl' : 'cn';
      if (!sn || !key) {
        return formatResponse({ ok: false, error: '请填写打印机编号（SN）和识别码（KEY）' }, 400, httpMode);
      }
      // sn/key/remark 以 # 拼接发送，禁止分隔符与换行注入多台打印机
      if (!/^[A-Za-z0-9_-]{1,64}$/.test(sn) || !/^[A-Za-z0-9_-]{1,64}$/.test(key) || /[#\r\n]/.test(remark)) {
        return formatResponse({ ok: false, error: '打印机编号、识别码或备注格式不正确' }, 400, httpMode);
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
          await writeAuditLog(auth, 'printer.bind', 'printer', sn, auth.store.storeId,
            { sn, region, alreadyBound: false });
          return formatResponse({ ok: true, region, sn, msg: '打印机绑定成功' }, 200, httpMode);
        }
        const errDetail = noList.join('；') || json.msg || '绑定未通过，请核对 SN 和 KEY 是否正确';
        if (/已添加|已经被添加|已存在|already/i.test(errDetail)) {
          await writeAuditLog(auth, 'printer.bind', 'printer', sn, auth.store.storeId,
            { sn, region, alreadyBound: true });
          return formatResponse({ ok: true, region, sn, alreadyBound: true, msg: '该打印机已在当前账号下绑定' }, 200, httpMode);
        }
        return formatResponse({ ok: false, error: errDetail, msg: errDetail, ret: json.ret }, 200, httpMode);
      }
      const errMsg = (json && json.msg) || `飞鹅返回错误码 ${json ? json.ret : feieResp.status}`;
      return formatResponse({ ok: false, error: errMsg, msg: errMsg, ret: json ? json.ret : feieResp.status }, 200, httpMode);
    }

    // 12. 品牌总账号新建门店
    if (action === 'createStore') {
      if (!isBrandOwnerAuth(auth)) {
        return formatResponse({ ok: false, error: '权限不足：仅品牌总账号可新建门店' }, 403, httpMode);
      }
      const name = String(input.name || input.storeName || '').trim();
      if (!name) {
        return formatResponse({ ok: false, error: '请填写门店名称' }, 400, httpMode);
      }
      const now = nowIso();
      const storeDoc = {
        storeId: randomId('st', 6),
        brandId: auth.brand.brandId,
        name,
        status: 'active',
        dataVersion: 0,
        createdAt: now,
        updatedAt: now
      };
      await db.collection('stores').add(storeDoc);
      await writeAuditLog(auth, 'store.create', 'store', storeDoc.storeId, storeDoc.storeId, { name });
      return formatResponse({ ok: true, store: sanitizeStore(storeDoc) }, 200, httpMode);
    }

    // 12b. 修改品牌名称（仅总账号）
    if (action === 'renameBrand') {
      if (!isBrandOwnerAuth(auth)) {
        return formatResponse({ ok: false, error: '权限不足：仅品牌总账号可修改品牌名称' }, 403, httpMode);
      }
      const name = String(input.name || input.brandName || '').trim().slice(0, 60);
      if (!name) {
        return formatResponse({ ok: false, error: '品牌名称不能为空' }, 400, httpMode);
      }
      const now = nowIso();
      const fromName = auth.brand.name || '';
      await db.collection('brands').doc(auth.brand._id).update({ name, updatedAt: now });
      await writeAuditLog(auth, 'brand.rename', 'brand', auth.brand.brandId, auth.store.storeId, { from: fromName, to: name });
      return formatResponse({
        ok: true,
        brand: sanitizeBrand({ ...auth.brand, name, updatedAt: now })
      }, 200, httpMode);
    }

    // 13. 修改门店名称（总账号任意店 / 店长本店，按目标门店算权限）
    if (action === 'updateStoreName') {
      const permErr = requirePermission(auth, 'storeManage', '权限不足：仅店长或总账号可修改门店名称');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const targetStoreId = String(input.storeId || auth.store.storeId).trim();
      const targetStore = auth.accessibleStores.find((s) => s.storeId === targetStoreId);
      if (!targetStore) {
        return formatResponse({ ok: false, error: '无权修改该门店或门店不存在' }, 403, httpMode);
      }
      if (!isBrandOwnerAuth(auth) && targetStoreId !== auth.store.storeId) {
        const targetMem = (auth.memberships || []).find(
          (m) => m.scopeType === 'store' && m.scopeId === targetStoreId && m.active !== false
        );
        const targetPerms = targetMem
          ? computeEffectivePermissions(targetMem.role, targetMem.permissions)
          : [];
        if (!targetPerms.includes('storeManage')) {
          return formatResponse({ ok: false, error: '权限不足：无权修改该门店名称' }, 403, httpMode);
        }
      }
      const name = String(input.name || input.storeName || '').trim().slice(0, 60);
      if (!name) {
        return formatResponse({ ok: false, error: '门店名称不能为空' }, 400, httpMode);
      }
      const now = nowIso();
      const fromName = targetStore.name || '';
      await db.collection('stores').doc(targetStore._id).update({ name, updatedAt: now });
      await writeAuditLog(auth, 'store.rename', 'store', targetStoreId, targetStoreId, { from: fromName, to: name });
      return formatResponse({
        ok: true,
        store: sanitizeStore({ ...targetStore, name, updatedAt: now })
      }, 200, httpMode);
    }

    // 14. 停用 / 启用门店（与软删除区分；停用后成员不可进，多店自动落其他可用店）
    if (action === 'updateStoreStatus') {
      if (!isBrandOwnerAuth(auth)) {
        return formatResponse({ ok: false, error: '权限不足：仅品牌总账号可停用/启用门店' }, 403, httpMode);
      }
      const targetStoreId = String(input.storeId || '').trim();
      const nextStatus = String(input.status || '').trim();
      if (!targetStoreId || !VALID_STORE_STATUSES.has(nextStatus)) {
        return formatResponse({ ok: false, error: '参数错误：status 仅支持 active 或 archived' }, 400, httpMode);
      }
      const targetStore = auth.accessibleStores.find((s) => s.storeId === targetStoreId);
      if (!targetStore) {
        return formatResponse({ ok: false, error: '未找到该门店（已删除门店请先恢复）' }, 404, httpMode);
      }
      if (nextStatus === 'archived' && targetStore.status !== 'archived') {
        const usableCount = auth.accessibleStores.filter((s) => isStoreUsable(s)).length;
        if (usableCount <= 1) {
          return formatResponse({ ok: false, error: '不能停用品牌下最后一家可用门店' }, 400, httpMode);
        }
      }
      const now = nowIso();
      await db.collection('stores').doc(targetStore._id).update({ status: nextStatus, updatedAt: now });
      await writeAuditLog(auth, nextStatus === 'archived' ? 'store.disable' : 'store.enable',
        'store', targetStoreId, targetStoreId, { name: targetStore.name, status: nextStatus });
      return formatResponse({
        ok: true,
        store: sanitizeStore({ ...targetStore, status: nextStatus, updatedAt: now })
      }, 200, httpMode);
    }

    // 14b. 软删除门店（仅总账号 + 输店名确认；数据归档保留，成员关系停用，30 天内可恢复）
    if (action === 'deleteStore') {
      if (!isBrandOwnerAuth(auth)) {
        return formatResponse({ ok: false, error: '权限不足：仅品牌总账号可删除门店' }, 403, httpMode);
      }
      const targetStoreId = String(input.storeId || '').trim();
      const confirmName = String(input.confirmName || '').trim();
      const allStores = await getBrandStores(auth.brand.brandId);
      const targetStore = allStores.find((s) => s.storeId === targetStoreId);
      if (!targetStore) {
        return formatResponse({ ok: false, error: '未找到该门店' }, 404, httpMode);
      }
      if (isStoreDeleted(targetStore)) {
        return formatResponse({ ok: false, error: '该门店已删除，可在已删除列表中恢复' }, 400, httpMode);
      }
      if (!confirmName || confirmName !== String(targetStore.name || '').trim()) {
        return formatResponse({ ok: false, error: '请输入完整的门店名称以确认删除' }, 400, httpMode);
      }
      const undeleted = allStores.filter((s) => !isStoreDeleted(s));
      if (undeleted.length <= 1) {
        return formatResponse({ ok: false, error: '不能删除品牌下最后一家未删除门店' }, 400, httpMode);
      }
      if (isStoreUsable(targetStore) && undeleted.filter((s) => isStoreUsable(s)).length <= 1) {
        return formatResponse({ ok: false, error: '不能删除品牌下最后一家可用门店，请先启用或新建其他门店' }, 400, httpMode);
      }
      const now = nowIso();
      await db.collection('stores').doc(targetStore._id).update({
        deletedAt: now,
        deletedBy: auth.user.userId,
        deletedFromStatus: targetStore.status === 'archived' ? 'archived' : 'active',
        updatedAt: now
      });
      // 成员关系停用并打标，恢复时只重新启用这批（原已停用的不误恢复）
      const memRes = await db.collection('memberships')
        .where({ scopeType: 'store', scopeId: targetStoreId })
        .limit(500)
        .get();
      let suspendedCount = 0;
      for (const m of (memRes.data || [])) {
        if (m.active !== false && m._id) {
          await db.collection('memberships').doc(m._id).update({
            active: false, suspendedByStoreDeletion: true, updatedAt: now
          }).catch(() => {});
          suspendedCount += 1;
        }
      }
      await writeAuditLog(auth, 'store.delete', 'store', targetStoreId, targetStoreId,
        { name: targetStore.name, suspendedMembers: suspendedCount });
      return formatResponse({
        ok: true,
        store: sanitizeStore({ ...targetStore, deletedAt: now, updatedAt: now }),
        restoreDeadline: new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString()
      }, 200, httpMode);
    }

    // 14c. 恢复已删除门店（30 天内，仅总账号）
    if (action === 'restoreStore') {
      if (!isBrandOwnerAuth(auth)) {
        return formatResponse({ ok: false, error: '权限不足：仅品牌总账号可恢复门店' }, 403, httpMode);
      }
      const targetStoreId = String(input.storeId || '').trim();
      const allStores = await getBrandStores(auth.brand.brandId);
      const targetStore = allStores.find((s) => s.storeId === targetStoreId);
      if (!targetStore || !isStoreDeleted(targetStore)) {
        return formatResponse({ ok: false, error: '未找到已删除的该门店' }, 404, httpMode);
      }
      const deletedMs = Date.parse(targetStore.deletedAt);
      if (Number.isFinite(deletedMs) && Date.now() - deletedMs > 30 * 24 * 60 * 60 * 1000) {
        return formatResponse({ ok: false, error: '该门店删除已超过 30 天，不能恢复' }, 400, httpMode);
      }
      const now = nowIso();
      const restoredStatus = targetStore.deletedFromStatus === 'archived' ? 'archived' : 'active';
      await db.collection('stores').doc(targetStore._id).update({
        deletedAt: '', deletedBy: '', deletedFromStatus: '', status: restoredStatus, updatedAt: now
      });
      const memRes = await db.collection('memberships')
        .where({ scopeType: 'store', scopeId: targetStoreId })
        .limit(500)
        .get();
      let restoredCount = 0;
      for (const m of (memRes.data || [])) {
        if (m.suspendedByStoreDeletion && m._id) {
          await db.collection('memberships').doc(m._id).update({
            active: true, suspendedByStoreDeletion: false, updatedAt: now
          }).catch(() => {});
          restoredCount += 1;
        }
      }
      await writeAuditLog(auth, 'store.restore', 'store', targetStoreId, targetStoreId,
        { name: targetStore.name, restoredMembers: restoredCount });
      return formatResponse({
        ok: true,
        store: sanitizeStore({ ...targetStore, deletedAt: '', status: restoredStatus, updatedAt: now })
      }, 200, httpMode);
    }

    // 14d. 已删除门店列表（仅总账号）
    if (action === 'listDeletedStores') {
      if (!isBrandOwnerAuth(auth)) {
        return formatResponse({ ok: false, error: '权限不足：仅品牌总账号可查看已删除门店' }, 403, httpMode);
      }
      const allStores = await getBrandStores(auth.brand.brandId);
      const deleted = allStores.filter((s) => isStoreDeleted(s)).map((s) => ({
        ...sanitizeStore(s),
        restoreDeadline: Number.isFinite(Date.parse(s.deletedAt))
          ? new Date(Date.parse(s.deletedAt) + 30 * 24 * 60 * 60 * 1000).toISOString()
          : ''
      }));
      return formatResponse({ ok: true, stores: deleted }, 200, httpMode);
    }

    // 14e. 审计日志（仅总账号，分页）
    if (action === 'listAuditLogs') {
      if (!isBrandOwnerAuth(auth)) {
        return formatResponse({ ok: false, error: '权限不足：仅品牌总账号可查看审计日志' }, 403, httpMode);
      }
      const limitRaw = Number(input.limit || input.pageSize || 50);
      const limit = Number.isFinite(limitRaw) ? Math.max(1, Math.min(100, Math.floor(limitRaw))) : 50;
      const offsetRaw = Number(input.offset !== undefined ? input.offset
        : (Number(input.page || 1) - 1) * limit);
      const offset = Number.isFinite(offsetRaw) && offsetRaw > 0 ? Math.floor(offsetRaw) : 0;
      try {
        const res = await db.collection('audit_logs')
          .where({ brandId: auth.brand.brandId })
          .orderBy('createdAt', 'desc')
          .skip(offset)
          .limit(limit + 1)
          .get();
        const rows = res.data || [];
        const hasMore = rows.length > limit;
        const logs = (hasMore ? rows.slice(0, limit) : rows).map((d) => ({
          id: d._id || '',
          brandId: d.brandId || '',
          actorId: d.actorId || '',
          actorName: d.actorName || '',
          action: d.action || '',
          targetType: d.targetType || '',
          targetId: d.targetId || '',
          storeId: d.storeId || '',
          detail: d.detail || {},
          createdAt: d.createdAt || ''
        }));
        return formatResponse({ ok: true, logs, hasMore, offset, limit }, 200, httpMode);
      } catch (err) {
        console.error('[teaspace-api] audit log list failed (fail-open, 请确认 audit_logs 集合与索引已创建):',
          err && err.message ? err.message : err);
        return formatResponse({ ok: true, logs: [], hasMore: false, offset, limit, auditUnavailable: true }, 200, httpMode);
      }
    }

    // 15. 成员列表：带 storeId 只返回该店成员 + 总账号行；不带（旧客户端）全品牌并带 storeName
    if (action === 'listMembers' || action === 'listBrandMembers') {
      const permErr = requirePermission(auth, 'memberManage', '权限不足：仅店长或总账号可查看成员列表');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const inputStoreId = String(input.storeId || '').trim();
      let filterStoreId = '';
      if (isBrandOwnerAuth(auth)) {
        filterStoreId = inputStoreId;
      } else if (inputStoreId && inputStoreId !== auth.store.storeId) {
        return formatResponse({ ok: false, error: '权限不足：单店店长只能查看本店成员' }, 403, httpMode);
      } else {
        filterStoreId = auth.store.storeId;
      }
      if (filterStoreId && !auth.accessibleStores.some((s) => s.storeId === filterStoreId)) {
        return formatResponse({ ok: false, error: '目标门店不存在、已删除或无权查看' }, 404, httpMode);
      }

      const scopeIds = filterStoreId
        ? [filterStoreId]
        : auth.accessibleStores.map((s) => s.storeId);
      const memEntries = [];
      // 总账号行常驻：按店查看时也带上，标注全品牌
      const brMemRes = await db.collection('memberships')
        .where({ scopeType: 'brand', scopeId: auth.brand.brandId })
        .limit(50)
        .get();
      memEntries.push(...(brMemRes.data || []));
      for (const sid of scopeIds) {
        const stMemRes = await db.collection('memberships')
          .where({ scopeType: 'store', scopeId: sid })
          .limit(200)
          .get();
        memEntries.push(...(stMemRes.data || []));
      }

      const userCache = new Map();
      const members = [];
      const seenKeys = new Set();
      for (const m of memEntries) {
        const key = `${m.userId}:${m.scopeType}:${m.scopeId}`;
        if (seenKeys.has(key)) continue;
        seenKeys.add(key);
        let u = userCache.get(m.userId);
        if (u === undefined) {
          const uRes = await db.collection('users').where({ userId: m.userId }).limit(1).get();
          u = (uRes.data && uRes.data[0]) || null;
          userCache.set(m.userId, u);
        }
        if (!u) continue;
        const storeObj = m.scopeType === 'store'
          ? auth.accessibleStores.find((s) => s.storeId === m.scopeId)
          : null;
        members.push(memberRow(u, m, auth.brand.brandId, storeObj,
          filterStoreId || auth.store.storeId, auth.brand.name));
      }
      members.sort((a, b) => (b.isBrandOwner ? 1 : 0) - (a.isBrandOwner ? 1 : 0));
      const filterStore = filterStoreId
        ? auth.accessibleStores.find((s) => s.storeId === filterStoreId)
        : null;
      return formatResponse({
        ok: true,
        storeId: filterStoreId || '',
        storeName: filterStore ? filterStore.name : '',
        members
      }, 200, httpMode);
    }

    // 16. 创建成员账号（新客户端必带 storeId；缺省宽限用会话店并标记 deprecated）
    if (action === 'createMember') {
      const permErr = requirePermission(auth, 'memberManage', '权限不足：仅店长或总账号可创建成员');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const username = normalizeUsername(input.username);
      const password = String(input.password || '');
      const displayName = String(input.displayName || '').trim() || username;
      const role = STORE_ROLES.has(input.role) ? input.role : 'staff';
      const inputStoreId = String(input.storeId || '').trim();
      const deprecated = !inputStoreId;
      const targetStoreId = inputStoreId || auth.store.storeId;

      if (!isBrandOwnerAuth(auth) && targetStoreId !== auth.store.storeId) {
        return formatResponse({ ok: false, error: '权限不足：单店店长只能为本店创建成员' }, 403, httpMode);
      }
      if (!isBrandOwnerAuth(auth) && role === 'owner') {
        return formatResponse({ ok: false, error: '权限不足：单店店长不能创建新的店长账号' }, 403, httpMode);
      }
      const targetStore = auth.accessibleStores.find((s) => s.storeId === targetStoreId);
      if (!targetStore) {
        return formatResponse({ ok: false, error: '目标门店不存在或无权操作' }, 403, httpMode);
      }
      if (!isStoreUsable(targetStore)) {
        return formatResponse({ ok: false, error: '目标门店已停用，不能新增成员' }, 400, httpMode);
      }
      if (!isValidUsername(username)) {
        return formatResponse({ ok: false, error: '账号需为 3-40 位字母、数字或 . _ @ -' }, 400, httpMode);
      }
      if (password.length < MIN_PASSWORD_LENGTH) {
        return formatResponse({ ok: false, error: '初始密码长度至少 8 位' }, 400, httpMode);
      }
      const permCheck = validatePermissionOverridesForActor(auth, input.permissions, 'store');
      if (permCheck.error) {
        return formatResponse({ ok: false, error: permCheck.error }, permCheck.statusCode || 403, httpMode);
      }
      const existRes = await db.collection('users').where({ username }).limit(1).get();
      if (existRes.data && existRes.data.length > 0) {
        return formatResponse({
          ok: false, code: 'USER_EXISTS',
          error: '该账号已存在；如需加入本店请用「已有账号加店」'
        }, 409, httpMode);
      }

      const now = nowIso();
      const userId = randomId('u', 6);
      const { salt, hash } = hashPassword(password);
      const userDoc = {
        userId,
        brandId: auth.brand.brandId,
        storeId: targetStoreId,
        lastStoreId: targetStoreId,
        username,
        displayName,
        role,
        passwordSalt: salt,
        passwordHash: hash,
        active: true,
        createdAt: now,
        updatedAt: now
      };
      const membershipDoc = {
        userId,
        scopeType: 'store',
        scopeId: targetStoreId,
        role,
        permissions: permCheck.clean,
        active: true,
        createdAt: now,
        updatedAt: now
      };
      let userAddRes = null;
      try {
        userAddRes = await db.collection('users').add(userDoc);
        await db.collection('memberships').add(membershipDoc);
      } catch (err) {
        if (userAddRes && userAddRes.id) await db.collection('users').doc(userAddRes.id).remove().catch(() => {});
        if (isDuplicateKeyError(err)) {
          return formatResponse({ ok: false, code: 'USER_EXISTS', error: '该账号已存在，请换一个账号名' }, 409, httpMode);
        }
        throw err;
      }
      await writeAuditLog(auth, 'member.create', 'user', userId, targetStoreId,
        { username, displayName, role, storeName: targetStore.name });
      return formatResponse({
        ok: true,
        deprecated,
        member: memberRow(userDoc, membershipDoc, auth.brand.brandId, targetStore, targetStoreId, auth.brand.name)
      }, 200, httpMode);
    }

    // 16b. 已有账号加入另一家店
    if (action === 'addMembership') {
      const permErr = requirePermission(auth, 'memberManage', '权限不足：仅店长或总账号可添加成员');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const targetStoreId = String(input.storeId || '').trim();
      if (!targetStoreId) {
        return formatResponse({ ok: false, code: 'STORE_REQUIRED', error: '缺少 storeId：加店必须指定门店' }, 400, httpMode);
      }
      const role = STORE_ROLES.has(input.role) ? input.role : 'staff';
      if (!isBrandOwnerAuth(auth) && targetStoreId !== auth.store.storeId) {
        return formatResponse({ ok: false, error: '权限不足：单店店长只能把成员加到本店' }, 403, httpMode);
      }
      if (!isBrandOwnerAuth(auth) && role === 'owner') {
        return formatResponse({ ok: false, error: '权限不足：单店店长不能把成员设为店长' }, 403, httpMode);
      }
      const targetStore = auth.accessibleStores.find((s) => s.storeId === targetStoreId);
      if (!targetStore) {
        return formatResponse({ ok: false, error: '目标门店不存在或无权操作' }, 403, httpMode);
      }
      if (!isStoreUsable(targetStore)) {
        return formatResponse({ ok: false, error: '目标门店已停用，不能添加成员' }, 400, httpMode);
      }
      const username = normalizeUsername(input.username);
      const targetUserId = String(input.userId || input.targetUserId || '').trim();
      let targetUser = null;
      if (targetUserId) {
        const r = await db.collection('users').where({ userId: targetUserId }).limit(1).get();
        targetUser = (r.data && r.data[0]) || null;
      } else if (username) {
        const r = await db.collection('users').where({ username }).limit(1).get();
        targetUser = (r.data && r.data[0]) || null;
      }
      if (!targetUser) {
        return formatResponse({ ok: false, error: '未找到该账号，请确认账号名或先新增成员' }, 404, httpMode);
      }
      if (targetUser.active === false) {
        return formatResponse({ ok: false, error: '该账号已被全局停用，请先启用账号再加店' }, 400, httpMode);
      }
      const permCheck = validatePermissionOverridesForActor(auth, input.permissions, 'store');
      if (permCheck.error) {
        return formatResponse({ ok: false, error: permCheck.error }, permCheck.statusCode || 403, httpMode);
      }
      const memRes = await db.collection('memberships').where({ userId: targetUser.userId }).limit(50).get();
      const allMems = memRes.data || [];
      if (allMems.some((m) => m.scopeType === 'brand' && m.scopeId === auth.brand.brandId && m.role === 'brand_owner')) {
        return formatResponse({ ok: false, error: '品牌总账号已可管理全部门店，无需加店' }, 400, httpMode);
      }
      const brandStoreIds = new Set((await getBrandStores(auth.brand.brandId)).map((s) => s.storeId));
      const inThisBrand = allMems.some((m) => (m.scopeType === 'brand' && m.scopeId === auth.brand.brandId)
        || (m.scopeType === 'store' && brandStoreIds.has(m.scopeId)));
      const hasOutside = allMems.some((m) => (m.scopeType === 'brand' && m.scopeId !== auth.brand.brandId)
        || (m.scopeType === 'store' && !brandStoreIds.has(m.scopeId)));
      if (!inThisBrand && hasOutside && !isBrandOwnerAuth(auth)) {
        return formatResponse({ ok: false, error: '该账号属于其他品牌，跨品牌加店请联系品牌总账号' }, 403, httpMode);
      }
      const now = nowIso();
      const existing = allMems.find((m) => m.scopeType === 'store' && m.scopeId === targetStoreId);
      let membershipDoc;
      if (existing && existing.active !== false) {
        return formatResponse({ ok: false, code: 'ALREADY_MEMBER', error: '该成员已在本店' }, 409, httpMode);
      }
      if (existing) {
        membershipDoc = { ...existing, role, permissions: permCheck.clean, active: true, suspendedByStoreDeletion: false, updatedAt: now };
        await db.collection('memberships').doc(existing._id).update({
          role, permissions: permCheck.clean, active: true, suspendedByStoreDeletion: false, updatedAt: now
        });
      } else {
        membershipDoc = {
          userId: targetUser.userId,
          scopeType: 'store',
          scopeId: targetStoreId,
          role,
          permissions: permCheck.clean,
          active: true,
          createdAt: now,
          updatedAt: now
        };
        await db.collection('memberships').add(membershipDoc);
      }
      if (targetUser.userId !== auth.user.userId) await revokeUserSessions(targetUser.userId);
      await writeAuditLog(auth, 'member.addToStore', 'user', targetUser.userId, targetStoreId,
        { username: targetUser.username, role, storeName: targetStore.name, reactivated: Boolean(existing) });
      return formatResponse({
        ok: true,
        member: memberRow(targetUser, membershipDoc, auth.brand.brandId, targetStore, targetStoreId, auth.brand.name)
      }, 200, httpMode);
    }

    // 16c. 移出本店（只断该店关系，不停用账号）
    if (action === 'removeMemberFromStore') {
      const permErr = requirePermission(auth, 'memberManage', '权限不足：仅店长或总账号可移出成员');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const targetUserId = String(input.userId || input.targetUserId || '').trim();
      const targetStoreId = String(input.storeId || '').trim();
      if (!targetUserId || !targetStoreId) {
        return formatResponse({ ok: false, code: 'STORE_REQUIRED', error: '缺少 userId 或 storeId' }, 400, httpMode);
      }
      if (targetUserId === auth.user.userId) {
        return formatResponse({ ok: false, error: '不能把自己移出门店' }, 400, httpMode);
      }
      if (!isBrandOwnerAuth(auth) && targetStoreId !== auth.store.storeId) {
        return formatResponse({ ok: false, error: '权限不足：单店店长只能移出本店成员' }, 403, httpMode);
      }
      // 跨品牌越权拦截：总账号也只能操作本品牌可访问门店（accessibleStores
      // 为本品牌未删除门店），他品牌/已删除门店一律 404，不泄露存在性。
      const targetStore = auth.accessibleStores.find((s) => s.storeId === targetStoreId);
      if (isBrandOwnerAuth(auth) && !targetStore) {
        return formatResponse({ ok: false, error: '未找到该门店' }, 404, httpMode);
      }
      const memRes = await db.collection('memberships').where({ userId: targetUserId }).limit(50).get();
      const allMems = memRes.data || [];
      if (allMems.some((m) => m.scopeType === 'brand' && m.scopeId === auth.brand.brandId && m.role === 'brand_owner')) {
        return formatResponse({ ok: false, error: '不能移出品牌总账号' }, 400, httpMode);
      }
      const targetMem = allMems.find((m) => m.scopeType === 'store' && m.scopeId === targetStoreId);
      if (!targetMem) {
        return formatResponse({ ok: false, error: '该成员不在此门店' }, 404, httpMode);
      }
      if (!isBrandOwnerAuth(auth) && targetMem.role === 'owner') {
        return formatResponse({ ok: false, error: '权限不足：单店店长不能移出同级店长，请联系品牌总账号' }, 403, httpMode);
      }
      await db.collection('memberships').doc(targetMem._id).remove();
      await revokeUserSessions(targetUserId);
      const removeAuditOk = await writeAuditLog(auth, 'member.removeFromStore', 'user', targetUserId, targetStoreId,
        { role: targetMem.role, storeName: targetStore ? targetStore.name : '' });
      return formatResponse({ ok: true, userId: targetUserId, storeId: targetStoreId,
        ...auditWarningFor('member.removeFromStore', removeAuditOk) }, 200, httpMode);
    }

    // 16d. 调店（从一家店调到另一家店）
    if (action === 'transferMemberStore') {
      const permErr = requirePermission(auth, 'memberManage', '权限不足：仅店长或总账号可调店');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const targetUserId = String(input.userId || input.targetUserId || '').trim();
      const fromStoreId = String(input.fromStoreId || '').trim();
      const toStoreId = String(input.toStoreId || '').trim();
      if (!targetUserId || !fromStoreId || !toStoreId) {
        return formatResponse({ ok: false, code: 'STORE_REQUIRED', error: '缺少 userId / fromStoreId / toStoreId' }, 400, httpMode);
      }
      if (fromStoreId === toStoreId) {
        return formatResponse({ ok: false, error: '调出与调入门店不能相同' }, 400, httpMode);
      }
      if (targetUserId === auth.user.userId) {
        return formatResponse({ ok: false, error: '不能把自己调店' }, 400, httpMode);
      }
      if (!isBrandOwnerAuth(auth)) {
        const ownsBoth = [fromStoreId, toStoreId].every((sid) => (auth.memberships || []).some(
          (m) => m.scopeType === 'store' && m.scopeId === sid && m.role === 'owner' && m.active !== false
        ));
        if (!ownsBoth) {
          return formatResponse({ ok: false, error: '权限不足：跨店调动请联系品牌总账号' }, 403, httpMode);
        }
      }
      // 跨品牌越权拦截：调出/调入两店必须同品牌且等于当前品牌。fromStore
      // 可能不在 accessibleStores（已删除店），故回库核对两店 brandId。
      const transferStoreRes = await db.collection('stores')
        .where({ storeId: db.command.in([fromStoreId, toStoreId]) })
        .limit(2)
        .get();
      const transferStores = transferStoreRes.data || [];
      const fromStoreDoc = transferStores.find((st) => st.storeId === fromStoreId);
      const toStoreDoc = transferStores.find((st) => st.storeId === toStoreId);
      if (!fromStoreDoc || !toStoreDoc
        || fromStoreDoc.brandId !== toStoreDoc.brandId
        || toStoreDoc.brandId !== auth.brand.brandId) {
        return formatResponse({ ok: false, error: '调出或调入门店不存在或不属于当前品牌' }, 404, httpMode);
      }
      const toStore = auth.accessibleStores.find((s) => s.storeId === toStoreId);
      if (!toStore || !isStoreUsable(toStore)) {
        return formatResponse({ ok: false, error: '调入门店不存在、已停用或无权操作' }, 400, httpMode);
      }
      const memRes = await db.collection('memberships').where({ userId: targetUserId }).limit(50).get();
      const allMems = memRes.data || [];
      if (allMems.some((m) => m.scopeType === 'brand' && m.scopeId === auth.brand.brandId && m.role === 'brand_owner')) {
        return formatResponse({ ok: false, error: '品牌总账号无需调店' }, 400, httpMode);
      }
      const fromMem = allMems.find((m) => m.scopeType === 'store' && m.scopeId === fromStoreId);
      if (!fromMem) {
        return formatResponse({ ok: false, error: '该成员不在调出门店' }, 404, httpMode);
      }
      const role = STORE_ROLES.has(input.role) ? input.role : fromMem.role;
      if (!isBrandOwnerAuth(auth) && (role === 'owner' || fromMem.role === 'owner')) {
        return formatResponse({ ok: false, error: '权限不足：店长调动请联系品牌总账号' }, 403, httpMode);
      }
      const permissions = input.permissions !== undefined
        ? validatePermissionOverridesForActor(auth, input.permissions, 'store')
        : { ok: true, clean: sanitizePermissionOverrides(fromMem.permissions) };
      if (permissions.error) {
        return formatResponse({ ok: false, error: permissions.error }, permissions.statusCode || 403, httpMode);
      }
      const now = nowIso();
      const existingTo = allMems.find((m) => m.scopeType === 'store' && m.scopeId === toStoreId);
      if (existingTo && existingTo.active !== false) {
        return formatResponse({ ok: false, code: 'ALREADY_MEMBER', error: '该成员已在调入门店，请改用「移出本店」' }, 409, httpMode);
      }
      let toMem;
      if (existingTo) {
        toMem = { ...existingTo, role, permissions: permissions.clean, active: true, suspendedByStoreDeletion: false, updatedAt: now };
        await db.collection('memberships').doc(existingTo._id).update({
          role, permissions: permissions.clean, active: true, suspendedByStoreDeletion: false, updatedAt: now
        });
      } else {
        toMem = {
          userId: targetUserId,
          scopeType: 'store',
          scopeId: toStoreId,
          role,
          permissions: permissions.clean,
          active: true,
          createdAt: now,
          updatedAt: now
        };
        await db.collection('memberships').add(toMem);
      }
      await db.collection('memberships').doc(fromMem._id).remove();
      const uRes = await db.collection('users').where({ userId: targetUserId }).limit(1).get();
      const targetUser = (uRes.data && uRes.data[0]) || null;
      if (targetUser && (targetUser.lastStoreId === fromStoreId || targetUser.storeId === fromStoreId)) {
        await rememberLastStore(targetUser, toStoreId);
      }
      await revokeUserSessions(targetUserId);
      const fromStore = auth.accessibleStores.find((s) => s.storeId === fromStoreId) || fromStoreDoc;
      const transferAuditOk = await writeAuditLog(auth, 'member.transferStore', 'user', targetUserId, toStoreId, {
        fromStoreId, toStoreId, role,
        fromStoreName: fromStore ? fromStore.name : '',
        toStoreName: toStore.name
      });
      return formatResponse({
        ok: true,
        member: targetUser
          ? memberRow(targetUser, toMem, auth.brand.brandId, toStore, toStoreId, auth.brand.name)
          : { userId: targetUserId, storeId: toStoreId, role },
        ...auditWarningFor('member.transferStore', transferAuditOk)
      }, 200, httpMode);
    }

    // 16e. 全局停用 / 启用账号（与按店停用分开）
    if (action === 'disableAccount') {
      const permErr = requirePermission(auth, 'memberManage', '权限不足：仅店长或总账号可停用账号');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const targetUserId = String(input.userId || input.targetUserId || '').trim();
      if (!targetUserId || input.active === undefined) {
        return formatResponse({ ok: false, error: '缺少 userId 或 active' }, 400, httpMode);
      }
      const nextActive = Boolean(input.active);
      if (targetUserId === auth.user.userId && !nextActive) {
        return formatResponse({ ok: false, error: '不能停用自己的账号' }, 400, httpMode);
      }
      const uRes = await db.collection('users').where({ userId: targetUserId }).limit(1).get();
      const targetUser = (uRes.data && uRes.data[0]) || null;
      if (!targetUser) {
        return formatResponse({ ok: false, error: '未找到该账号' }, 404, httpMode);
      }
      const memRes = await db.collection('memberships').where({ userId: targetUserId }).limit(50).get();
      const allMems = memRes.data || [];
      if (allMems.some((m) => m.scopeType === 'brand' && m.scopeId === auth.brand.brandId && m.role === 'brand_owner')) {
        return formatResponse({ ok: false, error: '不能停用品牌总账号，请先转让总账号' }, 400, httpMode);
      }
      const brandStoreIds = new Set((await getBrandStores(auth.brand.brandId)).map((s) => s.storeId));
      const inThisBrand = allMems.some((m) => m.scopeType === 'store' && brandStoreIds.has(m.scopeId));
      if (!inThisBrand) {
        return formatResponse({ ok: false, error: '该账号不属于当前品牌' }, 403, httpMode);
      }
      const hasOutside = allMems.some((m) => (m.scopeType === 'brand' && m.scopeId !== auth.brand.brandId)
        || (m.scopeType === 'store' && !brandStoreIds.has(m.scopeId)));
      // 跨品牌越权拦截：目标在本品牌外还有 membership 时，总账号不得全局
      // 停用（会连带停掉他品牌账号），须按店停用本店成员资格。
      if (isBrandOwnerAuth(auth) && !nextActive && hasOutside) {
        return formatResponse({
          ok: false,
          code: 'OUTSIDE_MEMBERSHIP',
          error: '该账号在本品牌外还有成员关系，不能全局停用，请在成员管理中按店停用其本店资格'
        }, 403, httpMode);
      }
      if (!isBrandOwnerAuth(auth)) {
        const inOtherStore = allMems.some((m) => m.scopeType === 'store'
          && m.scopeId !== auth.store.storeId && brandStoreIds.has(m.scopeId));
        const peerOwner = allMems.some((m) => m.scopeType === 'store'
          && m.scopeId === auth.store.storeId && m.role === 'owner');
        if (hasOutside || inOtherStore || peerOwner) {
          return formatResponse({ ok: false, error: '权限不足：该账号涉及其他门店/品牌或为同级店长，停用账号请联系品牌总账号' }, 403, httpMode);
        }
      }
      await db.collection('users').doc(targetUser._id).update({ active: nextActive, updatedAt: nowIso() });
      if (!nextActive) await revokeUserSessions(targetUserId);
      const auditOk = await writeAuditLog(auth, nextActive ? 'member.enableAccount' : 'member.disableAccount',
        'user', targetUserId, auth.store.storeId, { username: targetUser.username });
      return formatResponse({
        ok: true,
        user: sanitizeUser({ ...targetUser, active: nextActive }, { brandId: auth.brand.brandId }),
        // 高危操作审计失败不回滚已完成业务，但必须显式警告
        ...(auditOk ? {} : { auditWarning: '审计日志写入失败，账号状态已变更，请联系管理员核查 audit_logs' })
      }, 200, httpMode);
    }

    // 17. 更新成员（改角色/权限/按店停用/改密；必带 targetUserId+storeId）
    if (action === 'updateMember' || action === 'updateMembership') {
      const permErr = requirePermission(auth, 'memberManage', '权限不足：仅店长或总账号可管理成员');
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const targetUserId = String(input.targetUserId || input.userId || '').trim();
      if (!targetUserId) {
        return formatResponse({ ok: false, error: '缺少 userId' }, 400, httpMode);
      }
      const targetUserRes = await db.collection('users').where({ userId: targetUserId }).limit(1).get();
      const targetUser = (targetUserRes.data && targetUserRes.data[0]) || null;
      if (!targetUser) {
        return formatResponse({ ok: false, error: '未找到该成员' }, 404, httpMode);
      }
      const memRes = await db.collection('memberships').where({ userId: targetUserId }).limit(50).get();
      const allTargetMems = memRes.data || [];
      const brandStoreIds = new Set((await getBrandStores(auth.brand.brandId)).map((s) => s.storeId));
      const brandMem = allTargetMems.find((m) => m.scopeType === 'brand' && m.scopeId === auth.brand.brandId);
      const brandStoreMems = allTargetMems.filter((m) => m.scopeType === 'store' && brandStoreIds.has(m.scopeId));
      const inputStoreId = String(input.storeId || '').trim();
      const deprecated = !inputStoreId;
      let targetMem = null;
      if (inputStoreId) {
        targetMem = brandStoreMems.find((m) => m.scopeId === inputStoreId) || null;
        // 总账号行带当前店 storeId 时允许改名/改密，角色/权限/停用在下方拦截
        if (!targetMem && brandMem) targetMem = brandMem;
        if (!targetMem) {
          return formatResponse({ ok: false, error: '该成员不在指定门店' }, 404, httpMode);
        }
      } else {
        const candidates = [...(brandMem ? [brandMem] : []), ...brandStoreMems];
        if (candidates.length === 0) {
          return formatResponse({ ok: false, error: '该成员不属于当前品牌/门店' }, 404, httpMode);
        }
        if (candidates.length > 1) {
          return formatResponse({
            ok: false, code: 'STORE_REQUIRED',
            error: '该成员属于多家门店，修改必须指定 storeId'
          }, 400, httpMode);
        }
        targetMem = candidates[0];
      }
      if (!isBrandOwnerAuth(auth) && (targetMem.scopeType === 'brand' || targetMem.scopeId !== auth.store.storeId)) {
        return formatResponse({ ok: false, error: '权限不足：无权修改跨门店或总账号成员' }, 403, httpMode);
      }
      if (!isBrandOwnerAuth(auth) && targetMem.role === 'owner' && targetUserId !== auth.user.userId) {
        return formatResponse({ ok: false, error: '权限不足：单店店长不能修改同级店长，请联系品牌总账号' }, 403, httpMode);
      }
      const isSelf = targetUserId === auth.user.userId;
      const hasOutsideMembership = allTargetMems.some((m) => (
        (m.scopeType === 'brand' && m.scopeId !== auth.brand.brandId)
        || (m.scopeType === 'store' && !brandStoreIds.has(m.scopeId))
      ));
      const wantsPassword = input.password !== undefined && String(input.password) !== '';
      if (hasOutsideMembership && wantsPassword && !isSelf) {
        return formatResponse({ ok: false, error: '该成员在其他品牌也有账号，不能在此重置密码，请由本人或对应品牌管理员处理' }, 403, httpMode);
      }
      if (!isBrandOwnerAuth(auth) && wantsPassword && !isSelf
        && brandStoreMems.some((m) => m.scopeId !== auth.store.storeId)) {
        return formatResponse({ ok: false, error: '该成员同时属于本品牌其他门店，重置密码请联系品牌总账号' }, 403, httpMode);
      }

      const userPatch = { updatedAt: nowIso() };
      const memPatch = { updatedAt: nowIso() };
      const auditEvents = [];

      if (input.displayName !== undefined) {
        userPatch.displayName = String(input.displayName).trim().slice(0, 40) || targetUser.username;
      }
      if (input.role !== undefined && input.role !== targetMem.role) {
        if (targetMem.scopeType === 'brand') {
          return formatResponse({ ok: false, error: '品牌总账号角色不可直接修改，请使用「转让总账号」' }, 400, httpMode);
        }
        if (!STORE_ROLES.has(input.role)) {
          return formatResponse({ ok: false, error: '门店角色仅支持 owner / manager / staff / viewer' }, 400, httpMode);
        }
        if (isSelf) {
          return formatResponse({ ok: false, error: '不能修改/降级自己的角色' }, 400, httpMode);
        }
        if (!isBrandOwnerAuth(auth) && input.role === 'owner') {
          return formatResponse({ ok: false, error: '权限不足：单店店长不能将成员设为店长' }, 403, httpMode);
        }
        memPatch.role = input.role;
        // legacy user.role 仅在单店或目标店为其上次门店时同步，避免多店串角色
        if (brandStoreMems.length <= 1 || targetMem.scopeId === (targetUser.lastStoreId || targetUser.storeId)) {
          userPatch.role = input.role;
        }
        auditEvents.push(['member.roleChange', { from: targetMem.role, to: input.role }]);
      }
      if (input.permissions !== undefined) {
        const permCheck = validatePermissionOverridesForActor(auth, input.permissions, targetMem.scopeType);
        if (permCheck.error) {
          return formatResponse({ ok: false, error: permCheck.error }, permCheck.statusCode || 403, httpMode);
        }
        if (isSelf && permCheck.clean.memberManage === false) {
          return formatResponse({ ok: false, error: '不能取消自己的成员管理权限' }, 400, httpMode);
        }
        memPatch.permissions = permCheck.clean;
        auditEvents.push(['member.permissionsChange', { permissions: permCheck.clean }]);
      }
      if (input.active !== undefined) {
        // 按店停用：只停该店 membership，不动账号全局 active（全局走 disableAccount）
        if (targetMem.scopeType === 'brand') {
          return formatResponse({ ok: false, error: '不能停用品牌总账号，请先转让或使用注销解散品牌' }, 400, httpMode);
        }
        if (isSelf && !Boolean(input.active)) {
          return formatResponse({ ok: false, error: '不能停用自己在本店的成员资格' }, 400, httpMode);
        }
        if (Boolean(input.active)) {
          const st = auth.accessibleStores.find((s) => s.storeId === targetMem.scopeId);
          if (!st || !isStoreUsable(st)) {
            return formatResponse({ ok: false, error: '该门店已停用或删除，不能启用成员' }, 400, httpMode);
          }
          if (targetUser.active === false) {
            return formatResponse({ ok: false, error: '该账号已被全局停用，请先启用账号' }, 400, httpMode);
          }
        }
        memPatch.active = Boolean(input.active);
        if (Boolean(input.active)) memPatch.suspendedByStoreDeletion = false;
        auditEvents.push([Boolean(input.active) ? 'member.enableInStore' : 'member.disableInStore', {}]);
      }
      if (wantsPassword) {
        if (String(input.password).length < MIN_PASSWORD_LENGTH) {
          return formatResponse({ ok: false, error: '密码长度至少 8 位' }, 400, httpMode);
        }
        const { salt, hash } = hashPassword(input.password);
        userPatch.passwordSalt = salt;
        userPatch.passwordHash = hash;
        auditEvents.push(['member.passwordReset', {}]);
      }

      await db.collection('users').doc(targetUser._id).update(userPatch);
      await db.collection('memberships').doc(targetMem._id).update(memPatch);

      // 角色/权限/停用/改密变更吊销目标会话；自己操作自己保留当前会话（仅吊销其他会话）
      const accessChanged = memPatch.role !== undefined || memPatch.permissions !== undefined
        || memPatch.active !== undefined || Boolean(userPatch.passwordHash);
      let sessionRevoked = false;
      if (accessChanged) {
        await revokeUserSessions(targetUserId, isSelf ? auth.session.tokenHash : '');
        sessionRevoked = !isSelf;
      }
      const auditStoreId = targetMem.scopeType === 'store' ? targetMem.scopeId : auth.store.storeId;
      let memberAuditWarning = {};
      for (const [evt, detail] of auditEvents) {
        const evtAuditOk = await writeAuditLog(auth, evt, 'user', targetUserId, auditStoreId,
          { username: targetUser.username, ...detail });
        memberAuditWarning = { ...memberAuditWarning, ...auditWarningFor(evt, evtAuditOk) };
      }
      const targetStore = targetMem.scopeType === 'store'
        ? auth.accessibleStores.find((s) => s.storeId === targetMem.scopeId)
        : null;
      return formatResponse({
        ok: true,
        deprecated,
        sessionRevoked,
        ...memberAuditWarning,
        member: memberRow(
          { ...targetUser, ...userPatch },
          { ...targetMem, ...memPatch },
          auth.brand.brandId, targetStore,
          targetMem.scopeType === 'store' ? targetMem.scopeId : auth.store.storeId,
          auth.brand.name
        )
      }, 200, httpMode);
    }

    // 18. 转让品牌总账号
    if (action === 'transferBrandOwner') {
      const permErr = isBrandOwnerAuth(auth) ? null : { error: '权限不足：仅品牌总账号可转让所有权', statusCode: 403 };
      if (permErr) {
        return formatResponse({ ok: false, error: permErr.error }, permErr.statusCode, httpMode);
      }
      const password = String(input.password || '');
      const toUserId = String(input.toUserId || '').trim();
      if (!verifyPassword(password, auth.user.passwordSalt, auth.user.passwordHash)) {
        return formatResponse({ ok: false, error: '登录密码校验失败' }, 400, httpMode);
      }
      if (!toUserId || toUserId === auth.user.userId) {
        return formatResponse({ ok: false, error: '请选择有效的接收成员账号' }, 400, httpMode);
      }

      const toUserRes = await db.collection('users').where({ userId: toUserId }).limit(1).get();
      const toUser = (toUserRes.data && toUserRes.data[0]) || null;
      if (!toUser || toUser.active === false) {
        return formatResponse({ ok: false, error: '接收账号不存在或已停用' }, 404, httpMode);
      }

      const toMemRes = await db.collection('memberships').where({ userId: toUserId }).limit(50).get();
      const brandStoreIds = new Set(auth.accessibleStores.map((s) => s.storeId));
      const inBrand = (toMemRes.data || []).some((m) => m.active !== false && m.scopeType === 'store' && brandStoreIds.has(m.scopeId));
      if (!inBrand) {
        return formatResponse({ ok: false, error: '接收人必须是当前品牌下的在职成员' }, 400, httpMode);
      }

      const now = nowIso();
      const cleanupErrors = [];
      // 先建新总账号的 brand_owner 关系（失败则原状不变），再动旧关系，避免无品牌主窗口
      await db.collection('memberships').add({
        userId: toUserId,
        scopeType: 'brand',
        scopeId: auth.brand.brandId,
        role: 'brand_owner',
        permissions: {},
        active: true,
        createdAt: now,
        updatedAt: now
      });
      await db.collection('brands').doc(auth.brand._id).update({ ownerUserId: toUserId, updatedAt: now });
      await db.collection('users').doc(toUser._id).update({ role: 'brand_owner', brandId: auth.brand.brandId, lastStoreId: auth.store.storeId, storeId: auth.store.storeId, updatedAt: now });
      // 原总账号降为当前门店 owner：先加 store 关系再删 brand 关系
      await db.collection('memberships').add({
        userId: auth.user.userId,
        scopeType: 'store',
        scopeId: auth.store.storeId,
        role: 'owner',
        permissions: {},
        active: true,
        createdAt: now,
        updatedAt: now
      }).catch((err) => { if (!isDuplicateKeyError(err)) cleanupErrors.push('old-owner-store-membership'); });
      if (auth.membership && auth.membership._id) {
        await db.collection('memberships').doc(auth.membership._id).remove()
          .catch(() => cleanupErrors.push('old-owner-brand-membership'));
      }
      await db.collection('users').doc(auth.user._id).update({ role: 'owner', storeId: auth.store.storeId, lastStoreId: auth.store.storeId, updatedAt: now });
      // 清理新总账号同品牌下冗余的 store membership
      for (const m of (toMemRes.data || [])) {
        if (m.scopeType === 'store' && brandStoreIds.has(m.scopeId)) {
          await db.collection('memberships').doc(m._id).remove()
            .catch(() => cleanupErrors.push('new-owner-store-membership'));
        }
      }
      const auditOk = await writeAuditLog(auth, 'brand.transferOwner', 'user', toUserId, auth.store.storeId,
        { fromUserId: auth.user.userId, toUsername: toUser.username });
      // 让双方旧会话失效，重新登录刷新权限
      await db.collection('sessions').where({ userId: auth.user.userId }).remove().catch(() => {});
      await db.collection('sessions').where({ userId: toUserId }).remove().catch(() => {});
      if (cleanupErrors.length > 0) {
        return formatResponse({
          ok: false,
          code: 'PARTIAL_TRANSFER',
          error: '总账号已转让，但部分旧成员关系清理失败，请重新登录后检查成员列表',
          cleanupErrors,
          newOwnerUserId: toUserId,
          ...(auditOk ? {} : { auditWarning: '审计日志写入失败，总账号已转让，请联系管理员核查 audit_logs' })
        }, 500, httpMode);
      }

      return formatResponse({
        ok: true,
        message: '品牌总账号已转让，请重新登录以刷新权限',
        newOwnerUserId: toUserId,
        ...(auditOk ? {} : { auditWarning: '审计日志写入失败，总账号已转让，请联系管理员核查 audit_logs' })
      }, 200, httpMode);
    }

    // 19. 账号注销（App Store 审核必备）
    if (action === 'deleteAccount') {
      const mode = String(input.mode || 'self').trim();
      const password = String(input.password || '');
      if (!verifyPassword(password, auth.user.passwordSalt, auth.user.passwordHash)) {
        return formatResponse({ ok: false, error: '密码验证失败，无法执行注销' }, 400, httpMode);
      }

      const isBrandOwner = auth.role === 'brand_owner';

      if (mode === 'self') {
        if (isBrandOwner) {
          return formatResponse({
            ok: false,
            code: 'SOLE_BRAND_OWNER',
            error: '当前账号是品牌总账号。请先转让总账号给其他成员，或选择「解散品牌并注销」'
          }, 409, httpMode);
        }
        // 删除前写审计；审计失败中止删除——此时尚未删任何数据，不会半删。
        const selfStoreIds = (auth.memberships || [])
          .filter((m) => m.scopeType === 'store')
          .map((m) => m.scopeId);
        const auditOk = await writeAuditLog(auth, 'account.delete', 'user', auth.user.userId,
          auth.store.storeId, { mode: 'self', storeIds: selfStoreIds, phase: 'beforeDelete' });
        if (!auditOk) {
          return formatResponse({
            ok: false,
            code: 'AUDIT_WRITE_FAILED',
            error: '审计日志写入失败，已中止注销（未删除任何数据），请稍后重试或联系管理员'
          }, 500, httpMode);
        }
        await purgeUserPersonalData(auth.user);
        return formatResponse({ ok: true, mode: 'self', message: '账号及个人数据已永久注销' }, 200, httpMode);
      }

      if (mode === 'dissolveBrand') {
        if (!isBrandOwner) {
          return formatResponse({ ok: false, error: '权限不足：仅品牌总账号可执行解散品牌并注销' }, 403, httpMode);
        }
        const confirmBrandName = String(input.confirmBrandName || '').trim();
        if (!confirmBrandName || confirmBrandName !== String(auth.brand.name || '').trim()) {
          return formatResponse({ ok: false, error: '请输入完整的品牌名称以确认解散' }, 400, httpMode);
        }

        const brandId = auth.brand.brandId;
        const storesRes = await db.collection('stores').where({ brandId }).limit(200).get();
        const stores = storesRes.data || [];
        const storeIds = stores.map((s) => s.storeId);

        // 删除前写审计（含 mode 与受影响 storeIds）；审计失败中止解散——
        // 此时尚未删任何数据，不会造成半删状态。部分解散后重试会再写一条
        // 审计（每次尝试一条），phase 标明为删除前记录。
        const auditOk = await writeAuditLog(auth, 'account.delete', 'brand', brandId,
          auth.store.storeId, { mode: 'dissolveBrand', storeIds, phase: 'beforeDelete' });
        if (!auditOk) {
          return formatResponse({
            ok: false,
            code: 'AUDIT_WRITE_FAILED',
            error: '审计日志写入失败，已中止解散品牌（未删除任何数据），请稍后重试或联系管理员'
          }, 500, httpMode);
        }

        const dissolveErrors = [];
        const track = (label) => (err) => { dissolveErrors.push(label); };
        // 1) 删除品牌及所有门店业务数据（store_items）
        await db.collection('store_items').where({ storeId: brandContainerId(brandId) }).remove().catch(track('brand-items'));
        for (const sid of storeIds) {
          await db.collection('store_items').where({ storeId: sid }).remove().catch(track(`store-items:${sid}`));
        }

        // 2) 收集受影响成员并清理 memberships
        const affectedUserIds = new Set([auth.user.userId]);
        const brMemRes = await db.collection('memberships').where({ scopeType: 'brand', scopeId: brandId }).limit(200).get();
        for (const m of (brMemRes.data || [])) affectedUserIds.add(m.userId);
        await db.collection('memberships').where({ scopeType: 'brand', scopeId: brandId }).remove().catch(track('brand-memberships'));

        for (const sid of storeIds) {
          const stMemRes = await db.collection('memberships').where({ scopeType: 'store', scopeId: sid }).limit(500).get();
          for (const m of (stMemRes.data || [])) affectedUserIds.add(m.userId);
          await db.collection('memberships').where({ scopeType: 'store', scopeId: sid }).remove().catch(track(`store-memberships:${sid}`));
        }

        // 前两步有失败时保留门店/品牌文档，允许重试，不报告假成功
        if (dissolveErrors.length > 0) {
          return formatResponse({
            ok: false,
            code: 'PARTIAL_DISSOLVE',
            error: '解散未完全完成，部分数据删除失败，品牌文档已保留，请重试',
            dissolveErrors
          }, 500, httpMode);
        }
        // 3) 删除所有门店与品牌文档
        await db.collection('stores').where({ brandId }).remove().catch(track('stores'));
        await db.collection('brands').doc(auth.brand._id).remove().catch(track('brand'));

        // 4) 清理无其他品牌归属的受影响账号（及当前总账号）
        for (const uid of affectedUserIds) {
          const remainRes = await db.collection('memberships').where({ userId: uid }).limit(1).get();
          const hasOther = (remainRes.data || []).length > 0;
          if (!hasOther || uid === auth.user.userId) {
            const uRes = await db.collection('users').where({ userId: uid }).limit(1).get();
            const uDoc = (uRes.data && uRes.data[0]) || null;
            if (uDoc) {
              await purgeUserPersonalData(uDoc).catch(track(`purge-user:${uid}`));
            }
          }
        }

        if (dissolveErrors.length > 0) {
          return formatResponse({
            ok: false,
            code: 'PARTIAL_DISSOLVE',
            error: '品牌数据已删除，但部分账号/文档清理失败，请联系管理员核查',
            dissolveErrors
          }, 500, httpMode);
        }
        return formatResponse({
          ok: true,
          mode: 'dissolveBrand',
          message: '品牌、全部门店业务数据及关联账号已永久注销'
        }, 200, httpMode);
      }

      return formatResponse({ ok: false, error: '无效的注销模式' }, 400, httpMode);
    }

    return formatResponse({ ok: false, error: `未知的 action: ${action}` }, 400, httpMode);
  } catch (err) {
    console.error('[teaspace-api] unhandled error:', err && err.stack ? err.stack : (err && err.message ? err.message : err));
    return formatResponse({ ok: false, error: '服务器内部错误，请稍后重试' }, 500, httpMode);
  }
};

/**
 * update-manager.js — Tea Space 双通道更新纯逻辑
 * 通道 A：Capacitor OTA（仅 Web 资源）；通道 B：iOS SwiftUI 原生 IPA。
 * 本文件不直接操作 DOM，供 Web UI、OTA 与 Node 测试共同复用。
 */
const UPDATE_GITHUB_REPO = 'babyopen/TeaSpace';
const UPDATE_GITHUB_LATEST_RELEASE_API = 'https://api.github.com/repos/babyopen/TeaSpace/releases/latest';
const UPDATE_LAST_CHECKED_KEY = 'teaspace_update_last_checked_at';
const SWIFTUI_IPA_PATTERN = /^TeaSpace-v(\d+\.\d+\.\d+)-b(\d+)-unsigned\.ipa$/;

function updateSanitizeHttpsUrl(raw) {
  const s = String(raw || '').trim();
  if (!s) return '';
  try {
    const u = new URL(s);
    return u.protocol === 'https:' && u.hostname ? s : '';
  } catch (_) {
    return '';
  }
}

function parseSemver(raw) {
  const s = String(raw || '').trim().replace(/^[vV]/, '');
  const m = s.match(/^(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$/);
  if (!m) return null;
  return {
    major: Number(m[1]), minor: Number(m[2] || 0), patch: Number(m[3] || 0),
    prerelease: m[4] ? m[4].split('.') : [],
    raw: s
  };
}

function compareSemver(a, b) {
  const pa = parseSemver(a);
  const pb = parseSemver(b);
  if (!pa && !pb) return 0;
  if (!pa) return -1;
  if (!pb) return 1;
  for (const key of ['major', 'minor', 'patch']) {
    if (pa[key] !== pb[key]) return pa[key] > pb[key] ? 1 : -1;
  }
  if (!pa.prerelease.length && !pb.prerelease.length) return 0;
  if (!pa.prerelease.length) return 1; // 正式版高于预发布版
  if (!pb.prerelease.length) return -1;
  const len = Math.max(pa.prerelease.length, pb.prerelease.length);
  for (let i = 0; i < len; i += 1) {
    if (i >= pa.prerelease.length) return -1;
    if (i >= pb.prerelease.length) return 1;
    const xa = pa.prerelease[i];
    const xb = pb.prerelease[i];
    if (xa === xb) continue;
    const na = /^\d+$/.test(xa) ? Number(xa) : null;
    const nb = /^\d+$/.test(xb) ? Number(xb) : null;
    if (na !== null && nb !== null) return na > nb ? 1 : -1;
    if (na !== null) return -1; // 数字标识低于非数字标识（SemVer 规范）
    if (nb !== null) return 1;
    return xa > xb ? 1 : -1;
  }
  return 0;
}

function normalizeBuildNumber(raw) {
  const n = Number(raw);
  return Number.isFinite(n) && n > 0 ? Math.round(n) : 0;
}

function validateCapacitorManifest(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const channel = String(raw.channel || 'capacitor-ota').trim();
  if (channel && channel !== 'capacitor-ota' && channel !== 'web') return null;
  const version = String(raw.version || raw.appVersion || '').trim().replace(/^[vV]/, '');
  if (!parseSemver(version)) return null;
  const build = normalizeBuildNumber(raw.build != null ? raw.build : raw.buildNumber);
  const zipUrl = updateSanitizeHttpsUrl(raw.zipUrl || raw.url || raw.downloadUrl || '');
  const sha256 = String(raw.sha256 || raw.checksum || '').trim().toLowerCase();
  if (!zipUrl || !/^[a-f0-9]{64}$/.test(sha256)) return null;
  return {
    channel: 'capacitor-ota',
    version,
    appVersion: version,
    build,
    buildNumber: build,
    bundleVersion: String(raw.bundleVersion || (build > 0 ? `${version}-b${build}` : version)).trim(),
    zipUrl,
    sha256,
    checksum: sha256,
    tag: String(raw.tag || `v${version}`).trim(),
    releaseDate: String(raw.releaseDate || raw.publishedAt || '').trim(),
    publishedAt: String(raw.publishedAt || raw.releaseDate || '').trim(),
    changelog: String(raw.changelog || raw.notes || '').trim(),
    minimumSupportedVersion: String(raw.minimumSupportedVersion || raw.minNativeVersion || '').trim(),
    releaseUrl: updateSanitizeHttpsUrl(raw.releaseUrl || '')
  };
}

function selectSwiftUIIpa(assets, expectedVersion) {
  const expected = String(expectedVersion || '').trim().replace(/^[vV]/, '');
  const candidates = [];
  for (const asset of Array.isArray(assets) ? assets : []) {
    const name = String((asset && asset.name) || '').trim();
    const m = name.match(SWIFTUI_IPA_PATTERN);
    if (!m) continue; // TeaSpace-Legacy-* 等一律排除，绝不退而取第一个 .ipa
    if (expected && m[1] !== expected) continue;
    const url = updateSanitizeHttpsUrl(asset.browser_download_url || asset.ipaUrl || asset.url || '');
    if (!url) continue;
    candidates.push({ name, version: m[1], build: Number(m[2]), ipaUrl: url, size: Number(asset.size) || 0 });
  }
  candidates.sort((a, b) => b.build - a.build);
  return candidates[0] || null;
}

function parseIosReleaseManifest(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const version = String(raw.version || '').trim().replace(/^[vV]/, '');
  if (!parseSemver(version)) return null;
  const build = normalizeBuildNumber(raw.build);
  const ipaUrl = updateSanitizeHttpsUrl(raw.ipaUrl || '');
  const fileName = ipaUrl ? decodeURIComponent(ipaUrl.split('/').pop() || '') : '';
  const selected = selectSwiftUIIpa([{ name: fileName, browser_download_url: ipaUrl }], version);
  return {
    channel: 'ios-swiftui',
    version,
    build: selected ? selected.build : build,
    releaseDate: String(raw.releaseDate || raw.publishedAt || '').trim(),
    changelog: String(raw.changelog || raw.notes || '').trim(),
    ipaUrl: selected ? selected.ipaUrl : '',
    ipaName: selected ? selected.name : '',
    releaseUrl: updateSanitizeHttpsUrl(raw.releaseUrl || ''),
    minimumSupportedVersion: String(raw.minimumSupportedVersion || '').trim(),
    assetMissing: !selected
  };
}

function parseGithubRelease(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const tag = String(raw.tag_name || raw.tag || '').trim();
  const version = tag.replace(/^[vV]/, '');
  if (!parseSemver(version)) return null;
  const selected = selectSwiftUIIpa(raw.assets, version);
  return {
    channel: 'ios-swiftui',
    version,
    build: selected ? selected.build : 0,
    tag,
    releaseDate: String(raw.published_at || raw.created_at || '').trim(),
    changelog: String(raw.body || '').trim(),
    ipaUrl: selected ? selected.ipaUrl : '',
    ipaName: selected ? selected.name : '',
    ipaSize: selected ? selected.size : 0,
    releaseUrl: updateSanitizeHttpsUrl(raw.html_url || ''),
    minimumSupportedVersion: '',
    assetMissing: !selected,
    assetMissingReason: selected ? '' : `最新 Release 中未找到与 v${version} 匹配的 SwiftUI 原生 IPA（TeaSpace-v${version}-b<build>-unsigned.ipa），已拒绝使用 Legacy Capacitor IPA 代替。`
  };
}

function isNativeUpdateNewer(remote, currentVersion, currentBuild) {
  if (!remote) return false;
  const cmp = compareSemver(remote.version, currentVersion);
  if (cmp !== 0) return cmp > 0;
  return normalizeBuildNumber(remote.build) > normalizeBuildNumber(currentBuild);
}

function friendlyUpdateHttpError(status, headers) {
  if (status === 403 || status === 429) {
    const remaining = headers && typeof headers.get === 'function' ? headers.get('x-ratelimit-remaining') : null;
    if (String(remaining) === '0' || status === 429) return 'GitHub API 请求已达限流，请稍后再试。';
    return '更新服务拒绝了请求（HTTP 403），请稍后再试。';
  }
  if (status === 404) return '未找到最新正式 Release 或更新清单（HTTP 404），请确认已发布正式版本。';
  return `更新服务返回异常状态（HTTP ${status}），请稍后再试。`;
}

async function fetchUpdateJson(url, options) {
  const opts = options || {};
  const fetchImpl = opts.fetchImpl || (typeof fetch === 'function' ? fetch : null);
  if (!fetchImpl) return { ok: false, reason: '当前环境不支持网络请求。' };
  const cleanUrl = updateSanitizeHttpsUrl(url);
  if (!cleanUrl) return { ok: false, reason: '更新地址必须为有效的 https:// 链接。' };
  const timeoutMs = Number(opts.timeoutMs) > 0 ? Number(opts.timeoutMs) : 10000;
  let controller = null;
  let timer = null;
  const init = { method: 'GET', cache: 'no-store', headers: { Accept: 'application/json' } };
  if (typeof AbortController === 'function') {
    controller = new AbortController();
    init.signal = controller.signal;
    timer = setTimeout(() => controller.abort(), timeoutMs);
  }
  try {
    const resp = await fetchImpl(cleanUrl, init);
    if (!resp || !resp.ok) {
      return { ok: false, status: resp ? resp.status : 0, reason: friendlyUpdateHttpError(resp ? resp.status : 0, resp && resp.headers) };
    }
    const data = await resp.json();
    return { ok: true, data, status: resp.status };
  } catch (err) {
    const name = err && err.name ? err.name : '';
    if (name === 'AbortError') return { ok: false, reason: '连接更新服务超时，请检查网络后重试。' };
    const msg = err && err.message ? err.message : String(err || '网络异常');
    return { ok: false, reason: `无法连接更新服务：${msg}` };
  } finally {
    if (timer) clearTimeout(timer);
  }
}

function recordUpdateLastChecked(now) {
  const iso = (now instanceof Date ? now : new Date()).toISOString();
  try { localStorage.setItem(UPDATE_LAST_CHECKED_KEY, iso); } catch (_) {}
  return iso;
}

function getUpdateLastChecked() {
  try { return String(localStorage.getItem(UPDATE_LAST_CHECKED_KEY) || '').trim(); } catch (_) { return ''; }
}

async function checkNativeSwiftUIUpdate(options) {
  const opts = options || {};
  const url = opts.apiUrl || UPDATE_GITHUB_LATEST_RELEASE_API;
  const fetched = await fetchUpdateJson(url, opts);
  const checkedAt = recordUpdateLastChecked(opts.now);
  if (!fetched.ok) return { ok: false, hasUpdate: false, reason: fetched.reason, status: fetched.status || 0, checkedAt };
  const release = parseGithubRelease(fetched.data);
  if (!release) return { ok: false, hasUpdate: false, reason: '最新 Release 信息解析失败：版本号格式无效。', checkedAt };
  const currentVersion = String(opts.currentVersion || (typeof APP_VERSION === 'string' ? APP_VERSION : '0.0.0'));
  const currentBuild = normalizeBuildNumber(opts.currentBuild);
  return {
    ok: true,
    hasUpdate: isNativeUpdateNewer(release, currentVersion, currentBuild),
    release,
    currentVersion,
    currentBuild,
    checkedAt
  };
}

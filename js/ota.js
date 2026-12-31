/**
 * ota.js — Capacitor 热更新（@capgo/capacitor-updater v7 自托管手动模式）
 * ----------------------------------------------------------------------
 * - 依赖 capacitor.config.json 中 plugins.CapacitorUpdater.autoUpdate = false
 * - 仅在 Capacitor 原生壳（Android / Legacy iOS）内启用下载、切换与回滚
 * - 启动时调用 notifyAppReady() 确认当前资源包可用，防止误回滚
 * - 通过 update-manifest.json（含 appVersion / bundleVersion / buildNumber / zipUrl / sha256）判新与校验
 */

const DEFAULT_OTA_MANIFEST_URL = 'https://github.com/babyopen/TeaSpace/releases/latest/download/capacitor-manifest.json';
const LEGACY_OTA_MANIFEST_URL = 'https://github.com/babyopen/TeaSpace/releases/latest/download/update-manifest.json';
const OTA_MANIFEST_URL_KEY = 'teaspace_ota_manifest_url';
const OTA_APPLIED_SHA_KEY = 'teaspace_ota_applied_sha256';
const OTA_APPLIED_VERSION_KEY = 'teaspace_ota_applied_version';

let __otaPendingManifest = null;
let __otaNotifiedReady = false;

function getCapacitorUpdaterPlugin() {
  try {
    const cap = typeof window !== 'undefined' ? window.Capacitor : null;
    if (!cap) return null;
    const isNative = typeof cap.isNativePlatform === 'function' ? cap.isNativePlatform() : false;
    if (!isNative) return null;
    const updater = cap.Plugins && cap.Plugins.CapacitorUpdater;
    return updater && typeof updater.notifyAppReady === 'function' ? updater : null;
  } catch (_) {
    return null;
  }
}

function isOtaNativeSupported() {
  return Boolean(getCapacitorUpdaterPlugin());
}

function otaSanitizeHttpsUrl(raw) {
  const s = String(raw || '').trim();
  if (!s) return '';
  if (!/^https:\/\/[A-Za-z0-9.-]+(?::\d+)?(?:\/[^\s]*)?$/i.test(s)) return '';
  return s;
}

function otaGetCustomManifestUrl() {
  try {
    return otaSanitizeHttpsUrl(localStorage.getItem(OTA_MANIFEST_URL_KEY) || '');
  } catch (_) {
    return '';
  }
}

function otaGetManifestUrl() {
  return otaGetCustomManifestUrl() || DEFAULT_OTA_MANIFEST_URL;
}

function otaSetManifestUrl(rawUrl) {
  const clean = otaSanitizeHttpsUrl(rawUrl);
  try {
    if (clean) {
      localStorage.setItem(OTA_MANIFEST_URL_KEY, clean);
    } else {
      localStorage.removeItem(OTA_MANIFEST_URL_KEY);
    }
  } catch (_) {}
  return clean;
}

function otaGetAppliedMeta() {
  try {
    return {
      sha256: String(localStorage.getItem(OTA_APPLIED_SHA_KEY) || '').trim().toLowerCase(),
      version: String(localStorage.getItem(OTA_APPLIED_VERSION_KEY) || '').trim()
    };
  } catch (_) {
    return { sha256: '', version: '' };
  }
}

function otaSaveAppliedMeta(sha256, version) {
  try {
    if (sha256) localStorage.setItem(OTA_APPLIED_SHA_KEY, String(sha256).trim().toLowerCase());
    if (version) localStorage.setItem(OTA_APPLIED_VERSION_KEY, String(version).trim());
  } catch (_) {}
}

function otaClearAppliedMeta() {
  try {
    localStorage.removeItem(OTA_APPLIED_SHA_KEY);
    localStorage.removeItem(OTA_APPLIED_VERSION_KEY);
  } catch (_) {}
}

function otaCompareSemver(a, b) {
  return typeof compareSemver === 'function' ? compareSemver(a, b) : 0;
}

function otaExtractBuildNumber(versionStr) {
  const m = String(versionStr || '').match(/-b(\d+)$/i);
  return m ? parseInt(m[1], 10) : 0;
}

function otaValidateManifest(raw) {
  return typeof validateCapacitorManifest === 'function' ? validateCapacitorManifest(raw) : null;
}

function otaIsUpdateNewer(manifest, localMeta) {
  if (!manifest) return false;
  const curAppVersion = (localMeta && localMeta.appVersion) || (typeof APP_VERSION === 'string' ? APP_VERSION : '0.0.0');
  const curSha = String((localMeta && localMeta.appliedSha256) || '').trim().toLowerCase();
  const curBundleVersion = String((localMeta && localMeta.appliedVersion) || '').trim();

  const semverCmp = otaCompareSemver(manifest.appVersion, curAppVersion);
  if (semverCmp > 0) return true;
  if (semverCmp < 0) return false;

  // 同主/次版本号下，优先用 sha256 区分 --clobber 覆盖发布的新包
  if (manifest.sha256 && curSha) {
    if (manifest.sha256 !== curSha) return true;
    return false;
  }

  // 若无已记录 sha256，但清单携带 buildNumber > 当前记录的 buildNumber，视为有更新
  const curBuild = otaExtractBuildNumber(curBundleVersion);
  if (manifest.buildNumber > 0 && manifest.buildNumber > curBuild) {
    // 若从未应用过 OTA，且清单只是同版本的第 1 次构建，仍提示可更新由用户决定（或比对 sha256）
    return true;
  }

  if (manifest.bundleVersion && curBundleVersion && manifest.bundleVersion !== curBundleVersion) {
    return true;
  }

  return false;
}

async function otaGetCurrentBundle() {
  const plugin = getCapacitorUpdaterPlugin();
  if (!plugin || typeof plugin.current !== 'function') {
    return { supported: false, isBuiltin: true, id: 'builtin', version: typeof APP_VERSION === 'string' ? APP_VERSION : '' };
  }
  try {
    const res = await plugin.current();
    const bundle = res && res.bundle ? res.bundle : {};
    const id = String(bundle.id || 'builtin');
    return {
      supported: true,
      isBuiltin: id === 'builtin',
      id,
      version: String(bundle.version || (typeof APP_VERSION === 'string' ? APP_VERSION : ''))
    };
  } catch (err) {
    return { supported: true, isBuiltin: true, id: 'builtin', version: typeof APP_VERSION === 'string' ? APP_VERSION : '' };
  }
}

function initOtaUpdater() {
  if (__otaNotifiedReady) return;
  const plugin = getCapacitorUpdaterPlugin();
  if (!plugin) return;
  __otaNotifiedReady = true;
  try {
    const p = plugin.notifyAppReady();
    if (p && typeof p.catch === 'function') {
      p.catch((err) => {
        console.warn('[teaspace-ota] notifyAppReady failed:', err);
      });
    }
  } catch (err) {
    console.warn('[teaspace-ota] notifyAppReady error:', err);
  }
}

async function otaCheckForUpdate(customUrl) {
  const manifestUrl = otaSanitizeHttpsUrl(customUrl !== undefined ? customUrl : otaGetManifestUrl());
  if (!manifestUrl) return { ok: false, hasUpdate: false, reason: '请先填入有效的 https:// 更新清单地址（capacitor-manifest.json）。' };
  const sep = manifestUrl.includes('?') ? '&' : '?';
  let fetched = await fetchUpdateJson(`${manifestUrl}${sep}t=${Date.now()}`);
  // 兼容旧 Release：新清单 404 时回退 legacy update-manifest.json（仅默认源）
  if (!fetched.ok && fetched.status === 404 && !otaGetCustomManifestUrl() && manifestUrl === DEFAULT_OTA_MANIFEST_URL) {
    fetched = await fetchUpdateJson(`${LEGACY_OTA_MANIFEST_URL}?t=${Date.now()}`);
  }
  const checkedAt = typeof recordUpdateLastChecked === 'function' ? recordUpdateLastChecked() : '';
  if (!fetched.ok) return { ok: false, hasUpdate: false, reason: fetched.reason, status: fetched.status || 0, checkedAt };
  const manifest = otaValidateManifest(fetched.data);
  if (!manifest) return { ok: false, hasUpdate: false, reason: '更新清单格式无效：缺少有效 version、https zipUrl 或 64 位 SHA-256。', checkedAt };
  const applied = otaGetAppliedMeta();
  const hasUpdate = otaIsUpdateNewer(manifest, { appVersion: typeof APP_VERSION === 'string' ? APP_VERSION : '0.0.0', appliedSha256: applied.sha256, appliedVersion: applied.version });
  __otaPendingManifest = hasUpdate ? manifest : null;
  return { ok: true, hasUpdate, manifest, applied, checkedAt };
}

async function otaDownloadAndApply(manifest, onProgress) {
  const plugin = getCapacitorUpdaterPlugin();
  if (!plugin) return { ok: false, reason: '当前为浏览器环境，无法在页面内应用 Capacitor 热更新包。' };
  const target = otaValidateManifest(manifest || __otaPendingManifest);
  if (!target) return { ok: false, reason: '没有可应用的热更新清单，或清单缺少 SHA-256，请先重新检查更新。' };
  const previous = await otaGetCurrentBundle();
  let listener = null;
  const emit = (percent, phase) => { if (typeof onProgress === 'function') onProgress({ percent: Math.max(0, Math.min(100, Math.round(Number(percent) || 0))), phase: phase || 'download' }); };
  try {
    if (typeof plugin.addListener === 'function') {
      listener = await plugin.addListener('download', (state) => emit(state && state.percent, 'download'));
    }
    emit(0, 'download');
    const bundle = await plugin.download({ url: target.zipUrl, version: target.bundleVersion || target.appVersion, checksum: target.sha256 });
    if (!bundle || !bundle.id) throw new Error('热更新包下载完成，但未返回有效的 Bundle ID');
    emit(100, 'verify');
    await plugin.set({ id: bundle.id });
    otaSaveAppliedMeta(target.sha256, target.bundleVersion || target.appVersion);
    emit(100, 'applied');
    return { ok: true, bundle, previous };
  } catch (err) {
    // 安全回滚：切回更新前 bundle；无上一包则恢复内置。回滚失败也如实报告。
    let rollback = 'none';
    try {
      if (previous && previous.id && previous.id !== 'builtin' && typeof plugin.set === 'function') { await plugin.set({ id: previous.id }); rollback = 'previous'; }
      else if (typeof plugin.reset === 'function') { await plugin.reset(); rollback = 'builtin'; }
    } catch (_) { rollback = 'failed'; }
    const msg = err && err.message ? err.message : String(err);
    return { ok: false, reason: `下载、SHA-256 校验或切换热更新包失败：${msg}（回滚：${rollback === 'previous' ? '已切回上一资源包' : rollback === 'builtin' ? '已恢复内置资源包' : rollback === 'failed' ? '回滚失败，请使用「恢复内置」' : '无需回滚'}）`, rollback };
  } finally {
    try { if (listener && typeof listener.remove === 'function') await listener.remove(); } catch (_) {}
  }
}

async function otaListBundles() {
  const plugin = getCapacitorUpdaterPlugin();
  if (!plugin || typeof plugin.list !== 'function') return [];
  try { const res = await plugin.list(); return Array.isArray(res && res.bundles) ? res.bundles : []; } catch (_) { return []; }
}

async function otaResetToBuiltin() {
  const plugin = getCapacitorUpdaterPlugin();
  if (!plugin || typeof plugin.reset !== 'function') {
    return { ok: false, reason: '当前环境不支持恢复内置版本。' };
  }
  try {
    otaClearAppliedMeta();
    await plugin.reset();
    return { ok: true };
  } catch (err) {
    const msg = err && err.message ? err.message : String(err);
    return { ok: false, reason: `恢复内置版本失败：${msg}` };
  }
}

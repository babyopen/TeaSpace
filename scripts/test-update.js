#!/usr/bin/env node
/* 双通道更新测试：manifest / semver / SHA-256 / IPA 精确筛选 / 资产缺失 / 网络异常 / YAML 断言 */
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFileSync } = require('node:child_process');
const vm = require('node:vm');

const root = process.cwd();
const storage = new Map();
const ctx = {
  console, URL, Date, JSON, Math, Number, String, Array, Object, Promise, setTimeout, clearTimeout,
  localStorage: {
    getItem: (k) => (storage.has(k) ? storage.get(k) : null),
    setItem: (k, v) => storage.set(k, String(v)),
    removeItem: (k) => storage.delete(k)
  },
  APP_VERSION: '3.26.8'
};
ctx.window = ctx;
ctx.globalThis = ctx;
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(root, 'js/update-manager.js'), 'utf8'), ctx);

let passed = 0; let failed = 0;
function test(name, fn) {
  return Promise.resolve().then(fn).then(() => { passed += 1; console.log(`PASS  ${name}`); })
    .catch((e) => { failed += 1; console.error(`FAIL  ${name}: ${e.message}`); });
}
function eq(a, b, m) { if (a !== b) throw new Error(`${m || 'mismatch'} expected=${JSON.stringify(b)} actual=${JSON.stringify(a)}`); }
function ok(v, m) { if (!v) throw new Error(m || 'expected truthy'); }

(async () => {
  const sha = crypto.createHash('sha256').update('teaspace').digest('hex');
  await test('semver comparison incl prerelease', () => {
    eq(ctx.compareSemver('3.26.9', '3.26.8'), 1);
    eq(ctx.compareSemver('v3.26.8', '3.26.8'), 0);
    eq(ctx.compareSemver('3.27.0-beta.1', '3.27.0'), -1);
    eq(ctx.compareSemver('3.27.0-beta.2', '3.27.0-beta.10'), -1);
    eq(ctx.compareSemver('4.0.0', '3.99.99'), 1);
  });
  await test('capacitor manifest parse + SHA-256 required', () => {
    const m = ctx.validateCapacitorManifest({ channel: 'capacitor-ota', version: '3.26.9', build: 2, zipUrl: 'https://github.com/babyopen/TeaSpace/releases/download/v3.26.9/www-update.zip', sha256: sha });
    ok(m && m.bundleVersion === '3.26.9-b2' && m.sha256 === sha);
    eq(ctx.validateCapacitorManifest({ version: '3.26.9', zipUrl: 'https://x.test/a.zip' }), null, 'missing sha rejected');
    eq(ctx.validateCapacitorManifest({ version: '3.26.9', zipUrl: 'http://x.test/a.zip', sha256: sha }), null, 'http rejected');
    const legacy = ctx.validateCapacitorManifest({ appVersion: '3.26.8', buildNumber: 1, url: 'https://x.test/www-update.zip', checksum: sha });
    ok(legacy && legacy.version === '3.26.8', 'legacy fields accepted');
  });
  await test('SwiftUI IPA exact selection, Legacy rejected', () => {
    const assets = [
      { name: 'TeaSpace-Legacy-v3.26.9-b99-unsigned.ipa', browser_download_url: 'https://x.test/legacy.ipa' },
      { name: 'TeaSpace-v3.26.9-b1-unsigned.ipa', browser_download_url: 'https://x.test/a.ipa' },
      { name: 'TeaSpace-v3.26.9-b3-unsigned.ipa', browser_download_url: 'https://x.test/b.ipa' },
      { name: 'TeaSpace-v3.26.8-b9-unsigned.ipa', browser_download_url: 'https://x.test/old.ipa' },
      { name: 'random.ipa', browser_download_url: 'https://x.test/r.ipa' }
    ];
    const sel = ctx.selectSwiftUIIpa(assets, '3.26.9');
    eq(sel.name, 'TeaSpace-v3.26.9-b3-unsigned.ipa');
    eq(sel.build, 3);
  });
  await test('GitHub Release parse + asset missing explicit', () => {
    const rel = ctx.parseGithubRelease({
      tag_name: 'v3.26.9', body: 'notes', published_at: '2026-12-31T00:00:00Z',
      html_url: 'https://github.com/babyopen/TeaSpace/releases/tag/v3.26.9',
      assets: [{ name: 'TeaSpace-Legacy-v3.26.9-b1-unsigned.ipa', browser_download_url: 'https://x.test/l.ipa' }]
    });
    ok(rel.assetMissing && rel.ipaUrl === '' && rel.assetMissingReason.includes('Legacy'));
    const ios = ctx.parseIosReleaseManifest({ version: '3.26.9', build: 3, ipaUrl: 'https://x.test/TeaSpace-v3.26.9-b3-unsigned.ipa', releaseUrl: 'https://x.test/r' });
    ok(ios && !ios.assetMissing && ios.build === 3);
  });
  await test('network errors: HTTP, rate limit, timeout, offline', async () => {
    const mk = (status, headers) => async () => ({ ok: false, status, headers: { get: (k) => (headers || {})[k] || null } });
    eq((await ctx.fetchUpdateJson('https://x.test/a', { fetchImpl: mk(404) })).reason.includes('404'), true);
    eq((await ctx.fetchUpdateJson('https://x.test/a', { fetchImpl: mk(403, { 'x-ratelimit-remaining': '0' }) })).reason.includes('限流'), true);
    const abortErr = new Error('aborted'); abortErr.name = 'AbortError';
    eq((await ctx.fetchUpdateJson('https://x.test/a', { fetchImpl: async () => { throw abortErr; } })).reason.includes('超时'), true);
    eq((await ctx.fetchUpdateJson('https://x.test/a', { fetchImpl: async () => { throw new Error('offline'); } })).reason.includes('offline'), true);
  });
  await test('build-update-manifests generates sha + ios-release', () => {
    const tmp = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'teaspace-update-'));
    const zip = path.join(tmp, 'www-update.zip');
    fs.writeFileSync(zip, 'fake-zip-content');
    execFileSync(process.execPath, ['scripts/build-update-manifests.mjs', '--version', '3.26.9', '--build', '3', '--repo', 'babyopen/TeaSpace', '--zip', zip, '--out-dir', tmp, '--changelog', 'test notes'], { cwd: root, stdio: 'pipe' });
    const cap = JSON.parse(fs.readFileSync(path.join(tmp, 'capacitor-manifest.json'), 'utf8'));
    const legacy = JSON.parse(fs.readFileSync(path.join(tmp, 'update-manifest.json'), 'utf8'));
    const ios = JSON.parse(fs.readFileSync(path.join(tmp, 'ios-release.json'), 'utf8'));
    eq(cap.sha256, crypto.createHash('sha256').update('fake-zip-content').digest('hex'));
    eq(legacy.sha256, cap.sha256);
    eq(ios.ipaUrl, 'https://github.com/babyopen/TeaSpace/releases/download/v3.26.9/TeaSpace-v3.26.9-b3-unsigned.ipa');
    ok(ctx.validateCapacitorManifest(cap));
    ok(ctx.parseIosReleaseManifest(ios) && !ctx.parseIosReleaseManifest(ios).assetMissing);
  });
  await test('workflow YAML guards: release only from main + asset names', () => {
    for (const f of ['ios-swiftui.yml', 'ios-capacitor.yml', 'android-capacitor.yml']) {
      const y = fs.readFileSync(path.join(root, '.github/workflows', f), 'utf8');
      ok(!y.includes('\t'), `${f} no tabs`);
      ok(y.includes("github.ref == 'refs/heads/main'"), `${f} main-only release guard`);
    }
    const swift = fs.readFileSync(path.join(root, '.github/workflows/ios-swiftui.yml'), 'utf8');
    ok(swift.includes('TeaSpace-v${{ steps.version.outputs.app_version }}-b${{ steps.version.outputs.build_number }}-unsigned.ipa'), 'swiftui ipa naming');
    ok(swift.includes('ios-release.json'), 'ios-release generated/uploaded');
    const android = fs.readFileSync(path.join(root, '.github/workflows/android-capacitor.yml'), 'utf8');
    ok(android.includes('www-update.zip') && android.includes('capacitor-manifest.json'), 'ota bundle + manifest');
  });
  console.log(`\nSummary: ${passed} passed, ${failed} failed`);
  if (failed) process.exit(1);
})();

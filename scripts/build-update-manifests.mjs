#!/usr/bin/env node
/** 生成双通道更新清单：capacitor-manifest.json / update-manifest.json(兼容) / ios-release.json */
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const args = {};
for (let i = 2; i < process.argv.length; i += 1) {
  const a = process.argv[i];
  if (a.startsWith('--')) {
    const key = a.slice(2);
    const next = process.argv[i + 1];
    if (next !== undefined && !next.startsWith('--')) { args[key] = next; i += 1; } else args[key] = 'true';
  }
}
const env = process.env;
const version = String(args.version || env.APP_VERSION || '').trim().replace(/^[vV]/, '');
const build = Number(args.build || env.BUILD_NUMBER || 0);
const repo = String(args.repo || env.GITHUB_REPOSITORY || 'babyopen/TeaSpace').trim();
const server = String(args.server || env.GITHUB_SERVER_URL || 'https://github.com').replace(/\/$/, '');
const tag = String(args.tag || `v${version}`).trim();
const outDir = path.resolve(args['out-dir'] || args.outDir || 'artifacts');
const zipPath = args.zip ? path.resolve(args.zip) : '';
const channel = String(args.channel || 'stable').trim();
const minimumSupportedVersion = String(args['minimum-supported-version'] === 'true' ? '' : (args['minimum-supported-version'] || env.MINIMUM_SUPPORTED_VERSION || '')).trim();
let changelog = String(args.changelog || env.CHANGELOG || '').trim();
if (args['changelog-file'] && fs.existsSync(args['changelog-file'])) {
  changelog = fs.readFileSync(args['changelog-file'], 'utf8').trim();
}
if (!/^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$/.test(version)) throw new Error(`Invalid --version: ${version}`);
if (!Number.isFinite(build) || build < 0) throw new Error(`Invalid --build: ${build}`);
if (!/^[\w.-]+\/[\w.-]+$/.test(repo)) throw new Error(`Invalid --repo: ${repo}`);

const base = `${server}/${repo}/releases/download/${tag}`;
const releaseUrl = `${server}/${repo}/releases/tag/${tag}`;
const releaseDate = new Date().toISOString();
fs.mkdirSync(outDir, { recursive: true });

const written = [];
if (zipPath) {
  if (!fs.existsSync(zipPath)) throw new Error(`Zip not found: ${zipPath}`);
  const sha256 = crypto.createHash('sha256').update(fs.readFileSync(zipPath)).digest('hex');
  const capacitor = {
    channel: 'capacitor-ota',
    version,
    appVersion: version,
    build: Math.round(build),
    buildNumber: Math.round(build),
    bundleVersion: build > 0 ? `${version}-b${Math.round(build)}` : version,
    tag,
    zipUrl: `${base}/www-update.zip`,
    sha256,
    checksum: sha256,
    releaseDate,
    publishedAt: releaseDate,
    changelog,
    minimumSupportedVersion,
    releaseUrl
  };
  for (const name of ['capacitor-manifest.json', 'update-manifest.json']) {
    fs.writeFileSync(path.join(outDir, name), `${JSON.stringify(capacitor, null, 2)}\n`);
    written.push(name);
  }
  console.log(`capacitor-manifest.json sha256=${sha256}`);
}

const ipaName = String(args['ipa-name'] || (build > 0 ? `TeaSpace-v${version}-b${Math.round(build)}-unsigned.ipa` : '')).trim();
if (ipaName) {
  if (!new RegExp(`^TeaSpace-v${version.replace(/\./g, '\\.')}-b\\d+-unsigned\\.ipa$`).test(ipaName)) {
    throw new Error(`IPA name does not match SwiftUI rule for v${version}: ${ipaName}`);
  }
  const ios = {
    channel: channel === 'stable' ? 'ios-swiftui' : channel,
    version,
    build: Math.round(build),
    releaseDate,
    changelog,
    ipaUrl: `${base}/${ipaName}`,
    releaseUrl,
    minimumSupportedVersion
  };
  fs.writeFileSync(path.join(outDir, 'ios-release.json'), `${JSON.stringify(ios, null, 2)}\n`);
  written.push('ios-release.json');
}
if (!written.length) throw new Error('Nothing generated: pass --zip and/or --build/--ipa-name');
console.log(`Generated ${written.join(', ')} in ${outDir}`);

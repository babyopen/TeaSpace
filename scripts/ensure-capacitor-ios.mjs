import { execSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const MIN_IOS_VERSION = process.env.CAP_IOS_DEPLOYMENT_TARGET || '14.0';
const iosDir = path.join(process.cwd(), 'capacitor-ios');

if (!fs.existsSync(iosDir)) {
  console.log('Adding Capacitor iOS platform in capacitor-ios/ ...');
  execSync('npx cap add ios', { stdio: 'inherit' });
} else {
  console.log('capacitor-ios/ already exists, skipping cap add.');
}

// 统一将最低支持版本设为 iOS 14.0（Capacitor 7 官方最低支持版本，兼容低版本系统设备）
const podfilePath = path.join(iosDir, 'App', 'Podfile');
if (fs.existsSync(podfilePath)) {
  let podfile = fs.readFileSync(podfilePath, 'utf8');
  if (/platform\s+:ios,\s*'[^']+'/.test(podfile)) {
    podfile = podfile.replace(/platform\s+:ios,\s*'[^']+'/, `platform :ios, '${MIN_IOS_VERSION}'`);
    fs.writeFileSync(podfilePath, podfile, 'utf8');
    console.log(`Updated Podfile platform :ios to '${MIN_IOS_VERSION}'`);
  }
}

const pbxprojPath = path.join(iosDir, 'App', 'App.xcodeproj', 'project.pbxproj');
if (fs.existsSync(pbxprojPath)) {
  let pbx = fs.readFileSync(pbxprojPath, 'utf8');
  const nextPbx = pbx.replace(
    /IPHONEOS_DEPLOYMENT_TARGET\s*=\s*[0-9.]+;/g,
    `IPHONEOS_DEPLOYMENT_TARGET = ${MIN_IOS_VERSION};`
  );
  if (nextPbx !== pbx) {
    fs.writeFileSync(pbxprojPath, nextPbx, 'utf8');
    console.log(`Updated project.pbxproj IPHONEOS_DEPLOYMENT_TARGET to ${MIN_IOS_VERSION}`);
  }
}

// 同步原生工程的 AppIcon（含深色/着色图标）到 Capacitor iOS 壳工程，覆盖默认占位图标
const iconSrcDir = path.join(process.cwd(), 'ios-swiftui', 'Resources', 'Assets.xcassets', 'AppIcon.appiconset');
const assetsDir = path.join(iosDir, 'App', 'App', 'Assets.xcassets');
const iconDestDir = path.join(assetsDir, 'AppIcon.appiconset');
if (fs.existsSync(iconSrcDir) && fs.existsSync(assetsDir)) {
  fs.rmSync(iconDestDir, { recursive: true, force: true });
  fs.cpSync(iconSrcDir, iconDestDir, { recursive: true, force: true });
  console.log('Synced iOS AppIcon.appiconset from ios-swiftui/Resources/Assets.xcassets/AppIcon.appiconset to capacitor-ios/App/App/Assets.xcassets/AppIcon.appiconset');
} else {
  console.warn(`Warning: Skipping AppIcon sync (src exists: ${fs.existsSync(iconSrcDir)}, assets dir exists: ${fs.existsSync(assetsDir)})`);
}

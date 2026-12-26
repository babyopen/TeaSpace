import { execSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const rootDir = process.cwd();
const androidDir = path.join(rootDir, 'capacitor-android');
if (!fs.existsSync(androidDir)) {
  console.log('Adding Capacitor Android platform in capacitor-android/ ...');
  execSync('npx cap add android', { stdio: 'inherit' });
} else {
  console.log('capacitor-android/ already exists, skipping cap add.');
}

const iconResSrc = path.join(rootDir, 'android', 'res');
const iconResDest = path.join(androidDir, 'app', 'src', 'main', 'res');
if (fs.existsSync(iconResSrc) && fs.existsSync(iconResDest)) {
  fs.cpSync(iconResSrc, iconResDest, { recursive: true, force: true });
  console.log('Synced Android adaptive launcher icons from android/res/ to capacitor-android/app/src/main/res/');
}

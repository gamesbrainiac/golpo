#!/usr/bin/env node
// The icon check (OPN-106): every picture and layer both editions need exists with the right size, the open icon is not
// the store icon, and the iOS open configurations use the open icon set. It reads the files, not the generator, so a
// file deleted or replaced by hand is caught. `node tools/brand/check.mjs [--root <repo>]` exits 1 and names each problem.
import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { REPO_ROOT, LEGACY_DENSITIES, IOS_ICON_DIRS } from './lib.mjs';
import { pngInfo } from './png.mjs';

const sha = (buf) => createHash('sha256').update(buf).digest('hex');
const RES = { store: 'app/android/app/src/main/res', open: 'app/android/app/src/open/res' };
const PBXPROJ = 'app/ios/Runner.xcodeproj/project.pbxproj';

export function checkIcons(root = REPO_ROOT) {
  const problems = [];
  const read = (rel) => (existsSync(join(root, rel)) ? readFileSync(join(root, rel)) : undefined);
  const pngs = {}; // key -> sha, to compare editions

  const png = (edition, rel, size, label) => {
    const buf = read(rel);
    if (!buf) return void problems.push(`${edition}: ${label} is missing (${rel})`);
    let info;
    try {
      info = pngInfo(buf);
    } catch {
      return void problems.push(`${edition}: ${rel} is not a PNG`);
    }
    if (info.width !== size || info.height !== size) problems.push(`${edition}: ${label} is ${info.width}x${info.height}, expected ${size}x${size} (${rel})`);
    return info;
  };

  for (const edition of ['store', 'open']) {
    const r = RES[edition];
    for (const [density, px] of Object.entries(LEGACY_DENSITIES)) {
      for (const name of ['ic_launcher', 'ic_launcher_round']) {
        const rel = `${r}/mipmap-${density}/${name}.png`;
        png(edition, rel, px, `${density} ${name}.png`);
        const b = read(rel);
        if (b) pngs[`${edition}:${density}/${name}`] = sha(b);
      }
    }
    for (const [rel, what] of [[`${r}/drawable/ic_launcher_foreground.xml`, 'adaptive foreground'], [`${r}/drawable/ic_launcher_monochrome.xml`, 'monochrome layer'], [`${r}/values/ic_launcher_background.xml`, 'adaptive background']]) {
      const b = read(rel);
      if (!b) problems.push(`${edition}: ${what} is missing (${rel})`);
      else pngs[`${edition}:${what}`] = sha(b);
    }
    const dir = `app/ios/Runner/Assets.xcassets/${IOS_ICON_DIRS[edition]}.appiconset`;
    const info = png(edition, `${dir}/Icon-App-1024x1024@1x.png`, 1024, 'iOS app icon 1024');
    if (info && info.hasAlpha) problems.push(`${edition}: the iOS icon has an alpha channel (${dir})`);
    const ib = read(`${dir}/Icon-App-1024x1024@1x.png`);
    if (ib) pngs[`${edition}:ios`] = sha(ib);
    const contents = read(`${dir}/Contents.json`);
    if (!contents) problems.push(`${edition}: ${dir}/Contents.json is missing`);
    else if (!contents.toString().includes('Icon-App-1024x1024@1x.png')) problems.push(`${edition}: ${dir}/Contents.json does not list Icon-App-1024x1024@1x.png`);
  }

  // The adaptive icon XML (shared by both editions through Gradle's merge) names the three layers.
  const adaptive = read(`${RES.store}/mipmap-anydpi-v26/ic_launcher.xml`);
  const adaptiveRound = read(`${RES.store}/mipmap-anydpi-v26/ic_launcher_round.xml`);
  if (!adaptive) problems.push('both: the adaptive icon mipmap-anydpi-v26/ic_launcher.xml is missing');
  else for (const tag of ['background', 'foreground', 'monochrome']) if (!new RegExp(`<${tag} android:drawable=`).test(adaptive.toString())) problems.push(`both: the adaptive icon has no <${tag}> layer`);
  if (!adaptiveRound) problems.push('both: the adaptive icon mipmap-anydpi-v26/ic_launcher_round.xml is missing');

  // The open icon must be its own: every file differs from the store's.
  for (const key of Object.keys(pngs).filter((k) => k.startsWith('open:'))) {
    const store = pngs[`store:${key.slice(5)}`];
    if (store && store === pngs[key]) problems.push(`the open icon equals the store icon: ${key.slice(5)}`);
  }

  // The iOS open configurations use the open set; the store ones keep AppIcon.
  const pbx = read(PBXPROJ)?.toString();
  if (!pbx) problems.push(`${PBXPROJ} is missing`);
  else {
    for (const [config, expected] of [['Debug-store', 'AppIcon'], ['Release-store', 'AppIcon'], ['Debug-open', 'AppIconOpen'], ['Release-open', 'AppIconOpen']]) {
      const blocks = [...pbx.matchAll(/isa = XCBuildConfiguration;[\s\S]*?\n\t\t\};/g)].map((m) => m[0]).filter((b) => b.includes(`name = "${config}";`) && b.includes('ASSETCATALOG_COMPILER_APPICON_NAME'));
      if (blocks.length === 0) problems.push(`ios: configuration ${config} sets no ASSETCATALOG_COMPILER_APPICON_NAME`);
      for (const b of blocks) {
        const got = /ASSETCATALOG_COMPILER_APPICON_NAME = (\w+);/.exec(b)?.[1];
        if (got !== expected) problems.push(`ios: configuration ${config} uses the app icon set ${got}, expected ${expected}`);
      }
    }
  }
  return problems;
}

if (process.argv[1] && import.meta.url === `file://${process.argv[1]}`) {
  const i = process.argv.indexOf('--root');
  const problems = checkIcons(i >= 0 ? process.argv[i + 1] : REPO_ROOT);
  if (problems.length) {
    console.error(`FAIL icons\n${problems.map((p) => `  - ${p}`).join('\n')}`);
    process.exit(1);
  }
  console.log('PASS icons: both editions have every size and layer, and the open icon differs from the store icon');
}

// FND-724: the app icons are generated from one drawing. No browser is needed here: the vector drawables and XML are
// rebuilt in-process and compared with the committed files, the PNGs are checked by their headers and hashes.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, it } from 'node:test';
import { ADAPTIVE_SAFE_RADIUS_DP, ADAPTIVE_SCALE, ART_CENTRE, ART_RADIUS, BADGE, OPEN_ART_SCALE, DOCS_SVG, EDITIONS, REPO_ROOT, SOURCE_SVG, groundColour, outputs } from '../lib.mjs';
import { FLUTTER_DEFAULT_ICON_HASHES } from '../default-icons.mjs';
import { decodePng, pngInfo } from '../png.mjs';
import { checkIcons } from '../check.mjs';

const read = (p) => readFileSync(join(REPO_ROOT, p));
const sha = (buf) => createHash('sha256').update(buf).digest('hex');

// SHA-256 of every launcher and AppIcon file of the Flutter project template (what the app shipped until FND-724).
const FLUTTER_DEFAULTS = FLUTTER_DEFAULT_ICON_HASHES;

const files = outputs();
const iosDir = 'app/ios/Runner/Assets.xcassets/AppIcon.appiconset';

describe('app icons (FND-724)', () => {
  it('the drawing in tools/brand and docs/brand is the same file', () => {
    assert.ok(existsSync(DOCS_SVG), 'docs/brand/logo.svg is missing');
    assert.equal(readFileSync(SOURCE_SVG, 'utf8'), readFileSync(DOCS_SVG, 'utf8'));
  });

  it('every generated text file is what the generator makes from the drawing now', () => {
    for (const f of files.filter((x) => x.kind === 'text')) {
      assert.equal(read(f.path).toString('utf8'), f.text, `${f.path} is stale: run node tools/brand/generate.mjs`);
    }
  });

  it('every generated picture exists with the size asked for', () => {
    for (const f of files.filter((x) => x.kind === 'png')) {
      assert.ok(existsSync(join(REPO_ROOT, f.path)), `${f.path} is missing`);
      const info = pngInfo(read(f.path));
      assert.deepEqual([info.width, info.height], [f.size, f.size], f.path);
    }
  });

  it('the iOS icon set is one 1024 px picture without an alpha channel, and nothing else', () => {
    const info = pngInfo(read(`${iosDir}/Icon-App-1024x1024@1x.png`));
    assert.equal(info.hasAlpha, false);
    assert.equal(info.colourType, 2);
    const d = decodePng(read(`${iosDir}/Icon-App-1024x1024@1x.png`));
    assert.deepEqual(Array.from(d.pixels.subarray(0, 3)), [0xf7, 0xae, 0x33], 'the corners are the ground colour: iOS rounds them, we do not');
    const contents = JSON.parse(read(`${iosDir}/Contents.json`).toString('utf8'));
    assert.deepEqual(contents.images.map((i) => [i.filename, i.size, i.idiom, i.platform]), [['Icon-App-1024x1024@1x.png', '1024x1024', 'universal', 'ios']]);
    assert.deepEqual(readdirSync(join(REPO_ROOT, iosDir)).sort(), ['Contents.json', 'Icon-App-1024x1024@1x.png']);
  });

  it('no Flutter default launcher or app icon is left', () => {
    const roots = ['app/android/app/src', iosDir];
    const seen = [];
    const walk = (dir) => {
      for (const e of readdirSync(join(REPO_ROOT, dir), { withFileTypes: true })) {
        const p = `${dir}/${e.name}`;
        if (e.isDirectory()) walk(p);
        else if (e.name.endsWith('.png') && (p.includes('/mipmap-') || p.includes('AppIcon'))) seen.push(p);
      }
    };
    roots.forEach(walk);
    assert.ok(seen.length >= 11, `expected the generated pictures, found ${seen.length}`);
    for (const p of seen) assert.ok(!FLUTTER_DEFAULTS.has(sha(read(p))), `${p} is still a Flutter default icon`);
  });

  it('the two Android editions have different icons: another ground colour and other pictures', () => {
    assert.notEqual(groundColour('store'), groundColour('open'));
    assert.deepEqual(EDITIONS.sort(), ['open', 'store']);
    for (const density of ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      for (const name of ['ic_launcher.png', 'ic_launcher_round.png']) {
        const store = sha(read(`app/android/app/src/main/res/mipmap-${density}/${name}`));
        const open = sha(read(`app/android/app/src/open/res/mipmap-${density}/${name}`));
        assert.notEqual(store, open, `${density}/${name} is the same in both editions`);
      }
    }
    assert.match(read('app/android/app/src/open/res/values/ic_launcher_background.xml').toString(), /#0E6B5E/);
    assert.match(read('app/android/app/src/main/res/values/ic_launcher_background.xml').toString(), /#F7AE33/);
  });

  it('the adaptive icon has background, foreground and a monochrome layer, and the manifest uses it with a round one', () => {
    const xml = read('app/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml').toString();
    for (const tag of ['background', 'foreground', 'monochrome']) assert.match(xml, new RegExp(`<${tag} android:drawable=`));
    assert.equal(xml, read('app/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_round.xml').toString());
    const manifest = read('app/android/app/src/main/AndroidManifest.xml').toString();
    assert.match(manifest, /android:icon="@mipmap\/ic_launcher"/);
    assert.match(manifest, /android:roundIcon="@mipmap\/ic_launcher_round"/);
  });

  it('the whole drawing fits the 66 dp safe circle of the adaptive icon', () => {
    assert.ok(ART_RADIUS * ADAPTIVE_SCALE <= ADAPTIVE_SAFE_RADIUS_DP + 0.1, `${ART_RADIUS * ADAPTIVE_SCALE} dp`);
  });
});

describe('the open edition badge (OPN-106)', () => {
  const dist = (x, y) => Math.hypot(x - ART_CENTRE.x, y - ART_CENTRE.y);
  it('the badge, with its rim, lies inside the 66 dp safe circle of the adaptive icon', () => {
    const reach = dist(BADGE.x, BADGE.y) + BADGE.r + BADGE.rim / 2;
    assert.ok(reach * ADAPTIVE_SCALE <= ADAPTIVE_SAFE_RADIUS_DP + 0.1, `${reach * ADAPTIVE_SCALE} dp`);
  });
  it('the badge covers neither the face (eyes, mouth) nor the headphones (band, ear cups)', () => {
    const s = (x, y) => [ART_CENTRE.x + (x - ART_CENTRE.x) * OPEN_ART_SCALE, ART_CENTRE.y + (y - ART_CENTRE.y) * OPEN_ART_SCALE];
    const outer = BADGE.r + BADGE.rim / 2 + BADGE.ring;
    // the face's lowest point is the mouth (y 292); the ear cups end at y 318; the band is above 258
    for (const [x, y] of [[216, 234], [306, 234], [261, 292], [111, 318], [411, 318], [111, 262], [112, 258]]) {
      const [px, py] = s(x, y);
      assert.ok(Math.hypot(px - BADGE.x, py - BADGE.y) > outer - BADGE.ring, `(${x},${y}) is under the badge`);
    }
  });
  it('the open foreground holds the badge as shapes and the open themed layer exists', () => {
    assert.match(read('app/android/app/src/open/res/drawable/ic_launcher_foreground.xml').toString(), /android:scaleX="0.82"/);
    assert.match(read('app/android/app/src/open/res/drawable/ic_launcher_monochrome.xml').toString(), /clip-path/);
    assert.ok(!read('app/android/app/src/main/res/drawable/ic_launcher_foreground.xml').toString().includes('android:pivotX'), 'the store drawing is not scaled');
  });
});

describe('the icon check (OPN-106)', () => {
  const copyRoot = () => {
    const root = mkdtempSync(join(tmpdir(), 'golpo-icons-'));
    for (const rel of ['app/android/app/src/main/res', 'app/android/app/src/open/res', 'app/ios/Runner/Assets.xcassets', 'app/ios/Runner.xcodeproj/project.pbxproj']) {
      mkdirSync(join(root, rel, '..'), { recursive: true });
      cpSync(join(REPO_ROOT, rel), join(root, rel), { recursive: true });
    }
    return root;
  };
  const withRoot = (fn) => {
    const root = copyRoot();
    try {
      fn(root);
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  };

  it('passes on the committed icons', () => assert.deepEqual(checkIcons(), []));
  it('names a density that is removed, for either edition', () => {
    withRoot((root) => {
      rmSync(join(root, 'app/android/app/src/open/res/mipmap-xxhdpi/ic_launcher.png'));
      rmSync(join(root, 'app/android/app/src/main/res/mipmap-hdpi/ic_launcher_round.png'));
      const problems = checkIcons(root);
      assert.ok(problems.some((p) => /^open: xxhdpi ic_launcher\.png is missing/.test(p)), problems.join('\n'));
      assert.ok(problems.some((p) => /^store: hdpi ic_launcher_round\.png is missing/.test(p)), problems.join('\n'));
    });
  });
  it('names a missing layer, a picture of the wrong size and an iOS icon with alpha', () => {
    withRoot((root) => {
      rmSync(join(root, 'app/android/app/src/open/res/drawable/ic_launcher_monochrome.xml'));
      writeFileSync(join(root, 'app/android/app/src/open/res/mipmap-mdpi/ic_launcher.png'), readFileSync(join(REPO_ROOT, 'app/android/app/src/open/res/mipmap-hdpi/ic_launcher.png')));
      cpSync(join(REPO_ROOT, 'app/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png'), join(root, 'app/ios/Runner/Assets.xcassets/AppIconOpen.appiconset/Icon-App-1024x1024@1x.png'));
      const problems = checkIcons(root).join('\n');
      assert.match(problems, /open: monochrome layer is missing/);
      assert.match(problems, /open: mdpi ic_launcher\.png is 72x72, expected 48x48/);
      assert.match(problems, /open: iOS app icon 1024 is 192x192, expected 1024x1024/);
    });
  });
  it('fails when the open icon equals the store icon', () => {
    withRoot((root) => {
      cpSync(join(root, 'app/android/app/src/main/res/mipmap-xhdpi/ic_launcher.png'), join(root, 'app/android/app/src/open/res/mipmap-xhdpi/ic_launcher.png'));
      assert.match(checkIcons(root).join('\n'), /the open icon equals the store icon: xhdpi\/ic_launcher/);
    });
  });
  it('fails when an open iOS configuration does not use the open icon set', () => {
    withRoot((root) => {
      const p = join(root, 'app/ios/Runner.xcodeproj/project.pbxproj');
      writeFileSync(p, readFileSync(p, 'utf8').replaceAll('ASSETCATALOG_COMPILER_APPICON_NAME = AppIconOpen;', 'ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;'));
      assert.match(checkIcons(root).join('\n'), /ios: configuration Debug-open uses the app icon set AppIcon, expected AppIconOpen/);
    });
  });
});

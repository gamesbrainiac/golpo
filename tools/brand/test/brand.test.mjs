// FND-724: the app icons are generated from one drawing. No browser is needed here: the vector drawables and XML are
// rebuilt in-process and compared with the committed files, the PNGs are checked by their headers and hashes.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { describe, it } from 'node:test';
import { ADAPTIVE_SAFE_RADIUS_DP, ADAPTIVE_SCALE, ART_RADIUS, DOCS_SVG, EDITIONS, REPO_ROOT, SOURCE_SVG, groundColour, outputs } from '../lib.mjs';
import { FLUTTER_DEFAULT_ICON_HASHES } from '../default-icons.mjs';
import { decodePng, pngInfo } from '../png.mjs';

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

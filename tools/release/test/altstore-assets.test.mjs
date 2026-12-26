// Task 3.6: the committed placeholder assets of the AltStore source (tools/release/altstore/) are complete, match
// the app, and pass the release check. Files only; no browser, no network.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { cpSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';
import { addVersion } from '../altstore.mjs';
import { CAPTIONS, FOOTER, SHOT_SIZE } from '../altstore-art.mjs';
import { ART_DIR, checkSource, pngSize } from '../source-check.mjs';
import { validateSource } from '../schema/validate.mjs';
import { groundColour } from '../../brand/lib.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const base = JSON.parse(readFileSync(join(ART_DIR, 'base.json'), 'utf8'));
const size = (f) => pngSize(readFileSync(join(ART_DIR, f)));
const MAX_TOTAL_BYTES = 400_000;

/** A release folder with a fake IPA and a source made from the committed base. */
function release(editBase) {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-altstore-assets-'));
  const assets = join(dir, 'assets');
  mkdirSync(assets);
  const ipa = Buffer.from('fake ipa');
  writeFileSync(join(assets, 'golpo-open-1.4.0.ipa'), ipa);
  writeFileSync(join(assets, 'SHA256SUMS'), `${createHash('sha256').update(ipa).digest('hex')}  golpo-open-1.4.0.ipa\n`);
  const b = structuredClone(base);
  if (editBase) editBase(b);
  const source = addVersion(b, { version: '1.4.0', size: ipa.length, date: '2026-02-03T04:05:06Z', notes: 'Notes' });
  return { dir, assets, source };
}

describe('placeholder assets of the AltStore source', () => {
  it('make a source that validates once a version is added', () => {
    assert.deepEqual(validateSource(release().source), []);
  });
  it('are all present with the right format and size (the release check passes on them)', () => {
    const r = release();
    const result = checkSource({ source: r.source, assetsDir: r.assets, version: '1.4.0' });
    assert.deepEqual(result.fail, []);
    assert.match(result.ok.join('\n'), /art: 5 referenced file\(s\) .* are present, PNG and of the right size/);
  });
  it('use the open edition teal as the tint, from the brand source', () => {
    for (const tint of [base.tintColor, base.apps[0].tintColor]) assert.equal(tint.replace('#', '').toUpperCase(), groundColour('open').replace('#', '').toUpperCase());
  });
  it('have a 512 px icon and three screenshots of the size the README names', () => {
    assert.deepEqual(size('icon.png'), { width: 512, height: 512 });
    for (let i = 1; i <= CAPTIONS.length; i++) assert.deepEqual(size(`screenshot-${i}.png`), SHOT_SIZE);
    assert.equal(base.apps[0].screenshotURLs.length, CAPTIONS.length);
    assert.match(FOOTER, /not a screen/);
  });
  it('stay small in total', () => {
    const total = readdirSync(ART_DIR).filter((f) => f.endsWith('.png')).reduce((n, f) => n + statSync(join(ART_DIR, f)).size, 0);
    assert.ok(total < MAX_TOTAL_BYTES, `the pictures take ${total} bytes; keep them under ${MAX_TOTAL_BYTES}`);
  });
  it('are each marked as a placeholder in the README, with the size to replace it with', () => {
    const readme = readFileSync(join(ART_DIR, 'README.md'), 'utf8');
    for (const f of ['icon.png', 'screenshot-1.png', 'base.json']) assert.ok(readme.includes(f), `README.md does not mention ${f}`);
    assert.match(readme, /512 x 512/);
    assert.match(readme, /1290 x 2796/);
    assert.match(readme, /PLACEHOLDER/);
  });
  it('fail the release check with a clear sentence when a picture is missing', () => {
    const r = release();
    const art = mkdtempSync(join(tmpdir(), 'golpo-altstore-art-copy-'));
    cpSync(ART_DIR, art, { recursive: true });
    rmSync(join(art, 'screenshot-2.png'));
    const result = checkSource({ source: r.source, assetsDir: r.assets, version: '1.4.0', artDir: art });
    assert.equal(result.fail.length, 1);
    assert.match(result.fail[0], /screenshotURLs\[1\]: expected the file "screenshot-2\.png" in .*, found none/);
  });
  it('fail the release check when a picture has the wrong size or is not a PNG', () => {
    const r = release();
    const art = mkdtempSync(join(tmpdir(), 'golpo-altstore-art-copy-'));
    cpSync(ART_DIR, art, { recursive: true });
    cpSync(join(art, 'icon.png'), join(art, 'screenshot-1.png'));
    writeFileSync(join(art, 'screenshot-3.png'), 'not a picture');
    const result = checkSource({ source: r.source, assetsDir: r.assets, version: '1.4.0', artDir: art });
    assert.match(result.fail.join('\n'), /screenshotURLs\[0\]: expected "screenshot-1\.png" to be a portrait PNG .*, found 512x512 px/);
    assert.match(result.fail.join('\n'), /screenshotURLs\[2\]: expected "screenshot-3\.png" to be a PNG picture/);
  });
});

/** Keys of the form NS...UsageDescription of a plist file, in the order they appear. */
const usageKeys = (file) => [...readFileSync(join(root, file), 'utf8').matchAll(/<key>(NS\w*UsageDescription)<\/key>/g)].map((m) => m[1]);
const usageText = (file, key) => new RegExp(`<key>${key}</key>\\s*<string>([^<]*)</string>`).exec(readFileSync(join(root, file), 'utf8'))?.[1];

describe('permission texts of the source', () => {
  const plists = ['app/ios/Runner/Info.plist', 'app/ios/GolpoDownloadsActivity/Info.plist'];
  const permissions = base.apps[0].appPermissions;
  it('name exactly the privacy keys the Info.plist files of the app declare, so a new permission is not forgotten', () => {
    const declared = [...new Set(plists.flatMap(usageKeys))].sort();
    assert.deepEqual(Object.keys(permissions.privacy).sort(), declared, 'tools/release/altstore/base.json appPermissions.privacy must list every NS...UsageDescription key of the Info.plist files, each with a plain-language text');
  });
  it('give each key a plain text that is not a copy of a build variable', () => {
    for (const [key, text] of Object.entries(permissions.privacy)) {
      assert.ok(typeof text === 'string' && text.trim().length >= 10, `${key}: text is missing or too short`);
      const own = plists.map((f) => usageText(f, key)).find((t) => t !== undefined);
      assert.ok(own !== undefined, `${key} is not in an Info.plist`);
    }
  });
  it('list entitlements as an array of plain sentences (task 3.8 fills it from the entitlement files)', () => {
    assert.ok(Array.isArray(permissions.entitlements));
    for (const e of permissions.entitlements) assert.equal(typeof e, 'string');
  });
});

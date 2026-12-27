// Task 3.5: every check of source-check.mjs has a good source and one with exactly that fault. Fixtures and a
// localhost server only; no request leaves the machine.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { createServer } from 'node:http';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { after, describe, it } from 'node:test';
import { addVersion, assetUrl } from '../altstore.mjs';
import { checkNotes, checkSource, CLIENT_NAME, main, normalizeNotes } from '../source-check.mjs';

const script = join(dirname(fileURLToPath(import.meta.url)), '..', 'source-check.mjs');
const IPA = Buffer.from('fixture ipa bytes, 27 bytes');
/** The first bytes of a PNG: signature and header chunk with the size; enough for the check. */
export function png([width, height]) {
  const b = Buffer.alloc(33);
  Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]).copy(b);
  b.writeUInt32BE(13, 8);
  b.write('IHDR', 12, 'latin1');
  b.writeUInt32BE(width, 16);
  b.writeUInt32BE(height, 20);
  return b;
}
const sha = (b) => createHash('sha256').update(b).digest('hex');

/** A release folder, an art folder and a source that is consistent with them; `fault` edits a piece before it is used. */
function fixture({ version = '1.4.0', source: editSource, sums, ipa = IPA, art = ['icon.png', 'shot-1.png'], listIpa = true } = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-source-check-'));
  const assets = join(dir, 'assets');
  const artDir = join(dir, 'art');
  mkdirSync(assets);
  mkdirSync(artDir);
  writeFileSync(join(assets, `golpo-open-${version}.ipa`), ipa);
  writeFileSync(join(assets, `golpo-open-${version}-universal.apk`), 'apk');
  writeFileSync(join(assets, 'SHA256SUMS'), sums ?? `${listIpa ? `${sha(ipa)}  golpo-open-${version}.ipa\n` : ''}${sha('apk')}  golpo-open-${version}-universal.apk\n`);
  for (const f of art) writeFileSync(join(artDir, f), png(f.startsWith('icon') ? [512, 512] : [1290, 2796]));
  let source = addVersion({
    name: 'Example Source',
    identifier: 'example.source',
    apps: [{
      name: 'Example',
      bundleIdentifier: 'me.nafiulis.golpo.open',
      developerName: 'Example Developer',
      localizedDescription: 'Example description',
      iconURL: 'https://example.com/art/icon.png',
      tintColor: '#112233',
      screenshotURLs: ['https://example.com/art/shot-1.png'],
      appPermissions: { entitlements: ['Example entitlement'], privacy: { NSExampleUsageDescription: 'Example reason' } },
    }],
  }, { version, size: ipa.length, date: '2026-02-03T04:05:06Z', notes: 'Notes' });
  if (editSource) editSource(source);
  const sourceFile = join(dir, 'source.json');
  writeFileSync(sourceFile, JSON.stringify(source));
  return { dir, assets, artDir, source, sourceFile, version };
}
const run = (f) => checkSource({ source: f.source, assetsDir: f.assets, version: f.version, artDir: f.artDir });
const entry = (s) => s.apps[0].versions[0];
const hasFail = (r, re) => assert.ok(r.fail.some((t) => re.test(t)), `expected a FAIL line matching ${re}, got ${JSON.stringify(r.fail)}`);

describe('checkSource', () => {
  it('passes a good source and says what it checked', () => {
    const r = run(fixture());
    assert.deepEqual(r.fail, []);
    assert.equal(r.ok.length, 6);
    assert.match(r.ok.join('\n'), /size: .*size of golpo-open-1\.4\.0\.ipa/);
  });
  it('fails a size that differs from the IPA, naming the field, expected and found', () => {
    const r = run(fixture({ source: (s) => { entry(s).size = 999; } }));
    assert.deepEqual(r.fail, [`$.apps[0].versions[0].size: expected ${IPA.length} (the size of golpo-open-1.4.0.ipa), found 999`]);
  });
  it('fails a type error in the schema', () => {
    const r = run(fixture({ source: (s) => { entry(s).size = String(IPA.length); } }));
    assert.ok(r.fail.includes('schema $.apps[0].versions[0].size: must be of type integer, got string'), r.fail.join('\n'));
  });
  it('fails a download URL to an asset that is not in the release', () => {
    const other = assetUrl('1.3.9');
    const r = run(fixture({ source: (s) => { entry(s).downloadURL = other; } }));
    hasFail(r, new RegExp(`downloadURL: expected ${JSON.stringify(assetUrl('1.4.0')).replace(/[.]/g, '\\.')}, found ${JSON.stringify(other).replace(/[.]/g, '\\.')}`));
    hasFail(r, /found "golpo-open-1\.3\.9\.ipa", which is not in /);
  });
  it('fails when the IPA named by the URL is missing from the assets folder', () => {
    const f = fixture();
    const empty = mkdtempSync(join(tmpdir(), 'golpo-source-check-empty-'));
    const r = checkSource({ source: f.source, assetsDir: empty, version: '1.4.0', artDir: f.artDir });
    hasFail(r, /downloadURL: expected the asset "golpo-open-1\.4\.0\.ipa" in .*, found \[\]/);
  });
  it('fails an IPA that SHA256SUMS does not list', () => {
    const r = run(fixture({ listIpa: false }));
    hasFail(r, new RegExp(`SHA256SUMS: expected a line for golpo-open-1\\.4\\.0\\.ipa with ${sha(IPA)}, found .*not listed`));
  });
  it('fails an IPA whose hash in SHA256SUMS differs', () => {
    const wrong = sha('something else');
    const r = run(fixture({ sums: `${wrong}  golpo-open-1.4.0.ipa\n` }));
    assert.deepEqual(r.fail, [`SHA256SUMS: expected ${sha(IPA)} for golpo-open-1.4.0.ipa (its SHA-256), found ${wrong}`]);
  });
  it('fails a malformed SHA256SUMS and a missing one', () => {
    hasFail(run(fixture({ sums: 'not a checksum line\n' })), /SHA256SUMS: expected a valid checksum list, found: SHA256SUMS line 1/);
    const f = fixture();
    const noSums = mkdtempSync(join(tmpdir(), 'golpo-source-check-nosums-'));
    writeFileSync(join(noSums, 'golpo-open-1.4.0.ipa'), IPA);
    hasFail(checkSource({ source: f.source, assetsDir: noSums, version: '1.4.0', artDir: f.artDir }), /SHA256SUMS: expected the file in /);
  });
  it('fails a source without an entry for the release version', () => {
    const f = fixture();
    const r = checkSource({ source: f.source, assetsDir: f.assets, version: '1.5.0', artDir: f.artDir });
    assert.deepEqual(r.fail, ['$.apps[0].versions: expected an entry for version 1.5.0, found ["1.4.0"]']);
  });
  it('fails a referenced icon or screenshot that is not there, and makes no placeholder', () => {
    const f = fixture({ art: [] });
    const r = run(f);
    hasFail(r, /\$\.apps\[0\]\.iconURL: expected the file "icon\.png" in .*, found none/);
    hasFail(r, /screenshotURLs\[0\]: expected the file "shot-1\.png"/);
    assert.equal(existsSync(join(f.artDir, 'icon.png')), false);
    const none = checkSource({ source: f.source, assetsDir: f.assets, version: '1.4.0', artDir: join(f.dir, 'no-such-folder') });
    assert.equal(none.fail.length, 2);
  });
  it('fails an icon or screenshot that is not a PNG, naming the file', () => {
    const f = fixture();
    writeFileSync(join(f.artDir, 'shot-1.png'), 'this is text, not a picture');
    const r = run(f);
    assert.equal(r.fail.length, 1);
    hasFail(r, /\$\.apps\[0\]\.screenshotURLs\[0\]: expected "shot-1\.png" to be a PNG picture, found a file that is not a PNG/);
  });
  it('fails an icon or screenshot of the wrong size, naming expected and found', () => {
    const f = fixture();
    writeFileSync(join(f.artDir, 'icon.png'), png([512, 256]));
    writeFileSync(join(f.artDir, 'shot-1.png'), png([1290, 1290]));
    const r = run(f);
    hasFail(r, /\$\.iconURL|\$\.apps\[0\]\.iconURL: expected "icon\.png" to be a square PNG of 256 to 1024 px, found 512x256 px/);
    hasFail(r, /screenshotURLs\[0\]: expected "shot-1\.png" to be a portrait PNG of 600 to 2000 px wide .*, found 1290x1290 px/);
  });
  it('fails a version that is not a version name', () => {
    assert.ok(checkSource({ source: fixture().source, assetsDir: '.', version: 'v1.4.0' }).fail[0].includes('without a "v"'));
  });
});

describe('format notes', () => {
  const servers = [];
  const serve = async (body, status = 200) => {
    const requests = [];
    const server = createServer((req, res) => {
      requests.push({ url: req.url, agent: req.headers['user-agent'], keys: Object.keys(req.headers).sort() });
      res.writeHead(status, { 'content-type': 'text/plain' });
      res.end(body);
    });
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    servers.push(server);
    return { url: `http://127.0.0.1:${server.address().port}/notes`, requests };
  };
  after(() => servers.forEach((s) => s.close()));
  const copy = (text) => {
    const file = join(mkdtempSync(join(tmpdir(), 'golpo-notes-')), 'schema', 'notes.txt');
    mkdirSync(dirname(file), { recursive: true });
    if (text !== undefined) writeFileSync(file, text);
    return file;
  };

  it('is quiet when the published notes equal the copy (line ends and trailing blanks do not count)', async () => {
    const s = await serve('Format v2  \r\nfields\r\n');
    const r = await checkNotes({ url: s.url, copyFile: copy('Format v2\nfields\n') });
    assert.deepEqual(r.warn, []);
    assert.equal(r.ok.length, 1);
  });
  it('warns, with both digests, when the published notes differ', async () => {
    const s = await serve('Format v3 changed');
    const r = await checkNotes({ url: s.url, copyFile: copy('Format v2') });
    assert.equal(r.warn.length, 1);
    assert.match(r.warn[0], /^format notes: expected the text of .* \(9 characters, SHA-256 [0-9a-f]{64}\), found http:\/\/127\.0\.0\.1:\d+\/notes with 17 characters, SHA-256 [0-9a-f]{64}/);
  });
  it('warns, never fails, when the notes are not reachable', async () => {
    const s = await serve('x');
    const dead = s.url.replace(/:\d+/, ':1');
    const r = await checkNotes({ url: dead, copyFile: copy('x'), timeoutMs: 2000 });
    assert.match(r.warn[0], /^format notes: notice, not checked: http:\/\/127\.0\.0\.1:1\/notes is not reachable \(.+\)/);
  });
  it('treats an error status as not reachable', async () => {
    const s = await serve('gone', 503);
    const r = await checkNotes({ url: s.url, copyFile: copy('gone') });
    assert.match(r.warn[0], /not reachable \(HTTP 503\)/);
  });
  it('gives up after the timeout', async () => {
    const server = createServer(() => {});
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    servers.push(server);
    server.closeAllConnections?.();
    const started = Date.now();
    const r = await checkNotes({ url: `http://127.0.0.1:${server.address().port}/`, copyFile: copy('x'), timeoutMs: 300 });
    assert.ok(Date.now() - started < 5000);
    assert.match(r.warn[0], /no answer within 300 ms/);
  });
  it('warns when there is no copy to compare with', async () => {
    const s = await serve('x');
    const r = await checkNotes({ url: s.url, copyFile: copy(undefined) });
    assert.match(r.warn[0], /expected a copy in .*, found none/);
  });
  it('sends a generic client name and no cookie, token or project data', async () => {
    const s = await serve('x');
    await checkNotes({ url: s.url, copyFile: copy('x') });
    assert.equal(s.requests[0].agent, CLIENT_NAME);
    assert.deepEqual(s.requests[0].keys.filter((k) => /cookie|authorization|referer|from/.test(k)), []);
  });
  it('normalizes notes the same way for the copy and the page', () => {
    assert.equal(normalizeNotes('\n a  \r\n b\t\n\n'), 'a\n b');
  });
});

describe('command line', () => {
  const cli = (args) => spawnSync(process.execPath, [script, ...args], { encoding: 'utf8' });
  it('exits 0 for a good source and prints each check', () => {
    const f = fixture();
    const r = cli(['--source', f.sourceFile, '--assets', f.assets, '--version', '1.4.0', '--art', f.artDir]);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /ok    checksum: golpo-open-1\.4\.0\.ipa is listed in SHA256SUMS/);
  });
  it('exits 1 for a size mismatch and names the field', () => {
    const f = fixture({ source: (s) => { entry(s).size = 5; } });
    const r = cli(['--source', f.sourceFile, '--assets', f.assets, '--version', '1.4.0', '--art', f.artDir]);
    assert.equal(r.status, 1);
    assert.match(r.stdout, /FAIL  \$\.apps\[0\]\.versions\[0\]\.size: expected 27 .*found 5/);
  });
  it('exits 1 and says so when the source file is missing', () => {
    const f = fixture();
    const r = cli(['--source', join(f.dir, 'nope.json'), '--assets', f.assets, '--version', '1.4.0']);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /FAIL  source: expected a JSON file at .*nope\.json, found no file/);
  });
  it('exits 2 on bad usage', () => {
    assert.equal(cli(['--source']).status, 2);
    assert.equal(cli([]).status, 2);
  });
  it('warns on changed notes and still exits 0; an unreachable page is a notice and exit 0', async () => {
    const f = fixture();
    const server = createServer((_req, res) => res.end('new notes'));
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    const notes = join(f.dir, 'notes.txt');
    writeFileSync(notes, 'old notes');
    const url = `http://127.0.0.1:${server.address().port}/`;
    const lines = [];
    const sink = { write: (t) => lines.push(t) };
    const args = ['--source', f.sourceFile, '--assets', f.assets, '--version', '1.4.0', '--art', f.artDir, '--notes-copy', notes];
    const changed = await main([...args, '--notes-url', url], { out: sink, err: sink });
    assert.equal(changed, 0);
    assert.match(lines.join(''), /WARN  format notes: expected the text of/);
    server.close();
    lines.length = 0;
    const gone = await main([...args, '--notes-url', url, '--timeout', '2000'], { out: sink, err: sink });
    assert.equal(gone, 0);
    assert.match(lines.join(''), /WARN  format notes: notice, not checked: .* is not reachable/);
  });
  it('record-notes writes the copy from the page and warns about nothing afterwards', async () => {
    const f = fixture();
    const server = createServer((_req, res) => res.end('the notes\r\n'));
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    const url = `http://127.0.0.1:${server.address().port}/`;
    const notes = join(f.dir, 'schema', 'notes.txt');
    const sink = { write: () => {} };
    assert.equal(await main(['record-notes', '--notes-url', url, '--notes-copy', notes], { out: sink, err: sink }), 0);
    assert.equal(readFileSync(notes, 'utf8'), 'the notes\n');
    const r = await checkNotes({ url, copyFile: notes });
    assert.deepEqual(r.warn, []);
    server.close();
  });
});

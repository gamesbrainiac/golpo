// path-scan.mjs (task 4.6): the search INSIDE artefacts for the user name and the paths of a machine.
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, describe, it } from 'node:test';
import { zipEntries } from '../ipa-zip.mjs';
import { main, needles, scanArtefacts } from '../path-scan.mjs';

const dirs = [];
const temp = () => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-scan-'));
  dirs.push(dir);
  return dir;
};
after(() => dirs.forEach((d) => rmSync(d, { recursive: true, force: true })));

const file = (mode = 0o644) => (path, text) => ({ path, mode: 0o100000 | mode, data: Buffer.isBuffer(text) ? text : Buffer.from(text) });
const entry = file();
// made-up names, never the account that runs the tests
const list = needles({ user: 'jdoe', home: '/Users/jdoe', roots: ['/Users/jdoe/Code/golpo'] });
const labels = (r) => r.found.map((f) => f.found);

describe('path-scan', () => {
  it('finds a user name or path in a plain file, a folder walk and a link', () => {
    const dir = temp();
    mkdirSync(join(dir, 'a/b'), { recursive: true });
    writeFileSync(join(dir, 'a/b/lib.so'), Buffer.concat([Buffer.from([0, 1, 2]), Buffer.from('/Users/jdoe/Code/golpo/app/lib/main.dart'), Buffer.from([0])]));
    writeFileSync(join(dir, 'clean.txt'), 'nothing here');
    symlinkSync('/Users/jdoe/elsewhere', join(dir, 'link'));
    const r = scanArtefacts([dir], list);
    assert.ok(r.found.some((f) => f.where.endsWith('a/b/lib.so')));
    assert.ok(r.found.some((f) => f.where.endsWith('link (link)')));
    assert.ok(!r.found.some((f) => f.where.endsWith('clean.txt')));
  });

  it('looks inside a deflated entry of a zip, and inside a zip within a zip within a zip', () => {
    const dir = temp();
    const secret = 'built in /Users/jdoe/Code/golpo/app'.repeat(20);
    const inner = zipEntries([entry('lib/arm64-v8a/libapp.so', secret)]);
    const middle = zipEntries([entry('assets/nested.jar', inner), entry('x.txt', 'fine')]);
    const apk = zipEntries([entry('base/payload.zip', middle), entry('classes.dex', 'dex')]);
    writeFileSync(join(dir, 'app.apk'), apk);
    // the text is compressed on disk: a plain search of the file cannot see it
    assert.equal(apk.includes('/Users/jdoe'), false);
    const r = scanArtefacts([join(dir, 'app.apk')], list);
    assert.ok(r.found.length > 0, JSON.stringify(r));
    assert.match(r.found[0].where, /^app\.apk!/);
  });

  it('looks into the file names of an archive', () => {
    const dir = temp();
    writeFileSync(join(dir, 'a.ipa'), zipEntries([entry('Payload/Runner.app/jdoe-notes.txt', 'x')]));
    const r = scanArtefacts([join(dir, 'a.ipa')], list);
    assert.ok(labels(r).some((l) => l.includes('in a file name')));
  });

  it('matches the user name as it is spelled, as a word, so an application id that merely contains it and an author\'s capitalised name are no hit', () => {
    const dir = temp();
    writeFileSync(join(dir, 'ok.bin'), 'me.jdoeis.golpo and xjdoe and jdoe2 and Copyright (c) 2026 Jdoe Smith');
    writeFileSync(join(dir, 'bad.bin'), 'built by jdoe on a Mac');
    const r = scanArtefacts([dir], list);
    assert.deepEqual(r.found.map((f) => f.where.split('/').at(-1)), ['bad.bin']);
    assert.match(r.found[0].sample, /built by jdoe on a Mac/);
  });

  it('says so when an archive cannot be read, and the command line exits 1', () => {
    const dir = temp();
    const good = zipEntries([entry('a.txt', 'abc'.repeat(100))]);
    const broken = Buffer.from(good);
    broken.writeUInt32LE(0x12345678, broken.length - 22 + 16); // the directory offset points nowhere
    writeFileSync(join(dir, 'broken.zip'), broken);
    const r = scanArtefacts([join(dir, 'broken.zip')], list);
    assert.equal(r.unreadable.length, 1);
    assert.notEqual(main([join(dir, 'broken.zip')]), 0);
  });

  it('passes a clean folder and counts what it read', () => {
    const dir = temp();
    writeFileSync(join(dir, 'a.apk'), zipEntries([entry('classes.dex', 'dex dex dex')]));
    const r = scanArtefacts([dir], list);
    assert.deepEqual([r.found, r.unreadable, r.files], [[], [], 1]);
  });
});

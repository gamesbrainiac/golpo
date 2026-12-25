// The key guard of the provider route recognises the key in every form (DBR-408): unit cases and a provider that
// tries each form against archive.org, in a header, the URL, a text body and an error message.
import { Buffer } from 'node:buffer';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type HarnessEngine, loadFixtureDir, MockClock, MockHost, parseFixtureFile, type PluginFault } from '@golpoaudio/plugin-sdk';
import { containsKey, keyForms } from '../src/debrid/key-forms.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const KEYS = ['TEST-KEY', 'te st+key/é=1'];

const b64 = (key: string) => Buffer.from(key).toString('base64');
const forms = (key: string): Record<string, string> => ({
  raw: key,
  percent: encodeURIComponent(key),
  'percent lower': encodeURIComponent(key).toLowerCase(),
  form: encodeURIComponent(key).replace(/%20/g, '+'),
  base64: b64(key),
  'base64 unpadded': b64(key).replace(/=+$/, ''),
  base64url: b64(key).replace(/\+/g, '-').replace(/\//g, '_'),
  hex: Buffer.from(key).toString('hex'),
  HEX: Buffer.from(key).toString('hex').toUpperCase(),
  'base64 after a prefix': b64('user:' + key),
  'base64 after one byte': b64('u' + key),
  'base64 after two bytes': b64('us' + key + 'tail'),
});

describe('keyForms', () => {
  for (const key of KEYS) {
    for (const [name, form] of Object.entries(forms(key))) {
      it(`finds ${JSON.stringify(key)} as ${name}`, () => {
        expect(containsKey(`x ${form} y`, key)).toBe(true);
      });
    }
  }
  it('finds nothing in unrelated text and has no forms for an empty key', () => {
    expect(containsKey('Bearer something-else https://archive.org/download/x?y=1', 'TEST-KEY')).toBe(false);
    expect(keyForms('')).toEqual([]);
    expect(containsKey('anything', '')).toBe(false);
  });
});

const TORRENT = Buffer.from('d8:announce3:foo4:infod6:lengthi5e4:name1:x12:piece lengthi16e6:pieces20:AAAAAAAAAAAAAAAAAAAAee');
const torrent = parseFixtureFile(
  JSON.stringify({
    format: 1,
    fixtures: [
      {
        request: { method: 'GET', url: 'https://archive.org/download/secret_garden_librivox/secret_garden_librivox_archive.torrent' },
        response: { status: 200, body: { base64: TORRENT.toString('base64') } },
      },
    ],
  }),
  'torrent',
);

let bundle = '';
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'test/support/probe-entry.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

describe('the route refuses a form of the key sent to another host, or put in a message', () => {
  for (const key of KEYS) {
    for (const [name, form] of Object.entries(forms(key))) {
      for (const place of ['header', 'url', 'body', 'message']) {
        it(`${name} of ${JSON.stringify(key)} in the ${place}`, async () => {
          const fixtures = [...loadFixtureDir(join(DIR, 'fixtures')), ...torrent];
          const host = new MockHost({ manifest: MANIFEST, clock: new MockClock(), fixtures, settings: { downloadRoute: 'torbox', torboxApiKey: key } });
          await host.storage.set('test.probe', { place, value: form });
          const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
          open.push(engine);
          const error = await engine.call('getDownload', ['56']).then(
            () => undefined,
            (e: unknown) => e as PluginFault,
          );
          expect(error?.thrown?.code).toBe('network');
          expect(error?.message).not.toContain(form);
          expect(error?.message).toMatch(place === 'message' ? /TorBox request failed/ : /may only go to the provider/);
          const sent = host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0]));
          expect(sent.filter((u) => u.startsWith('https://archive.org/probe'))).toEqual([]);
        });
      }
    }
  }
});

import { Given, When, Then } from '@cucumber/cucumber';
import { cpSync, mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { PLUGIN_DIR, lv } from '../support/librivox.js';

// Steps of the @plugin-librivox-debrid scenarios (task DBR-401). Every step here is a stub that
// fails with "pending (<task>)": the implementing tasks of add-librivox-debrid (DBR-402 to DBR-408)
// replace the stub of each step they need with a real one that drives the LibriVox plugin through
// the plugin SDK harness, and remove the @wip tags of their scenarios. The Given "the LibriVox
// plugin is loaded on the harness" is shared with the LibriVox plugin's own steps. Cucumber
// matches a step by its text whatever its keyword, so each text is registered once.

const pending = (task, what) => {
  throw new Error(`pending (${task}): ${what}`);
};
const stub = (task, text) => {
  const pattern = new RegExp(`^${text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`);
  Given(pattern, () => pending(task, text));
};

stub('DBR-405', 'the download route is "torbox" and the TorBox API key is set');
stub('DBR-405', 'TorBox answers 401 with "BAD_TOKEN"');
stub('DBR-405', 'getDownload rejects with "auth-required" and the message "TorBox did not accept the API key"');
stub('DBR-406', 'the download route is "premiumize" and the Premiumize API key is set');
stub('DBR-406', 'Premiumize answers status "error" with code "authentication_failed"');
stub('DBR-406', 'getDownload rejects with "auth-required" and the message "Premiumize did not accept the API key"');
stub('DBR-406', 'Premiumize answers status "error" with code "account_limit_reached"');
stub('DBR-406', 'getDownload rejects with "not-entitled" and a message that says the Premiumize account limit is reached');
stub('DBR-405', 'TorBox answers 429 with "Retry-After: 45"');
stub('DBR-405', 'getDownload rejects with "rate-limited" and retryAfterSeconds 45');
stub('DBR-404', 'the provider\'s API cannot be reached');
stub('DBR-404', 'getDownload rejects with the host\'s "network" error, unchanged');
stub('DBR-408', 'the plugin\'s tests run the TorBox and Premiumize flows on the fixtures');
stub('DBR-408', 'they pass with no network access');
stub('DBR-406', 'a Premiumize download runs from getDownload to a verified file');
stub('DBR-406', 'no request to a CDN host carries the key in its URL or headers');
stub('DBR-405', 'a TorBox download runs from getDownload to a verified file');
stub('DBR-405', 'every request that carries the key goes to api.torbox.app or a host under tb-cdn.st');
stub('DBR-405', 'the download route is "torbox" and the provider has the item ready');
stub('DBR-405', 'the host calls getDownload for a 12-section recording');
stub('DBR-405', 'no file URL is on api.torbox.app');
stub('DBR-404', 'the plugin fetches archive.org metadata or the torrent file during a provider download');
stub('DBR-404', 'that request carries no Authorization header and no key');
stub('DBR-404', 'TorBox answers 500 to every request');
stub('DBR-404', 'getDownload rejects with "network" and the plugin makes no request for archive.org file URLs');
stub('DBR-404', 'the download route is "torbox" and the provider\'s transfer is at 42%');
stub('DBR-404', 'getDownload rejects with "rate-limited" and retryAfterSeconds 30');
stub('DBR-404', 'the message contains "42%"');
stub('DBR-405', 'the download route is "torbox" and TorBox reports download_finished true and download_present false');
stub('DBR-404', 'the download route is "torbox" and the provider reports the transfer as failed');
stub('DBR-404', 'getDownload rejects with "network" and the message "TorBox could not fetch this recording"');
stub('DBR-404', 'the stored provider id is removed');
stub('DBR-405', 'every file URL is on a declared CDN host, expiresAt is set and no file has headers');
stub('DBR-405', 'with Premiumize no URL contains the key');
stub('DBR-404', 'the host refreshes the descriptor after expiresAt');
stub('DBR-404', 'the plugin asks the provider for fresh links and returns the same files with new URLs');
stub('DBR-404', 'the download route is "torbox" and TorBox returns a link on "nexus-7.xyz.tb-cdn.st"');
stub('DBR-404', 'getDownload rejects with "not-entitled" and the message "This TorBox download server is not on the plugin\'s list yet: nexus-7.xyz.tb-cdn.st"');
stub('DBR-404', 'the activity log has one warn entry with the host name and no query');
stub('DBR-404', 'no descriptor is returned');
stub('DBR-407', 'the download route is "torbox" and a flow runs from add to ready');
stub('DBR-407', 'the flow has finished');
stub('DBR-407', 'no host.storage key or value written by the plugin contains the key or a download link');
stub('DBR-404', 'the user never opens the plugin settings and the host calls getDownload for a 12-section recording');
stub('DBR-404', 'the descriptor holds archive.org URLs exactly as before this change');
stub('DBR-404', 'the download route is "torbox" and no API key is set');
stub('DBR-404', 'getDownload rejects with "auth-required" and the message "No TorBox API key is set"');
stub('DBR-404', 'no request is made and the book screen offers "Plugin settings"');
stub('DBR-404', 'the download route is "premiumize" and only the TorBox API key is set');
stub('DBR-404', 'getDownload rejects with "auth-required" and the message "No Premiumize API key is set"');
stub('DBR-404', 'no request goes to TorBox');
stub('DBR-404', 'the download route is "direct"');
stub('DBR-404', 'each descriptor file carries its archive size and no checksum');
stub('DBR-405', 'the descriptor lists the same 64 kbps files, in the same order, with the same sizes as the direct descriptor and only the URLs differ');
stub('DBR-404', 'the provider lists a chosen file with a size different from the archive metadata');
stub('DBR-404', 'getDownload rejects with "network" and the message "TorBox\'s copy does not match archive.org"');
stub('DBR-404', 'a chosen file is missing from the provider\'s file list');
stub('DBR-404', 'getDownload rejects with "not-entitled" and a message naming the missing file');
stub('DBR-406', 'the download route is "premiumize" and the provider has the item ready');
stub('DBR-406', 'a descriptor is returned in this call and no torrent is uploaded');
stub('DBR-405', 'the download route is "torbox" and the provider has never seen the item');
stub('DBR-405', 'the archive\'s torrent is uploaded once and the provider\'s id is stored under the item identifier');
stub('DBR-404', 'the download route is "torbox" and the provider id is stored and its transfer is still running');
stub('DBR-404', 'the plugin only reads the status and adds nothing');
stub('DBR-404', 'the download route is "torbox" and the stored provider id is unknown to the provider');
stub('DBR-404', 'the plugin forgets the stored id and goes through the add step again in the same call');

// ---------------------------------------------------------------- recorded fixtures (DBR-402)
// The scrub rules live in the plugin's test/support/fixture-scrub.mjs, shared with its vitest file.

const scrub = () => import(join(PLUGIN_DIR, 'test/support/fixture-scrub.mjs'));
const FIXTURES = () => join(PLUGIN_DIR, 'fixtures', 'debrid');

When(/^a fixture file contains a TorBox download link with a real-looking token$/, async function () {
  // A temp copy of the debrid fixtures plus one planted file; the committed fixtures stay clean.
  const dir = mkdtempSync(join(tmpdir(), 'debrid-fixtures-'));
  cpSync(FIXTURES(), dir, { recursive: true });
  const planted = 'abcdefghijklmnopqrstuvwxyz0123456789';
  writeFileSync(
    join(dir, 'planted-link.json'),
    JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: 'https://api.torbox.app/v1/api/user/me' }, response: { status: 200, body: { json: { data: `https://nexus-1.weur.tb-cdn.st/dl/x/f.mp3?token=${planted}` } } } }] }),
  );
  this.fixtureDir = dir;
  this.problems = (await scrub()).checkFixtureDir(dir);
});

Then(/^the fixture check fails and names the file$/, function () {
  assert.ok(this.problems.length > 0, 'the fixture check did not fail');
  assert.deepEqual([...new Set(this.problems.map((p) => p.file))], ['planted-link.json']);
});

When(/^every TorBox link in the fixtures carries "token=TEST-KEY"$/, async function () {
  const { readdirSync, readFileSync } = await import('node:fs');
  const all = readdirSync(FIXTURES())
    .filter((f) => f.endsWith('.json'))
    .map((f) => readFileSync(join(FIXTURES(), f), 'utf8'))
    .join('\n');
  const links = [...all.matchAll(/https:\/\/[^"]*tb-cdn\.st[^"]*/g)].map((m) => m[0]);
  assert.ok(links.length > 0, 'no TorBox link in the fixtures');
  for (const link of links) assert.match(link, /\?token=TEST-KEY$/);
  this.problems = (await scrub()).checkFixtureDir(FIXTURES());
});

Then(/^the fixture check passes$/, function () {
  assert.deepEqual(this.problems, []);
});

// ---------------------------------------------------------------- settings (DBR-403)
// The app's settings screen shows one row per manifest setting, in manifest order: an enum by the
// label of its current option, a secret as "Set" or "Not set" (design D1). A fresh install holds
// the defaults, so the rows come from the loaded plugin's own manifest.

When(/^the user opens the LibriVox detail screen$/, function () {
  const settings = lv(this).manifest.settings ?? [];
  this.settingsRows = settings.map((s) => {
    const shown = s.type === 'secret' ? 'Not set' : s.options.find((o) => o.value === s.default).label;
    return `${s.label}: ${shown}`;
  });
});

Then(
  /^the settings rows read "Download from: LibriVox \(archive\.org\)", "TorBox API key: Not set" and "Premiumize API key: Not set"$/,
  function () {
    assert.deepEqual(this.settingsRows, ['Download from: LibriVox (archive.org)', 'TorBox API key: Not set', 'Premiumize API key: Not set']);
  },
);

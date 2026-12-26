// docs/installing-open.md must say what the tools do (add-open-distribution task 2.12): the asset names, the updater
// patterns, the signature command, the checksum commands that `make docs-check` runs; and it must never show a value
// that looks like a real key or fingerprint. The commands themselves are run by `make docs-check`, not here.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';
import { ABIS, OPTIONAL_LISTED, SUMS_NAME, UNLISTED, apkNames, assetName, ipaName } from '../assets.mjs';
import { verifyCommand } from '../release-signature.mjs';

const doc = readFileSync(join(dirname(fileURLToPath(import.meta.url)), '../../../docs/installing-open.md'), 'utf8');
const EXAMPLE = '1.4.0';
const VERSION_WORDS = /v?\d+\.\d+\.\d+(-rc\.\d+)?/g;
const normal = (line) => line.replace(VERSION_WORDS, 'VERSION');

/** The fenced blocks: { note, lines }. */
function blocks() {
  const out = [];
  let current = null;
  for (const line of doc.split('\n')) {
    const open = /^```(\w+)?(?: (\S+))?$/.exec(line);
    if (!current && open) current = { lang: open[1], note: open[2], lines: [] };
    else if (current && line === '```') {
      out.push(current);
      current = null;
    } else if (current) current.lines.push(line);
  }
  return out;
}
const shell = () => blocks().filter((b) => b.lang === 'sh');
const checkedLines = () => shell().filter((b) => b.note !== 'no-check').flatMap((b) => b.lines).map(normal);

describe('asset names', () => {
  it('the file table names the four real APKs', () => {
    for (const abi of ABIS) assert.ok(doc.includes(`\`${assetName(EXAMPLE, abi)}\``), abi);
  });
  it('names the files that come with a release', () => {
    for (const n of [SUMS_NAME, `${SUMS_NAME}.sig`, 'golpo-release.pub', 'provenance.json']) assert.ok(doc.includes(`\`${n}\``), n);
  });
});

describe('the updater patterns', () => {
  const rows = [...doc.matchAll(/^\| (\S+) \| `(\^golpo-open-[^`]+)` \|$/gm)].map((m) => ({ abi: m[1], pattern: new RegExp(m[2]) }));
  it('has one pattern for each ABI', () => assert.deepEqual(rows.map((r) => r.abi).sort(), [...ABIS].sort()));
  for (const version of ['1.4.0', '1.5.0-rc.1', '10.20.30']) {
    it(`each selects exactly its own APK among the assets of a release (${version})`, () => {
      const all = [...apkNames(version), ipaName(version), SUMS_NAME, ...UNLISTED, ...OPTIONAL_LISTED];
      for (const { abi, pattern } of rows) assert.deepEqual(all.filter((n) => pattern.test(n)), [assetName(version, abi)], abi);
    });
  }
});

describe('the commands', () => {
  it('the signature command is the one verifyCommand makes', () => {
    assert.ok(doc.includes(verifyCommand(`v${EXAMPLE}`, SUMS_NAME)));
  });
  it('every checksum and signature command of the guide is one that make docs-check runs', () => {
    const run = new Set(checkedLines());
    const shown = shell().filter((b) => b.note === 'no-check').flatMap((b) => b.lines).filter((l) => /shasum -a 256 -c|ssh-keygen -Y verify/.test(l));
    assert.equal(shown.length, 2, 'the macOS checksum command and the signature command');
    for (const line of shown) assert.ok(run.has(normal(line)), `not run by make docs-check: ${line}`);
  });
  it('the Linux and Windows commands are marked no-check', () => {
    for (const b of shell()) {
      if (b.lines.some((l) => /sha256sum -c|Get-FileHash|apksigner/.test(l))) assert.equal(b.note, 'no-check', b.lines.join('\n'));
    }
  });
});

describe('nothing invented, nothing internal', () => {
  it('shows the two placeholders for the public key and the fingerprint', () => {
    assert.match(doc, /<<PUBLIC KEY NOT PUBLISHED YET/);
    assert.match(doc, /<<FINGERPRINT NOT PUBLISHED YET/);
    assert.match(doc, /tools\/release\/golpo-release\.pub/);
    assert.match(doc, /tools\/release\/signing-fingerprint\.txt/);
  });
  it('holds no key line and no fingerprint that looks real', () => {
    assert.doesNotMatch(doc, /ssh-ed25519\s+AAAA/);
    assert.doesNotMatch(doc, /\b[0-9a-fA-F]{64}\b/);
    assert.doesNotMatch(doc, /\b([0-9A-F]{2}:){15,}[0-9A-F]{2}\b/);
  });
  it('says at the top that there is no release yet', () => {
    assert.match(doc.split('\n').slice(0, 12).join('\n'), /there is no release yet/i);
  });
  it('has no ticket number and does not tell anyone to turn Play Protect off', () => {
    assert.doesNotMatch(doc, /\b(?!SHA-)[A-Z]{2,5}-\d{2,5}\b/);
    assert.doesNotMatch(doc, /(?<!not )(turn|switch) (play protect )?off.{0,20}play protect/i);
    assert.match(doc, /Do not\s+switch Play Protect off/);
  });
});

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';
import { MAX_VERSION_CODE, VersionError, computeReleaseVersion, computeVersion } from '../version.mjs';

const script = join(dirname(fileURLToPath(import.meta.url)), '..', 'version.mjs');
const cli = (...args) => {
  const r = spawnSync(process.execPath, [script, ...args], { encoding: 'utf8' });
  return { code: r.status, out: r.stdout, err: r.stderr };
};
const ledger = (names) => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-ledger-'));
  for (const n of names) mkdirSync(join(dir, n, 'x'), { recursive: true });
  return dir;
};

describe('mapping', () => {
  it('stable tags', () => {
    assert.deepEqual(computeVersion('v1.4.0'), { name: '1.4.0', code: 1_040_099, prerelease: false });
    assert.deepEqual(computeVersion('v0.1.0'), { name: '0.1.0', code: 10_099, prerelease: false });
    assert.equal(computeVersion('v2.13.7').code, 2_130_799);
    assert.equal(computeVersion('v0.0.0').code, 99);
  });
  it('release candidates sort below their stable release', () => {
    assert.deepEqual(computeVersion('v1.5.0-rc.1'), { name: '1.5.0-rc.1', code: 1_050_001, prerelease: true });
    assert.equal(computeVersion('v0.2.0-rc.98').code, 20_098);
    assert.ok(computeVersion('v1.5.0-rc.98').code < computeVersion('v1.5.0').code);
  });
  it('the largest code is accepted', () => {
    assert.equal(computeVersion('v2099.99.99').code, 2_099_999_999);
    assert.throws(() => computeVersion('v2100.0.0-rc.1'), /exceeds/);
  });
});

describe('rejected tags', () => {
  const bad = {
    'empty': '',
    'whitespace only': ' ',
    'leading space': ' v1.4.0',
    'trailing space': 'v1.4.0 ',
    'trailing newline': 'v1.4.0\n',
    'inner space': 'v1.4. 0',
    'missing v': '1.4.0',
    'upper-case V': 'V1.4.0',
    'release-1.4': 'release-1.4',
    'two parts': 'v1.4',
    'four parts': 'v1.4.0.1',
    'one part': 'v1',
    'leading zero major': 'v01.4.0',
    'leading zero minor': 'v1.04.0',
    'leading zero patch': 'v1.4.00',
    'leading zero rc': 'v1.4.0-rc.01',
    'beta suffix': 'v1.4.0-beta.1',
    'alpha suffix': 'v1.4.0-alpha',
    'rc without number': 'v1.4.0-rc',
    'rc dot only': 'v1.4.0-rc.',
    'rc zero': 'v1.4.0-rc.0',
    'rc 99': 'v1.4.0-rc.99',
    'two rc parts': 'v1.4.0-rc.1.2',
    'build metadata': 'v1.4.0+build5',
    'rc plus build': 'v1.4.0-rc.1+b',
    'negative': 'v-1.4.0',
    'letters': 'v1.x.0',
    'minor 100': 'v1.100.0',
    'patch 100': 'v1.0.100',
    'major 2100 overflows': 'v2100.0.0',
    'huge major': 'v99999999999999999999.0.0',
    'huge major rc': 'v10000.0.0-rc.1',
    'unicode digit': 'v1.٤.0',
  };
  for (const [label, tag] of Object.entries(bad)) {
    it(label, () => {
      assert.throws(() => computeVersion(tag), VersionError);
      const r = cli(tag);
      assert.equal(r.code, 1);
      assert.match(r.err, /^version: [^\n]+\n$/);
      assert.equal(r.out, '');
    });
  }
  it('non-string input', () => {
    assert.throws(() => computeVersion(undefined), VersionError);
    assert.throws(() => computeVersion(140), VersionError);
  });
});

describe('ledger', () => {
  it('accepts a code above every entry, withdrawn versions included', () => {
    const dir = ledger(['1.3.0', '1.4.0', '1.4.1-rc.1']);
    assert.equal(computeReleaseVersion('v1.4.1', { ledgerDir: dir }).code, 1_040_199);
    rmSync(dir, { recursive: true });
  });
  it('accepts anything on an empty ledger', () => {
    const dir = ledger([]);
    assert.equal(computeReleaseVersion('v0.1.0-rc.1', { ledgerDir: dir }).code, 10_001);
    rmSync(dir, { recursive: true });
  });
  it('rejects the same code, a lower code and a withdrawn version', () => {
    const dir = ledger(['1.4.0', '1.2.0']);
    for (const tag of ['v1.4.0', 'v1.3.9', 'v1.4.0-rc.2', 'v0.9.0']) {
      assert.throws(() => computeReleaseVersion(tag, { ledgerDir: dir }), /not greater than the highest released code 1040099/);
    }
    assert.equal(cli('v1.3.9', '--ledger', dir).code, 1);
    rmSync(dir, { recursive: true });
  });
  it('a release candidate after its stable release is rejected, a later rc of a new version is not', () => {
    const dir = ledger(['1.4.0']);
    assert.throws(() => computeReleaseVersion('v1.4.0-rc.5', { ledgerDir: dir }));
    assert.equal(computeReleaseVersion('v1.5.0-rc.1', { ledgerDir: dir }).code, 1_050_001);
    rmSync(dir, { recursive: true });
  });
  it('rejects a malformed ledger entry and a missing ledger', () => {
    const dir = ledger(['v1.4.0']);
    assert.throws(() => computeReleaseVersion('v2.0.0', { ledgerDir: dir }), /ledger entry/);
    assert.throws(() => computeReleaseVersion('v2.0.0', { ledgerDir: join(dir, 'nope') }), /not a directory/);
    rmSync(dir, { recursive: true });
  });
  it('ignores plain files and dotfiles', () => {
    const dir = ledger(['1.0.0']);
    writeFileSync(join(dir, 'README.md'), 'x');
    mkdirSync(join(dir, '.git'));
    assert.equal(computeReleaseVersion('v1.0.1', { ledgerDir: dir }).code, 1_000_199);
    rmSync(dir, { recursive: true });
  });
});

describe('cli', () => {
  it('prints name and code, or one field, or json', () => {
    assert.deepEqual(cli('v1.4.0'), { code: 0, out: '1.4.0 1040099\n', err: '' });
    assert.equal(cli('v1.4.0', '--name').out, '1.4.0\n');
    assert.equal(cli('v1.5.0-rc.1', '--code').out, '1050001\n');
    assert.deepEqual(JSON.parse(cli('v1.4.0', '--json').out), { name: '1.4.0', code: 1_040_099, prerelease: false });
  });
  it('is deterministic and does not depend on the flavour environment', () => {
    const run = (flavour) => spawnSync(process.execPath, [script, 'v1.4.0'], { encoding: 'utf8', env: { ...process.env, GOLPO_FLAVOUR: flavour } }).stdout;
    assert.equal(run('store'), run('open'));
  });
  it('exits 2 on bad usage', () => {
    assert.equal(cli().code, 2);
    assert.equal(cli('v1.4.0', 'v1.4.1').code, 2);
    assert.equal(cli('v1.4.0', '--bogus').code, 2);
    assert.equal(cli('v1.4.0', '--ledger').code, 2);
  });
});

describe('ordering property', () => {
  // Deterministic pseudo-random generator so a failure reproduces.
  let seed = 20261225;
  const rnd = (n) => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed % n;
  };
  const gen = () => {
    const major = rnd(2100);
    const minor = rnd(100);
    const patch = rnd(100);
    const rc = rnd(3) === 0 ? 0 : 1 + rnd(98);
    return { major, minor, patch, rc, tag: `v${major}.${minor}.${patch}${rc ? `-rc.${rc}` : ''}` };
  };
  // Tag order: by major, minor, patch, then rc before stable (rc 0 means stable, ranks last).
  const rank = (t) => [t.major, t.minor, t.patch, t.rc === 0 ? 99 : t.rc];
  const cmp = (a, b) => {
    const [x, y] = [rank(a), rank(b)];
    for (let i = 0; i < 4; i++) if (x[i] !== y[i]) return x[i] - y[i];
    return 0;
  };
  it('the code is strictly increasing with tag order over 20000 generated pairs', () => {
    for (let i = 0; i < 20000; i++) {
      const [a, b] = [gen(), gen()];
      const order = Math.sign(cmp(a, b));
      const ca = computeVersion(a.tag).code;
      const cb = computeVersion(b.tag).code;
      assert.equal(Math.sign(ca - cb), order, `${a.tag} (${ca}) vs ${b.tag} (${cb})`);
      assert.ok(ca > 0 && ca <= MAX_VERSION_CODE);
    }
  });
  it('neighbouring versions are strictly increasing at every boundary', () => {
    const ordered = ['v1.0.0-rc.1', 'v1.0.0-rc.98', 'v1.0.0', 'v1.0.1-rc.1', 'v1.0.99', 'v1.1.0-rc.1', 'v1.99.99', 'v2.0.0-rc.1', 'v2.0.0'];
    const codes = ordered.map((t) => computeVersion(t).code);
    for (let i = 1; i < codes.length; i++) assert.ok(codes[i] > codes[i - 1], `${ordered[i - 1]} < ${ordered[i]}`);
  });
});

// The table shared with the app's update check (app/test/features/updates/release_version_test.dart).
describe('shared version table', async () => {
  const { readFileSync } = await import('node:fs');
  const table = JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), 'version-cases.json'), 'utf8'));
  it('maps every valid tag', () => {
    for (const c of table.valid) {
      assert.deepEqual(computeVersion(c.tag), { name: c.name, code: c.code, prerelease: c.prerelease }, c.tag);
    }
  });
  it('refuses every invalid tag', () => {
    for (const tag of table.invalid) assert.throws(() => computeVersion(tag), VersionError, JSON.stringify(tag));
  });
  it('orders the ascending list strictly by code', () => {
    const codes = table.ascending.map((t) => computeVersion(t).code);
    for (let i = 1; i < codes.length; i++) assert.ok(codes[i - 1] < codes[i], `${table.ascending[i - 1]} < ${table.ascending[i]}`);
  });
});

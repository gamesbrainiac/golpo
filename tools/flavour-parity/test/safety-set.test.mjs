// The safety set of the flavour parity run (tools/flavour-parity/safety-set.mjs; open-store-plugins task 3.5): nothing is
// left out silently, and never because of the edition. The suites themselves run in `make flavour-parity`.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  APP_PATHS, EXCLUDED, FIRST_START, FIRST_START_FILE, FLAVOUR_SPECIFIC, HOST_FILES, HOST_PACKAGE, HOST_WHOLE_DIRS, PART_DESCRIPTIONS,
  EDITION_FREE_PACKAGES, editionReaders, hostDomainScenarios, safetyJobs,
} from '../safety-set.mjs';

const repo = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const compared = Object.values(HOST_FILES).flat();
const excluded = EXCLUDED.flatMap((e) => e.hostFiles);

test('no test may differ between the editions', () => {
  assert.deepEqual(FLAVOUR_SPECIFIC, []);
});

test('no exclusion is about the edition or an install route', () => {
  for (const e of EXCLUDED) {
    assert.ok(e.reason.length > 40 && e.hostFiles.length > 0, e.what);
    assert.doesNotMatch(e.reason, /\b(store|open|edition|flavour|route|sideload\w*)\b/i, e.what);
  }
});

test('every test file of the install, security and trust folders is compared or excluded by name, and none twice', () => {
  for (const dir of Object.values(HOST_WHOLE_DIRS)) {
    for (const f of readdirSync(join(repo, HOST_PACKAGE, dir)).filter((x) => x.endsWith('_test.dart'))) {
      const file = `${dir}/${f}`;
      assert.equal(compared.filter((x) => x === file).length + excluded.filter((x) => x === file).length, 1, file);
    }
  }
  assert.equal(new Set(compared).size, compared.length);
  for (const f of [...compared, ...excluded]) assert.ok(existsSync(join(repo, HOST_PACKAGE, f)), f);
  for (const p of [...APP_PATHS, FIRST_START_FILE]) assert.ok(existsSync(join(repo, 'app', p)), p);
});

test('the tests design D7 names are all compared', () => {
  for (const f of ['trust_pipeline', 'same_id_install', 'link_update_security', 'unpacked_form', 'bundled_route_trust', 'sandbox_escape', 'resource_abuse',
    'network_policy', 'storage_isolation', 'contract_abuse']) assert.ok(compared.includes(`test/security/${f}_test.dart`), f);
  for (const f of ['signature', 'installer', 'update', 'package_fetch', 'manifest_link_fetch', 'manifest_file_source', 'repo_resolver', 'link_updates',
    'unpacked_source', 'unpacked_validation']) assert.ok(compared.includes(`test/install/${f}_test.dart`), f);
  const scenarios = hostDomainScenarios(repo);
  for (const s of ['Unpacked package form: Signed unpacked package', 'Install from a repository address: Repository with one package',
    'Publisher signature and canonical manifest form: Missing signature']) assert.ok(scenarios.includes(s), s);
  assert.equal(new Set(scenarios).size, scenarios.length);
});

test('each edition has its own first-start job, whose required test exists', () => {
  const source = readFileSync(join(repo, 'app', FIRST_START_FILE), 'utf8').replace(/'\s*\n\s*'/g, '');
  const names = [...source.matchAll(/test\(\s*'([^']+)'/g)].map((m) => m[1]);
  const jobs = safetyJobs(repo).filter((j) => j.onlyIn && !j.once);
  assert.deepEqual(jobs.map((j) => [j.onlyIn, j.part]), [['store', 'store-first-start'], ['open', 'open-first-start']]);
  for (const j of jobs) assert.equal(names.filter((n) => FIRST_START[j.onlyIn].mustPass.test(n)).length, 1, `${j.part}: ${names.join(' | ')}`);
  assert.deepEqual(new Set(safetyJobs(repo).map((j) => j.part)), new Set(Object.keys(PART_DESCRIPTIONS)));
});

test('the plugin host and the core read no edition define: a package that does must run its jobs twice', () => {
  for (const pkg of EDITION_FREE_PACKAGES) {
    assert.deepEqual(editionReaders(repo, pkg), [], `${pkg} reads an edition define (GOLPO_FLAVOUR, GOLPO_RELEASES_REPO, GOLPO_STORE_SAFE) `
      + 'or the app\'s flavour constants: the parity run would run its jobs once, which is only right while it reads none. '
      + 'Remove the read, or review the package and take it out of EDITION_FREE_PACKAGES so its jobs run in both flavours.');
  }
});

test('jobs of those packages run once, in the store run, and the app and first-start jobs do not', () => {
  const jobs = safetyJobs(repo);
  for (const j of jobs) {
    const free = EDITION_FREE_PACKAGES.includes(j.dir);
    assert.equal(j.once === true, free, j.part);
    if (free) assert.equal(j.onlyIn, 'store', j.part);
  }
  assert.deepEqual(jobs.filter((j) => j.once).map((j) => j.part), ['plugin-host', 'plugin-host-domain', 'core-acquisition']);
  assert.equal(jobs.find((j) => j.part === 'app').onlyIn, undefined);
});

test('a package that reads an edition define is found by editionReaders; a comment about it is not', () => {
  const tmp = mkdtempSync(join(tmpdir(), 'golpo-edition-'));
  try {
    mkdirSync(join(tmp, 'pkg/lib'), { recursive: true });
    writeFileSync(join(tmp, 'pkg/lib/ok.dart'), '/// GOLPO_FLAVOUR is read by the app only\nconst a = 1;\n');
    assert.deepEqual(editionReaders(tmp, 'pkg'), []);
    writeFileSync(join(tmp, 'pkg/lib/bad.dart'), "const f = String.fromEnvironment('GOLPO_FLAVOUR');\n");
    assert.deepEqual(editionReaders(tmp, 'pkg').map((r) => r.file), ['pkg/lib/bad.dart']);
    writeFileSync(join(tmp, 'pkg/lib/bad.dart'), 'final x = golpoFlavour;\n');
    assert.equal(editionReaders(tmp, 'pkg').length, 1);
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
});

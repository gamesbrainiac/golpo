import { Given, When, Then } from '@cucumber/cucumber';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';

// Steps of features/build-flavours/safety-parity.feature (add-open-distribution task 1.9, OPN-109).
// The flavour is a compile-time constant, so these steps really run the safety set twice, once with the
// store defines and once with the open defines (tools/flavour-parity/parity.mjs, also `make
// flavour-parity`), and then read what each flavour's run observed. The double run happens once per
// cucumber process and is shared by the three scenarios. It is not part of make check (owner
// decision, 2026-12-25), so the scenarios stay @wip there; make flavour-parity is the same run.

const repo = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const FLAVOURS = ['store', 'open'];
const DOUBLE_RUN_TIMEOUT = 60 * 60 * 1000;

let cached = null;
function doubleRun() {
  if (cached) return cached;
  const dir = mkdtempSync(join(tmpdir(), 'golpo-parity-'));
  const json = join(dir, 'parity.json');
  const r = spawnSync('node', [join(repo, 'tools/flavour-parity/parity.mjs'), '--json', json], {
    cwd: repo, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, timeout: DOUBLE_RUN_TIMEOUT,
  });
  const output = (r.stdout ?? '') + (r.stderr ?? '') + (r.error ? String(r.error) : '');
  const result = existsSync(json) ? JSON.parse(readFileSync(json, 'utf8')) : null;
  rmSync(dir, { recursive: true, force: true });
  cached = { exit: r.status, output, result };
  return cached;
}

function parity(world) {
  const run = doubleRun();
  assert.ok(run.result, `the parity runner wrote no result (exit ${run.exit}):\n${run.output.slice(-4000)}`);
  world.parity = run;
  return run.result;
}

/** Every test of `flavour` (all parts) whose file and name match. */
function select(result, flavour, { file, name }) {
  return Object.values(result.tests).flatMap((p) => p[flavour])
    .filter((t) => (!file || t.file.includes(file)) && (!name || name.test(t.name)));
}

/** Asserts that each anchor matched at least one test in every flavour under test, and all passed. */
function assertPassed(world, anchors, what) {
  const result = world.parity.result;
  for (const flavour of world.flavours) {
    for (const anchor of anchors) {
      const tests = select(result, flavour, anchor);
      assert.ok(tests.length > 0, `${what}: no test matching ${anchor.file ?? ''} ${anchor.name ?? ''} ran in the ${flavour} flavour`);
      const bad = tests.filter((t) => t.status !== 'passed');
      assert.deepEqual(bad, [], `${what}: not passed in the ${flavour} flavour`);
    }
  }
}

// The tests that observe each behaviour (file fragment and test-name pattern).
const UNSIGNED_INSTALL = [
  { file: 'app/test/bdd/features/plugin-management/consent_test.dart', name: /^Install consent screen Unverified warning$/ },
  { file: 'app/test/features/plugins/consent_sheet_test.dart', name: /unverified/i },
];
// One observed install per route, through the host and through the Add plugin screen.
const HOST_TESTS = 'packages/golpo_plugin_host/test';
const INSTALL_ROUTES = {
  file: [{ file: `${HOST_TESTS}/install/installer_test.dart` }, { file: 'app/test/bdd/features/plugin-management/add-plugin_test.dart', name: /Unsigned package file in the store edition/ }],
  link: [{ file: `${HOST_TESTS}/install/package_fetch_test.dart` }, { file: 'app/test/features/plugins/install_sources_test.dart' }],
  repository: [{ file: `${HOST_TESTS}/bdd/domain_features_test.dart`, name: /Install from a repository address: Repository with one package/ }, { file: 'app/test/features/plugins/repo_install_test.dart' }],
  manifest: [
    { file: `${HOST_TESTS}/bdd/domain_features_test.dart`, name: /Install from a manifest link$/ },
    { file: 'app/test/features/plugins/manifest_link_install_test.dart' },
    { file: 'app/test/features/plugins/manifest_file_install_test.dart' },
  ],
};
const RISK_TICK = [
  { file: 'app/test/bdd/features/plugin-management/consent_test.dart', name: /^Install consent screen Unverified (account plugin gets a strong )?warning/ },
  { file: 'app/test/features/plugins/consent_sheet_test.dart', name: /until the tick/ },
];
const SPEND = [
  { file: 'packages/golpo_core/test/bdd/domain_features_test.dart', name: /Host-owned confirmation before spending/ },
  { file: 'app/test/bdd/features/book-acquisition/host-owned-confirmation-before-spending-screen_test.dart', name: /Confirmation names everything/ },
  { file: 'app/test/features/plugins/confirm/spend_confirmation_sheet_test.dart' },
  { file: 'packages/golpo_plugin_host/test/gateway/acquire_test.dart' },
];
const NO_SKIP = [
  { file: 'packages/golpo_core/test/bdd/domain_features_test.dart', name: /Confirmation cannot be skipped/ },
  { file: 'app/test/bdd/features/book-acquisition/confirmation-cannot-be-skipped-screen_test.dart', name: /No skip setting exists/ },
];

const LONG = { timeout: DOUBLE_RUN_TIMEOUT + 60_000 };

Given('the open flavour is running', LONG, function () {
  parity(this);
  this.flavours = ['open'];
});

Given('the flavour under test', LONG, function () {
  parity(this);
  this.flavours = FLAVOURS;
});

Given('the safety scenarios run against the store flavour and the open flavour', LONG, function () {
  const result = parity(this);
  for (const [part, c] of Object.entries(result.counts)) {
    for (const flavour of FLAVOURS) assert.ok(c[flavour].total > 0, `${part}: no test ran in the ${flavour} flavour`);
  }
  this.flavours = FLAVOURS;
});

When('an unsigned plugin is installed', function () {
  assertPassed(this, UNSIGNED_INSTALL, 'unsigned plugin install');
});

When('a plugin requests a credit spend', function () {
  assertPassed(this, SPEND, 'credit spend');
});

When('the observable results are compared', function () {
  this.problems = this.parity.result.problems;
});

Then('the full unverified warning is required', function () {
  assertPassed(this, UNSIGNED_INSTALL, 'unverified warning');
});

Then('the risk tick is required', function () {
  assertPassed(this, RISK_TICK, 'risk tick');
});

Then('the host-owned confirmation sheet is shown', function () {
  assertPassed(this, SPEND.slice(0, 3), 'host-owned confirmation');
});

Then('no setting skips the confirmation', function () {
  assertPassed(this, NO_SKIP, 'no skip setting');
});

Then('each safety scenario produces the same result in both flavours', function () {
  assert.deepEqual(this.problems, [], `the flavours differ:\n${this.parity.output.slice(-4000)}`);
  assert.equal(this.parity.exit, 0, 'the parity runner failed');
});

Then('installs from a file, a link, a repository and a manifest are among them', function () {
  for (const [route, anchors] of Object.entries(INSTALL_ROUTES)) assertPassed(this, anchors, `install from a ${route}`);
});

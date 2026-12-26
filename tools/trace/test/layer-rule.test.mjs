// The layer rule end to end: `make trace` (tools/trace/trace.mjs) and tools/bdd/run.mjs both fail on a
// scenario with no layer tag, name its file and line, and pass when a layer comes from the scenario or
// its Feature line. Fixtures are written to a temp root; run.mjs stops at the tag check before any suite runs.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseFeature } from '../parse-feature.mjs';
import { featureTagErrors } from '../../bdd/tags.mjs';

const REPO = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const TRACE = join(REPO, 'tools/trace/trace.mjs');
const RUN = join(REPO, 'tools/bdd/run.mjs');

function fixture(files) {
  const root = mkdtempSync(join(tmpdir(), 'golpo-layer-'));
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(dirname(join(root, path)), { recursive: true });
    writeFileSync(join(root, path), text);
  }
  return root;
}

function runTrace(root) {
  return spawnSync('node', [TRACE, '--root', root], { encoding: 'utf8' });
}

function runBdd(root) {
  return spawnSync('node', [RUN], { encoding: 'utf8', env: { ...process.env, GOLPO_BDD_ROOT: root, GOLPO_BDD_SUITES: 'tooling' } });
}

// Each case: a feature file and the scenario line the error must name.
const NO_LAYER = {
  plain: { text: 'Feature: F\n\n  Scenario: Plain scenario\n    Given x\n', line: 3, name: 'Plain scenario' },
  outline: {
    text: 'Feature: F\n\n  @wip @FND-1\n  Scenario Outline: Outline scenario\n    Given <a>\n    Examples:\n      | a |\n      | 1 |\n',
    line: 4, name: 'Outline scenario',
  },
  ownerRun: { text: 'Feature: F\n\n  @owner-run\n  Scenario: Device scenario\n    Given x\n', line: 4, name: 'Device scenario' },
};

for (const [case_, { text, line, name }] of Object.entries(NO_LAYER)) {
  test(`trace and bdd fail on a scenario with no layer tag (${case_}) and name file, line and scenario`, () => {
    const root = fixture({ 'features/demo/x.feature': text });
    try {
      const path = 'features/demo/x.feature';
      const t = runTrace(root);
      assert.equal(t.status, 1, t.stdout + t.stderr);
      assert.ok(t.stdout.includes(`${path}:${line}: ${name} (no layer tag`), t.stdout);
      const b = runBdd(root);
      assert.equal(b.status, 1, b.stdout + b.stderr);
      assert.ok(b.stdout.includes(`${path}:${line}: ${name}: no layer tag: add @domain, @widget or @tooling`), b.stdout);
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });
}

test('a layer tag on the Feature line or on the scenario is accepted, owner-run included', () => {
  const feature = parseFeature('@tooling\nFeature: F\n  Scenario: Inherited\n    Given x\n  @owner-run @domain\n  Scenario: Own\n    Given x\n', 'features/demo/x.feature');
  for (const sc of feature.scenarios) assert.deepEqual(featureTagErrors(sc.tags), [], sc.name);
  const root = fixture({ 'features/demo/x.feature': '@tooling\nFeature: F\n  Scenario: Inherited\n    Given x\n' });
  try {
    assert.equal(runTrace(root).status, 0);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('the repository has no feature tag errors (every scenario has a layer, every @wip an id)', () => {
  const t = spawnSync('node', [TRACE, '--root', REPO], { encoding: 'utf8' });
  assert.equal(t.status, 0, t.stdout + t.stderr);
  assert.doesNotMatch(t.stdout, /Feature tag errors/);
});

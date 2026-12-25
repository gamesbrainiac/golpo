// SRD-343: docs/downloads-device-checklist.md must name every owner-run scenario of the downloads
// capability. Fails when a `@owner-run` scenario under features/downloads/ is not named in the
// document as "Scenario: `<name>`" (several names may share a line), and when the document does
// not give both package names.
// Run: node --test tools/guardrails/test/downloads-device-checklist.test.mjs
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');

/** The names of the `@owner-run` scenarios of one feature file's text (feature-level tag counts too). */
export function ownerRunScenarios(text) {
  const names = [];
  let featureTags = [];
  let tags = [];
  let seenFeature = false;
  for (const raw of text.split('\n')) {
    const line = raw.trim();
    if (line.startsWith('@')) {
      tags.push(...line.split(/\s+/));
    } else if (line.startsWith('Feature:')) {
      featureTags = tags;
      tags = [];
      seenFeature = true;
    } else if (/^Scenario( Outline)?:/.test(line)) {
      const name = line.replace(/^Scenario( Outline)?:/, '').trim();
      if (seenFeature && [...featureTags, ...tags].includes('@owner-run')) names.push(name);
      tags = [];
    } else if (line !== '' && !line.startsWith('#')) {
      tags = [];
    }
  }
  return names;
}

/** The owner-run scenario names `document` does not name as "Scenario: `name`". */
export function missingScenarios(names, document) {
  const named = new Set();
  for (const line of document.split('\n')) {
    if (!line.includes('Scenario:')) continue;
    for (const m of line.matchAll(/`([^`]+)`/g)) named.add(m[1]);
  }
  return names.filter((n) => !named.has(n));
}

const featuresDir = join(root, 'features', 'downloads');
const owned = readdirSync(featuresDir)
  .filter((f) => f.endsWith('.feature'))
  .sort()
  .flatMap((f) => ownerRunScenarios(readFileSync(join(featuresDir, f), 'utf8')));
const document = readFileSync(join(root, 'docs', 'downloads-device-checklist.md'), 'utf8');

describe('downloads device checklist', () => {
  it('finds the owner-run downloads scenarios', () => {
    assert.ok(owned.length >= 10, `expected the owner-run scenarios, found ${owned.length}`);
  });

  it('names every owner-run downloads scenario', () => {
    assert.deepEqual(missingScenarios(owned, document), []);
  });

  it('gives the package names of both builds', () => {
    assert.ok(document.includes('me.nafiulis.golpo'));
    assert.ok(document.includes('me.nafiulis.golpo.open'));
  });

  it('detects a scenario the document does not name', () => {
    const feature = '@downloads\nFeature: X\n  @owner-run @wip @SRD-1\n  Scenario: A new device scenario\n    Given y\n  Scenario: Not device\n    Given z\n';
    const names = ownerRunScenarios(feature);
    assert.deepEqual(names, ['A new device scenario']);
    assert.deepEqual(missingScenarios(names, document), ['A new device scenario']);
    assert.deepEqual(missingScenarios(names, '- Scenario: `A new device scenario`'), []);
  });
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseSpec, findSpecFiles, isRemoved } from '../parse-spec.mjs';
import { parseFeature, findFeatureFiles } from '../parse-feature.mjs';
import { normaliseName } from '../normalise.mjs';
import { parseInProgress } from '../in-progress.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const tagOf = (s, n) => s.tags.find((t) => t.name === n);

test('spec: scenarios nest under requirements with line numbers', () => {
  const text = [
    '# Spec', '## ADDED Requirements', '### Requirement: A', 'body',
    '#### Scenario: One  ', '- x', '#### Scenario:   Two', '### Requirement: B',
    '#### Scenario: Three',
  ].join('\n');
  const s = parseSpec(text, 'p');
  assert.deepEqual(s.map((x) => [x.name, x.line, x.requirement]), [
    ['One', 5, 'A'], ['Two', 7, 'A'], ['Three', 9, 'B'],
  ]);
});

test('spec: headings inside code fences are ignored', () => {
  const text = '### Requirement: R\n```\n#### Scenario: Fake\n```\n#### Scenario: Real\n~~~md\n#### Scenario: Fake2\n~~~\n';
  assert.deepEqual(parseSpec(text).map((x) => x.name), ['Real']);
});

test('spec: delta sections are recorded', () => {
  const text = '## ADDED Requirements\n### Requirement: A\n#### Scenario: a\n## REMOVED Requirements\n### Requirement: B\n#### Scenario: b\n';
  const s = parseSpec(text);
  assert.deepEqual(s.map((x) => x.section), ['ADDED Requirements', 'REMOVED Requirements']);
  assert.deepEqual(s.map(isRemoved), [false, true]);
});

test('feature: name, tags, inheritance, outlines counted once', () => {
  const text = [
    '@cap @tooling', 'Feature: F', '  Scenario: S1', '    Given x', '',
    '  @wip FND-207 @extra', '  Scenario Outline: O1', '    Given <a>',
    '    Examples:', '      | a |', '      | 1 |', '      | 2 |',
    '  Example: E1', '  Scenario Template: T1',
  ].join('\n');
  const f = parseFeature(text, 'features/cap/x.feature');
  assert.equal(f.name, 'F');
  assert.equal(f.capability, 'cap');
  assert.deepEqual(f.tags.map((t) => t.name), ['cap', 'tooling']);
  assert.deepEqual(f.scenarios.map((s) => [s.name, s.line, s.kind]), [
    ['S1', 3, 'scenario'], ['O1', 7, 'outline'], ['E1', 13, 'scenario'], ['T1', 14, 'outline'],
  ]);
  const o = f.scenarios[1];
  assert.deepEqual(tagOf(o, 'wip'), { name: 'wip', value: 'FND-207' });
  assert.equal(tagOf(o, 'extra').value, null);
  assert.ok(tagOf(o, 'cap'));
  assert.equal(tagOf(f.scenarios[0], 'wip'), undefined);
});

test('feature: tags above with a comment between; several tag lines', () => {
  const text = 'Feature: F\n  @host\n  # note\n  @owner-run\n  Scenario: S\n    Given x\n';
  const s = parseFeature(text, 'a.feature').scenarios[0];
  assert.deepEqual(s.tags.map((t) => t.name), ['host', 'owner-run']);
});

test('feature: comments and doc strings are ignored', () => {
  const text = [
    'Feature: F', '# Scenario: commented', '  Scenario: Real', '    Given x',
    '      """', '  Scenario: Fake', '      """', '      ```', '  Scenario: Fake2', '      ```',
    '  Scenario: After',
  ].join('\n');
  assert.deepEqual(parseFeature(text, 'f.feature').scenarios.map((s) => s.name), ['Real', 'After']);
});

test('feature: tags do not leak over steps', () => {
  const text = 'Feature: F\n  Scenario: A\n    Given a "@wip x"\n  Scenario: B\n';
  assert.deepEqual(parseFeature(text, 'f.feature').scenarios[1].tags, []);
});

test('normalise: punctuation, case and whitespace', () => {
  assert.equal(normaliseName('Empty library.'), normaliseName('empty  library'));
  assert.equal(normaliseName('Tab state is kept'), normaliseName('tab-state is kept'));
  assert.equal(normaliseName('  A,  b!? '), 'a b');
  assert.equal(normaliseName('Skip +30 s'), 'skip 30 s');
});

test('normalise: non-ASCII', () => {
  assert.equal(normaliseName('Moby‑Dick'), normaliseName('Moby-Dick'));
  assert.equal(normaliseName('Moby‑Dick'), 'moby dick');
  assert.equal(normaliseName('The “quoted” title’s'), normaliseName('The "quoted" title\'s'));
  assert.equal(normaliseName('café menu'), 'café menu');
  assert.equal(normaliseName('ＡＢ'), 'ab');
});

test('in-progress: parses lines, comments and blanks', () => {
  const r = parseInProgress('# hi\n\nbootstrap-foundation:app-shell  # c\n  add-library:library\n');
  assert.deepEqual(r, [
    { change: 'bootstrap-foundation', capability: 'app-shell', line: 3 },
    { change: 'add-library', capability: 'library', line: 4 },
  ]);
  assert.deepEqual(parseInProgress(''), []);
});

test('in-progress: malformed line errors with line number', () => {
  assert.throws(() => parseInProgress('a:b\nnocolon\n'), /:2:/);
  assert.throws(() => parseInProgress('a:b:c'), /:1:/);
  assert.throws(() => parseInProgress(':b'), /:1:/);
});

test('findSpecFiles locates change and archived specs', () => {
  const files = findSpecFiles(root);
  assert.ok(files.some((f) => f.change === 'bootstrap-foundation' && f.capability === 'bdd-traceability'));
  const tmp = mkdtempSync(join(tmpdir(), 'trace-'));
  mkdirSync(join(tmp, 'openspec/specs/cap'), { recursive: true });
  mkdirSync(join(tmp, 'openspec/changes/archive/old/specs/x'), { recursive: true });
  writeFileSync(join(tmp, 'openspec/specs/cap/spec.md'), '');
  writeFileSync(join(tmp, 'openspec/changes/archive/old/specs/x/spec.md'), '');
  const found = findSpecFiles(tmp);
  rmSync(tmp, { recursive: true });
  assert.deepEqual(found.map((f) => [f.change, f.capability]), [[null, 'cap']]);
});

test('smoke: every real spec and feature parses and has scenarios', () => {
  const specs = findSpecFiles(root).filter((f) => f.change);
  assert.ok(specs.length > 0);
  let specCount = 0;
  for (const f of specs) {
    const s = parseSpec(readFileSync(f.path, 'utf8'), f.path);
    assert.ok(s.length > 0, `no scenarios in ${f.path}`);
    assert.ok(s.every((x) => x.requirement && x.section), `unnested scenario in ${f.path}`);
    specCount += s.length;
  }
  const features = findFeatureFiles(root);
  assert.ok(features.length > 0);
  let featCount = 0;
  for (const p of features) {
    const f = parseFeature(readFileSync(p, 'utf8'), p);
    assert.ok(f.name && f.capability, `bad feature ${p}`);
    assert.ok(f.scenarios.length > 0, `no scenarios in ${p}`);
    featCount += f.scenarios.length;
  }
  console.log(`smoke: ${specs.length} change specs / ${specCount} spec scenarios; ${features.length} features / ${featCount} feature scenarios`);
});

test('"@wip @FND-207" attaches the id tag as the wip value', () => {
  const f = parseFeature('Feature: F\n  @wip @FND-207 @extra\n  Scenario: A\n    Given a\n');
  assert.deepEqual(f.scenarios[0].tags, [{ name: 'wip', value: 'FND-207' }, { name: 'extra', value: null }]);
});

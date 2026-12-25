// The playback device checklist cannot go stale (add-playback task 2.9): every @owner-run scenario of a
// playback capability must have a numbered check in docs/playback-device-checklist.md, and every check
// must name a real spec scenario. The first test runs on the real repository; the rest plant a
// stale document or an unlisted @owner-run scenario in a scratch copy and expect the check to fail.
// Run: node --test tools/guardrails/test/playback-device-checklist.test.mjs
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, describe, it } from 'node:test';
import {
  DOC_PATH,
  PLAYBACK_CAPABILITIES,
  checklistProblems,
  ownerRunScenarios,
  parseChecks,
  playbackSpecScenarios,
  repoRoot,
} from '../playback-device-checklist.mjs';

const tmp = mkdtempSync(join(tmpdir(), 'playback-checklist-test-'));
after(() => rmSync(tmp, { recursive: true, force: true }));
let seq = 0;

const FIELDS = '- Status: s\n- Device: d\n- Set up: u\n- Steps: t\n- Expect: e\n- Result: [ ] pass  [ ] fail\n';
const check = (n, capability, name) => `#### Check ${n}. Scenario: ${name}\n- Capability: ${capability}\n${FIELDS}\n`;

/** A scratch repository: one playback spec, one feature file, and the document. */
function repo({ doc, feature }) {
  const root = join(tmp, `r${seq++}`);
  const put = (p, content) => {
    mkdirSync(dirname(join(root, p)), { recursive: true });
    writeFileSync(join(root, p), content);
  };
  put(
    'openspec/changes/add-playback/specs/playback-background/spec.md',
    '## ADDED Requirements\n### Requirement: R\n#### Scenario: Silent switch on\n- x\n#### Scenario: Phone call interrupts\n- y\n',
  );
  put('features/playback-background/a.feature', feature);
  put(DOC_PATH, doc);
  return root;
}

const FEATURE = [
  '@playback-background @domain',
  'Feature: F',
  '  @owner-run',
  '  Scenario: Silent switch on',
  '    Given x',
  '  Scenario: Phone call interrupts',
  '    Given y',
  '',
].join('\n');

describe('playback device checklist', { timeout: 30000 }, () => {
  it('the real document lists every @owner-run playback scenario and only real scenarios', () => {
    assert.deepEqual(checklistProblems(repoRoot), []);
  });

  it('the real repository has owner-run playback scenarios and specs to compare with', () => {
    assert.ok(ownerRunScenarios(repoRoot).length > 0, 'no @owner-run playback scenario found');
    assert.ok(playbackSpecScenarios(repoRoot).size > 50, 'playback specs not found');
    assert.ok(parseChecks(readFileSync(join(repoRoot, DOC_PATH), 'utf8')).length > 50);
  });

  it('passes for a document that lists the owner-run scenario', () => {
    const root = repo({ doc: check(1, 'playback-background', 'Silent switch on'), feature: FEATURE });
    assert.deepEqual(checklistProblems(root), []);
  });

  it('fails, naming the scenario, when an @owner-run scenario has no check', () => {
    const root = repo({ doc: check(1, 'playback-background', 'Phone call interrupts'), feature: FEATURE });
    const problems = checklistProblems(root);
    assert.equal(problems.length, 1);
    assert.match(problems[0], /@owner-run scenario "Silent switch on" \(playback-background\) has no check/);
  });

  it('fails when a new @owner-run scenario is added to a feature file without a check', () => {
    const feature = `${FEATURE}  @owner-run\n  Scenario: Phone call interrupts again\n    Given z\n`;
    const root = repo({ doc: check(1, 'playback-background', 'Silent switch on'), feature });
    assert.match(checklistProblems(root).join('\n'), /"Phone call interrupts again"/);
  });

  it('fails when the check is filed under another capability', () => {
    const root = repo({ doc: check(1, 'sleep-timer', 'Silent switch on'), feature: FEATURE });
    const text = checklistProblems(root).join('\n');
    assert.match(text, /no scenario "Silent switch on" in the sleep-timer spec/);
    assert.match(text, /@owner-run scenario "Silent switch on"/);
  });

  it('fails when a check names a scenario the spec does not have', () => {
    const doc = check(1, 'playback-background', 'Silent switch on') + check(2, 'playback-background', 'Old name');
    const problems = checklistProblems(repo({ doc, feature: FEATURE }));
    assert.equal(problems.length, 1);
    assert.match(problems[0], /Check 2 "Old name": no scenario "Old name" in the playback-background spec/);
  });

  it('fails on a name that differs only in case from the spec', () => {
    const root = repo({ doc: check(1, 'playback-background', 'silent switch on'), feature: FEATURE });
    assert.match(checklistProblems(root).join('\n'), /no scenario "silent switch on"/);
  });

  it('fails on repeated or skipped numbers, repeated names and missing fields', () => {
    const doc =
      check(1, 'playback-background', 'Silent switch on') +
      check(1, 'playback-background', 'Phone call interrupts') +
      check(3, 'playback-background', 'Phone call interrupts') +
      '#### Check 4. Scenario: Phone call interrupts\n- Capability: playback-background\n';
    const text = checklistProblems(repo({ doc, feature: FEATURE })).join('\n');
    assert.match(text, /number used twice/);
    assert.match(text, /expected number 2/);
    assert.match(text, /listed twice/);
    assert.match(text, /missing "- Steps:" line/);
  });

  it('fails when the document has no checks at all', () => {
    const root = repo({ doc: '# Playback device checklist\n', feature: FEATURE });
    assert.match(checklistProblems(root).join('\n'), /no "#### Check N/);
  });

  it('knows the capabilities of the add-playback change', () => {
    assert.deepEqual(PLAYBACK_CAPABILITIES, [
      'audio-output',
      'bookmarks',
      'playback-background',
      'playback-engine',
      'player-ui',
      'sleep-timer',
    ]);
  });
});

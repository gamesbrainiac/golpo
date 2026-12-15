// The tutorial extractor and the output comparison used by `npm run test:tutorial` (REF-704).
import { describe, expect, it } from 'vitest';
import { compareTutorialOutput, extractTutorialSteps } from '../src/docs/walkthrough.js';

const page = [
  '# Page',
  '```sh run',
  'cd books',
  '# a comment',
  'npx golpo-plugin build',
  '```',
  '',
  '```text output',
  'built {{file}}',
  '```',
  '```sh run',
  'true',
  '```',
  '```sh',
  'not run',
  '```',
].join('\n');

describe('extractTutorialSteps', () => {
  it('takes the commands of each sh run block and the text output block that follows it', () => {
    const steps = extractTutorialSteps(page);
    expect(steps.map((s) => s.commands.map((c) => c.text))).toEqual([['cd books', 'npx golpo-plugin build'], ['true']]);
    expect(steps[0]?.expected).toEqual(['built {{file}}']);
    expect(steps[1]?.expected).toEqual([]);
    expect(steps.map((s) => s.number)).toEqual([1, 2]);
  });

  it('refuses a text output block that does not follow a sh run block', () => {
    expect(() => extractTutorialSteps('```text output\nx\n```')).toThrow(/must directly follow/);
    expect(() => extractTutorialSteps('```sh run\ntrue\n```\nText.\n```text output\nx\n```')).toThrow(/must directly follow/);
  });
});

describe('compareTutorialOutput', () => {
  it('accepts equal lines and ignores trailing white space and blank lines at the ends', () => {
    expect(compareTutorialOutput(['a', '', 'b  '], '\na   \n\nb\n\n')).toBeUndefined();
  });

  it('lets {{name}} stand for a value on its line, and only there', () => {
    expect(compareTutorialOutput(['key ed25519:{{id}} ok'], 'key ed25519:abc ok')).toBeUndefined();
    expect(compareTutorialOutput(['key {{id}} ok'], 'key  ok')).toMatch(/line 1/);
    expect(compareTutorialOutput(['a {{x}}'], 'a b\nc')).toMatch(/line 2/);
  });

  it('names the first line that differs, an extra line and a missing line', () => {
    expect(compareTutorialOutput(['a', 'b'], 'a\nc')).toMatch(/line 2: the page shows "b", the command printed "c"/);
    expect(compareTutorialOutput(['a'], 'a\nextra')).toMatch(/line 2: the page shows no such line/);
    expect(compareTutorialOutput(['a', 'b'], 'a')).toMatch(/line 2: .* printed nothing more/);
    expect(compareTutorialOutput([], 'unexpected')).toMatch(/line 1/);
  });

  it('matches regular expression characters literally', () => {
    expect(compareTutorialOutput(['a.c (1)'], 'abc (1)')).toMatch(/line 1/);
    expect(compareTutorialOutput(['a.c (1)'], 'a.c (1)')).toBeUndefined();
  });
});

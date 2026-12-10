// `npm test -- types` runs this file (and host-types-drift.test.ts): the type-test projects of the `texts`
// capability (valid projects must compile, every wrong use must be reported with the marked message).
// `npm run test:types` runs all projects.
import { spawnSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const sdkDir = join(dirname(fileURLToPath(import.meta.url)), '..');

describe('type tests of the texts capability (TXT-402)', () => {
  it('compiles the valid texts projects and reports every wrong use in the wrong-shape ones', () => {
    const run = spawnSync(process.execPath, [join(sdkDir, 'scripts', 'test-types.mjs'), '--only', 'texts'], {
      cwd: sdkDir,
      encoding: 'utf8',
    });
    expect(run.stderr).toBe('');
    expect(run.stdout).toContain('type tests: PASS');
    expect(run.stdout).toMatch(/3 valid projects/);
    expect(run.stdout).toMatch(/1 wrong-shape projects/);
    expect(run.status).toBe(0);
  });
});

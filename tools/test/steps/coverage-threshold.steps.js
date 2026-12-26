import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { After, Then, When } from '@cucumber/cucumber';
import { main } from '../../coverage/run.mjs';

// "Coverage drop" (FND-506): tools/coverage/run.mjs against a fixture lcov file (golpo_core at 80 of 100 lines) and a
// fixture baseline. The real suites never run here (--from reads the fixture files).
const fixtures = join(dirname(fileURLToPath(import.meta.url)), '../../coverage/test/fixtures');
let outDir = null;
After(function () {
  if (outDir) rmSync(outDir, { recursive: true, force: true });
  outDir = null;
});

When('a change reduces `golpo_core` coverage to 80%', async function () {
  outDir = mkdtempSync(join(tmpdir(), 'golpo-coverage-steps-'));
  const lines = [];
  const code = await main(
    ['--from', join(fixtures, 'drop'), '--config', join(fixtures, 'config.json'), '--thresholds', join(fixtures, 'thresholds.json'), '--baseline', join(fixtures, 'baseline.json'), '--out', outDir],
    {},
    (l) => lines.push(l),
  );
  this.coverage = { code, out: lines.join('\n') };
});

Then('the coverage check fails and reports the package, its coverage and the threshold', function () {
  assert.equal(this.coverage.code, 1, this.coverage.out);
  assert.match(this.coverage.out, /FAIL golpo_core: coverage 80\.0% is below the threshold 85\.0%/);
});

// Runs the tests of the worked examples a page uses (`docs/plugins/examples/<name>/test/`), offline.
//
// A guide includes its worked example from `examples/<name>/`. That example is a complete plugin with its own tests,
// which use the SDK harness and recorded fixtures. `npm run test:docs` runs them, so a guide cannot show an example
// that fails its own tests. The tests run with vitest and `vitest.examples.config.ts` of the SDK, with the examples
// folder as the root: a later guide adds its example by adding `examples/<name>/test/*.test.ts`, with no other wiring.
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import { spawnSync } from 'node:child_process';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { Layout } from './paths.js';

const EXAMPLE_PATH = /examples\/([A-Za-z0-9][A-Za-z0-9._-]*)\//g;

const configFile = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..', 'vitest.examples.config.ts');

/** The examples that `pages` (relative to the docs folder) name by path and that have a `test/` folder, sorted. */
export function examplesUsedBy(layout: Layout, pages: readonly string[]): string[] {
  const names = new Set<string>();
  for (const page of pages) {
    const file = join(layout.docsDir, page);
    if (!existsSync(file)) continue;
    for (const match of readFileSync(file, 'utf8').matchAll(EXAMPLE_PATH)) {
      const name = match[1] ?? '';
      const tests = join(layout.docsDir, 'examples', name, 'test');
      if (existsSync(tests) && readdirSync(tests).some((entry) => entry.endsWith('.test.ts'))) names.add(name);
    }
  }
  return [...names].sort();
}

export interface ExampleTestsResult {
  readonly ok: boolean;
  /** What to print: a line per example when all pass, else the output of the failed run. */
  readonly output: string;
}

/** Runs the tests of the named examples in one vitest run. */
/** With `verbose`, the output also lists each test by name, so a reader can see which examples ran. */
export function runExampleTests(layout: Layout, names: readonly string[], verbose = false): ExampleTestsResult {
  if (names.length === 0) return { ok: true, output: '' };
  const vitest = join(dirname(createRequire(import.meta.url).resolve('vitest/package.json')), 'vitest.mjs');
  const args = [vitest, 'run', '--root', join(layout.docsDir, 'examples'), '--config', configFile, ...(verbose ? ['--reporter=verbose'] : []), ...names.map((name) => `${name}/test`)];
  const run = spawnSync(process.execPath, args, { encoding: 'utf8', env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' } });
  if (run.status === 0) return { ok: true, output: `${verbose ? run.stdout : ''}example tests: ${names.join(', ')} pass\n` };
  return { ok: false, output: `examples/${names.join(', ')}: the example's tests failed\n${run.stdout}${run.stderr}` };
}

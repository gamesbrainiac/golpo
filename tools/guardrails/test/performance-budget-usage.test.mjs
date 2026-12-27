// Static check for the performance-budget rule (owner decision in openspec/config.yaml, 2026-12-23):
// the CI allowance lives in one shared helper per language. A test file fails this check when it
//   - reads the CI environment variable itself (`process.env.CI`, `process.env['CI']`,
//     `Platform.environment['CI']`, `fromEnvironment('CI')`), or
//   - uses `onCi` or `ciPerformanceAllowance` to scale a budget of its own,
// and when the allowance number is defined more than once per language.
// Run: node --test tools/guardrails/test/performance-budget-usage.test.mjs
import assert from 'node:assert/strict';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');

const HELPERS = new Set([
  'packages/golpo_bdd/lib/performance_budget.dart',
  'packages/golpo_bdd/test/performance_budget_test.dart',
  'packages/plugin_sdk/test/support/performance-budget.mjs',
  'packages/plugin_sdk/test/support/performance-budget.d.mts',
  'packages/plugin_sdk/test/performance-budget.test.ts',
  'tools/guardrails/test/performance-budget-usage.test.mjs',
]);

const SKIP_DIRS = new Set(['.fvm', 'node_modules', '.git', '.dart_tool', 'build', 'dist', 'fixtures', '.claude']);

function walk(dir, out) {
  for (const name of readdirSync(dir)) {
    if (SKIP_DIRS.has(name)) continue;
    const path = join(dir, name);
    const st = statSync(path);
    if (st.isDirectory()) walk(path, out);
    else out.push(path);
  }
  return out;
}

const files = walk(root, [])
  .map((p) => relative(root, p).split('\\').join('/'))
  .filter((p) => /\.(dart|ts|mjs|js|cjs)$/.test(p) && !p.endsWith('.g.dart'))
  .filter((p) => /(^|\/)(test|test_driver|integration_test)\//.test(p) || /^tools\/test\//.test(p));

const FORBIDDEN = [
  [/process\.env(\.CI\b|\[\s*['"]CI['"]\s*\])/, 'reads process.env.CI'],
  [/Platform\.environment\[\s*['"]CI['"]\s*\]/, "reads Platform.environment['CI']"],
  [/fromEnvironment\(\s*['"]CI['"]/, "reads the 'CI' environment define"],
  [/\bonCi(\(\))?\s*[?*&|]/, 'scales a budget with onCi'],
  [/[?*]\s*onCi\b/, 'scales a budget with onCi'],
  [/\bciPerformanceAllowance\b/, 'uses the allowance directly (call budget() / budgetOf())'],
];

describe('performance budgets use the shared helper', () => {
  it('scans test files', () => {
    assert.ok(files.length > 100, `only ${files.length} test files found`);
  });

  it('no test file reads CI or applies its own CI factor', () => {
    const offences = [];
    for (const file of files) {
      if (HELPERS.has(file)) continue;
      const lines = readFileSync(join(root, file), 'utf8').split('\n');
      lines.forEach((line, i) => {
        for (const [re, why] of FORBIDDEN) {
          if (re.test(line)) offences.push(`${file}:${i + 1}: ${why}: ${line.trim()}`);
        }
      });
    }
    assert.deepEqual(offences, [], `use budget()/budgetOf() from the shared helper:\n${offences.join('\n')}`);
  });

  it('the allowance number is defined exactly once per language', () => {
    const dart = readFileSync(join(root, 'packages/golpo_bdd/lib/performance_budget.dart'), 'utf8');
    const js = readFileSync(join(root, 'packages/plugin_sdk/test/support/performance-budget.mjs'), 'utf8');
    assert.equal(dart.match(/ciPerformanceAllowance\s*=\s*[\d.]+/g)?.length, 1);
    assert.equal(js.match(/ciPerformanceAllowance\s*=\s*[\d.]+/g)?.length, 1);
    const definitions = walk(root, [])
      .map((p) => relative(root, p).split('\\').join('/'))
      .filter((p) => /\.(dart|ts|mjs|js)$/.test(p) && !HELPERS.has(p))
      .filter((p) => /ciPerformanceAllowance\s*=/.test(readFileSync(join(root, p), 'utf8')));
    assert.deepEqual(definitions, [], 'the allowance is defined outside the helpers');
  });
});

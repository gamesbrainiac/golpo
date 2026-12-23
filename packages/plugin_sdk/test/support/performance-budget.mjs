// The one place where performance budgets in TypeScript and Node tests get their CI allowance.
//
// Owner decision (openspec/config.yaml, 2026-12-23): "Performance budgets in tests are exact on the
// reference development machine (the lead gate) and get one allowance of 50 percent on CI (`CI` set
// in the environment), applied through one shared helper per language so the number lives in one
// place. No per-test CI factors."
//
// A test that asserts a measured time writes its budget as `budgetOf(50)` and never reads
// `process.env.CI` or multiplies by its own factor: tools/guardrails/test/performance-budget-usage.test.mjs
// enforces that. Plain .mjs so that vitest, node:test and the cucumber tools can all import it by
// relative path without a new dependency (plugins reach it as
// `../../../packages/plugin_sdk/test/support/performance-budget.mjs`).

/** The single CI allowance: CI budgets are the reference budget times this. */
export const ciPerformanceAllowance = 1.5;

/** True when `env` says the run is on CI: `CI` set to a non-empty value other than `false` or `0`. */
export function isCiEnvironment(env) {
  const value = env.CI;
  if (value === undefined) return false;
  const v = value.trim().toLowerCase();
  return v !== '' && v !== 'false' && v !== '0';
}

/** True when this process runs on CI. */
export function onCi() {
  return isCiEnvironment(process.env);
}

/** `reference` on a developer machine, `reference` times the allowance on CI. */
export function budgetOf(reference) {
  return onCi() ? reference * ciPerformanceAllowance : reference;
}

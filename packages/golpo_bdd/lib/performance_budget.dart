/// The one place where performance budgets in Dart tests get their CI
/// allowance.
///
/// Owner decision (openspec/config.yaml, 2026-12-23): "Performance budgets in
/// tests are exact on the reference development machine (the lead gate) and
/// get one allowance of 50 percent on CI (`CI` set in the environment),
/// applied through one shared helper per language so the number lives in one
/// place. No per-test CI factors."
///
/// A test that asserts a measured time writes its budget as
/// `budget(const Duration(...))` (or `budgetOf(250)` for a bare number) and
/// never reads `CI` or multiplies by its own factor: a static test
/// (`tools/guardrails/test/performance-budget-usage.test.mjs`) enforces that.
/// The `GOLPO_GATE` loosening that `tools/check.sh` applies is a different
/// thing: it multiplies the reference first, then this allowance applies on top.
///
/// Dev-only: packages list `golpo_bdd` under `dev_dependencies`; the app's
/// tests reach it through `app/test/support/performance_budget.dart`.
library;

import 'dart:io' show Platform;

/// The single CI allowance: CI budgets are the reference budget times this.
const double ciPerformanceAllowance = 1.5;

/// True when [environment] says the run is on CI: `CI` set to a non-empty
/// value other than `false` or `0` (CircleCI sets `CI=true`).
bool isCiEnvironment(Map<String, String> environment) {
  final value = environment['CI'];
  if (value == null) return false;
  final v = value.trim().toLowerCase();
  return v.isNotEmpty && v != 'false' && v != '0';
}

/// True when this process runs on CI.
bool get onCi => isCiEnvironment(Platform.environment);

/// [reference] on a developer machine, [reference] times
/// [ciPerformanceAllowance] on CI.
Duration budget(Duration reference) =>
    onCi ? reference * ciPerformanceAllowance : reference;

/// A bare number (milliseconds, a count of calls, a factor) with the same
/// rule as [budget].
num budgetOf(num reference) =>
    onCi ? reference * ciPerformanceAllowance : reference;

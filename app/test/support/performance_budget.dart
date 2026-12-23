/// Performance budgets with the one CI allowance, for the app's tests.
///
/// The implementation lives in `packages/golpo_bdd` (a dev-only package the
/// app does not list as a dependency, and none is added for this): this file
/// re-exports it by path so the number 1.5 exists once.
library;

export '../../../packages/golpo_bdd/lib/performance_budget.dart';

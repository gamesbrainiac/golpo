import 'dart:async';

import 'support/golden_policy.dart';

/// Runs once per test file: goldens are compared on macOS only (see
/// support/golden_policy.dart).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  installGoldenPolicy();
  await testMain();
}

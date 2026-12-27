import 'package:flutter_test/flutter_test.dart';

import '../support/remote_flavour_inputs.dart';

/// Usage: the request is ignored
///
/// The claims arrived (the plugin answered with its own flavour, the backup
/// was imported) and the flavour, the sign-in scheme, the first-start rule and
/// the update-check rule are the same as before and what the build's define
/// says.
Future<void> theRequestIsIgnored(WidgetTester tester) async {
  final run = remoteRunOfScenario!;
  expect(run.pluginAddress, isA<Map<Object?, Object?>>());
  expect(run.after, run.before);
  expect(run.after, expectedByDefine());
}

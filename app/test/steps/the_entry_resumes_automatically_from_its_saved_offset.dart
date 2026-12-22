import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: the entry resumes automatically from its saved offset
///
/// The entry left Needs attention through the controller's resume (which keeps
/// the bytes already downloaded) and its sign-in button is gone.
Future<void> theEntryResumesAutomaticallyFromItsSavedOffset(
  WidgetTester tester,
) async {
  final s = downloadsScenario;
  final item = s.controller.current.single;
  expect(s.controller.calls, ['resume-after-sign-in:${item.entry.pluginId}']);
  expect(item.entry.state, DownloadEntryState.active);
  expect(item.bytesDone, 120000000, reason: 'the saved offset is kept');
  expect(find.text('Sign in'), findsNothing);
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';

import '../support/manifest_install_harness.dart';

/// Usage: a screen reader focuses the manifest error message
///
/// Turns the semantics tree on and checks that the app moved focus to the
/// error message when it appeared.
Future<void> aScreenReaderFocusesTheManifestErrorMessage(
  WidgetTester tester,
) async {
  manifestScreenReader ??= tester.ensureSemantics();
  await tester.pump();
  expect(
    tester.binding.focusManager.primaryFocus?.debugLabel,
    'install result',
  );
  expect(find.byKey(installResultKey), findsOneWidget);
}

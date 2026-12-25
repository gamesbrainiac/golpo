import 'package:flutter_test/flutter_test.dart';

import '../support/about_harness.dart';

/// Usage: About says plugins can be installed from links
Future<void> aboutSaysPluginsCanBeInstalledFromLinks(
  WidgetTester tester,
) async {
  expect(
    aboutTexts(tester).any((t) => t.contains('installed from links')),
    isTrue,
  );
}

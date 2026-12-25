import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/about/about_text.dart';

import '../support/about_harness.dart';

/// Usage: About shows {'Open edition'}, the version and the build number
Future<void> aboutShowsTheVersionAndTheBuildNumber(
  WidgetTester tester,
  String param1,
) async {
  expect(aboutTexts(tester), contains(param1));
  expect(aboutTexts(tester), contains('1.2.3 (45)'));
  expect(editionName(aboutFlavour), param1);
}

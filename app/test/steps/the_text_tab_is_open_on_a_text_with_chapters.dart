import 'package:flutter_test/flutter_test.dart';

import '../support/chrome_harness.dart';

/// Usage: the Text tab is open on a text with {3} chapters
Future<void> theTextTabIsOpenOnATextWithChapters(
  WidgetTester tester,
  num param1,
) async {
  await openChrome(tester, titledChapters(param1.toInt()));
}

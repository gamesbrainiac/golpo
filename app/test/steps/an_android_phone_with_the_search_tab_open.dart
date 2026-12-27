import 'package:flutter_test/flutter_test.dart';

import '../support/keyboard_harness.dart';

/// Usage: an Android phone with the Search tab open
Future<void> anAndroidPhoneWithTheSearchTabOpen(WidgetTester tester) =>
    openSearchWithKeyboard(tester, iphone: false);

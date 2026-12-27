import 'package:flutter_test/flutter_test.dart';

import '../support/keyboard_harness.dart';

/// Usage: an iPhone with the Search tab open
Future<void> anIphoneWithTheSearchTabOpen(WidgetTester tester) =>
    openSearchWithKeyboard(tester, iphone: true);

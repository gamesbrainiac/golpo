import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the user taps {'Download'} on the book screen
Future<void> theUserTapsOnTheBookScreen(WidgetTester tester, String param1) =>
    tapBookButton(tester, param1);

import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the {'LibriVox'} book screen is open
///
/// A free book of a plugin without an account, over the real download step.
Future<void> theBookScreenIsOpen(WidgetTester tester, String param1) =>
    openFreeBookScreen(tester, source: param1);

import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: a book is loaded
Future<void> aBookIsLoaded(WidgetTester tester) => ensureBookLoaded(tester);

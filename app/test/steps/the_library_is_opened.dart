import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the library is opened
///
/// Opens the app on the Library tab with the fake launcher as the player.
Future<void> theLibraryIsOpened(WidgetTester tester) =>
    ensureLibraryWithFakeLauncher(tester);

import 'package:flutter_test/flutter_test.dart';

import '../support/bookmark_harness.dart';

/// Usage: the user opens bookmarks
///
/// Opens the player and taps its Bookmarks control.
Future<void> theUserOpensBookmarks(WidgetTester tester) =>
    openBookmarkSheet(tester);

import 'package:flutter_test/flutter_test.dart';

import '../support/standalone_reading_harness.dart';

/// Usage: the user browses the Library tab, the Search tab and Settings
Future<void> theUserBrowsesTheLibraryTabTheSearchTabAndSettings(
  WidgetTester tester,
) => browseLibrarySearchAndSettings(tester);

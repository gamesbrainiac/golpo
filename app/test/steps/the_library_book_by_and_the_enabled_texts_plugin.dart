import 'package:flutter_test/flutter_test.dart';

import '../support/link_text_harness.dart';
import '../support/search_harness.dart';

/// Usage: the library book {'Dracula'} by {'Bram Stoker'} and the enabled texts plugin {'Project Gutenberg'}
Future<void> theLibraryBookByAndTheEnabledTextsPlugin(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  await seedLinkBook(param1, param2);
  addTextsPlugin(param3);
}

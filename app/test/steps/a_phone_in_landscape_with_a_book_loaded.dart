import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a phone in landscape with a book loaded
Future<void> aPhoneInLandscapeWithABookLoaded(WidgetTester tester) async {
  holdPhoneInLandscape(tester);
  await ensureBookLoaded(tester);
}

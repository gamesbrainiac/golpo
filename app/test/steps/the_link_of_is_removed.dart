import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';

import '../support/replace_unlink_harness.dart';

/// Usage: the link of {'Dracula'} is removed
Future<void> theLinkOfIsRemoved(WidgetTester tester, String param1) async {
  playerTabRig().port.emit(const CardUnlinked());
  await settleTabs(tester);
}

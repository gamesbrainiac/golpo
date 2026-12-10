import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../theme/font_loader.dart';

/// Usage: the player is opened
Future<void> thePlayerIsOpened(WidgetTester tester) async {
  // Real glyph widths: the layout rules depend on how wide the text is.
  await ensureGolpoFonts();
  await ensurePlayerOpen(tester);
  await tester.pumpAndSettle();
}

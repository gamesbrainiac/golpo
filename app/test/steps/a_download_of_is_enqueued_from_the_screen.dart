import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show FocusManager;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_announcements.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

import '../support/search_a11y_harness.dart';

/// Usage: a download of {'Dracula'} is enqueued from the screen
///
/// The download hand-off (SRD-214 enqueues, then calls
/// [announceDownloadAdded]) is stood in for by that call on the screen's own
/// context. Focus is on a control of the screen before and is remembered.
Future<void> aDownloadOfIsEnqueuedFromTheScreen(
  WidgetTester tester,
  String param1,
) async {
  recordAnnouncements(tester);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
  searchA11y.focusBefore = FocusManager.instance.primaryFocus;
  announceDownloadAdded(tester.element(find.byKey(pluginBookBackKey)));
  await tester.pump();
}

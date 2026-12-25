import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';

import '../support/preparing_world.dart';

/// Usage: the user taps {'Cancel'} on the preparing entry
Future<void> theUserTapsOnThePreparingEntry(
  WidgetTester tester,
  String param1,
) async {
  final button = inDownloads(
    find.descendant(
      of: find.byKey(downloadControlKey(preparingRowId(), 'cancel')),
      matching: find.text(param1),
    ),
  );
  // Calls made from here on are "further" ones.
  preparingWorld.callsAtTap = preparingWorld.descriptors.calls;
  await tester.tap(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

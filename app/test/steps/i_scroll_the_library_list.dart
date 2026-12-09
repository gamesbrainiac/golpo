import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';

import '../support/shell_harness.dart';

/// Usage: I scroll the Library list
Future<void> iScrollTheLibraryList(WidgetTester tester) async {
  await showLibraryRows(tester, 80);
  await tester.drag(
    find.byKey(libraryListKey),
    const Offset(0, -400),
    kind: PointerDeviceKind.touch,
  );
  await tester.pumpAndSettle();
  recordedLibraryOffset = libraryScrollOffset(tester);
  expect(recordedLibraryOffset, greaterThan(0));
}

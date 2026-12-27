import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';

import '../support/preparing_world.dart';

/// Usage: the preparing entry offers {'Cancel'}
Future<void> thePreparingEntryOffers(WidgetTester tester, String param1) async {
  final button = inDownloads(
    find.byKey(
      downloadControlKey(
        preparingRowId(),
        param1.toLowerCase().replaceAll(' ', '-'),
      ),
    ),
  );
  expect(button, findsOneWidget);
  expect(
    find.descendant(of: button, matching: find.text(param1)),
    findsOneWidget,
  );
  // A target of at least 44 by 44 points.
  final size = tester.getSize(button);
  expect(size.width, greaterThanOrEqualTo(44));
  expect(size.height, greaterThanOrEqualTo(44));
}

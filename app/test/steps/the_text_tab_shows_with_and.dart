import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_states.dart';

/// Usage: the Text tab shows {'This text could not be opened'} with {'Retry'} and {'Unlink'}
Future<void> theTextTabShowsWithAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  expect(find.text(param1), findsOneWidget);
  expect(
    find.descendant(
      of: find.byKey(readerRetryOpenKey),
      matching: find.text(param2),
    ),
    findsOneWidget,
  );
  expect(
    find.descendant(
      of: find.byKey(readerUnlinkKey),
      matching: find.text(param3),
    ),
    findsOneWidget,
  );
}

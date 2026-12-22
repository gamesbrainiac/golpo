import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

/// Usage: an action sheet offers {'I\'m hearing this'} and {'Listen from about here'} with {44} by {44} point targets
Future<void> anActionSheetOffersAndWithByPointTargets(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
  num param4,
) async {
  expect(find.text(param1), findsOneWidget);
  expect(find.text(param2), findsOneWidget);
  for (final key in [readerHearingThisKey, readerListenFromHereKey]) {
    final size = tester.getSize(find.byKey(key));
    expect(size.width, greaterThanOrEqualTo(param3));
    expect(size.height, greaterThanOrEqualTo(param4));
  }
}

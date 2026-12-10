import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';

/// Usage: the continue-listening card is not shown
Future<void> theContinuelisteningCardIsNotShown(WidgetTester tester) async {
  expect(find.byKey(continueCardKey), findsNothing);
}

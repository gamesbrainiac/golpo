import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';

/// Usage: the continue-listening card has a resume control
Future<void> theContinuelisteningCardHasAResumeControl(
  WidgetTester tester,
) async {
  expect(find.byKey(continueResumeKey), findsOneWidget);
}

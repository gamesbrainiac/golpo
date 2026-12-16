import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/relocate_flow.dart';

/// Usage: a {'Getting ready'} dialog with Cancel is on screen
Future<void> aDialogWithCancelIsOnScreen(
  WidgetTester tester,
  String text,
) async {
  expect(find.byKey(relocateReadyKey), findsOneWidget);
  expect(find.textContaining(text), findsAtLeastNWidgets(1));
  expect(find.byKey(relocateReadyCancelKey), findsOneWidget);
}

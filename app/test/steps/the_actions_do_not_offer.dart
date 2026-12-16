import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';

/// Usage: the actions do not offer {'Find details online'}
///
/// The menu is open (it still offers Delete) and has no such entry.
Future<void> theActionsDoNotOffer(WidgetTester tester, String entry) async {
  expect(find.byKey(rowDeleteKey), findsOneWidget);
  expect(find.text(entry), findsNothing);
}

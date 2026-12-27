import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';

/// Usage: the listener looks at the switch
Future<void> theListenerLooksAtTheSwitch(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(find.byKey(listeningSwitchKey), findsOneWidget);
}

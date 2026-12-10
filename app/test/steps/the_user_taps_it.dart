import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';

/// Usage: the user taps it
Future<void> theUserTapsIt(WidgetTester tester) async {
  await tester.tap(find.byKey(miniPlayerOpenKey));
  await tester.pumpAndSettle();
}

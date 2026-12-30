import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';

import '../support/ai_server_harness.dart';

/// Usage: the models of that server are listed to choose from
Future<void> theModelsOfThatServerAreListedToChooseFrom(
  WidgetTester tester,
) async {
  expect(find.byKey(aiModelOptionKey('gemma4:12b')), findsOneWidget);
  await tapAi(tester, aiModelOptionKey('qwen3.5:4b'));
  expect(find.byKey(aiModelSheetKey), findsNothing);
  expect(find.text('qwen3.5:4b'), findsOneWidget);
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/features/settings/ai_server/ai_sources_view.dart';
import 'package:material_ui/material_ui.dart';

import '../support/ai_server_harness.dart';

/// Usage: the user adds a source at another address beside one with a token
Future<void> theUserAddsASourceAtAnotherAddressBesideOneWithAToken(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  await seedAiServer(lab.store);
  await openAiServerScreen(tester, lab);
  await tapAi(tester, aiSourceAddKey);
  await testAiConnection(tester, address: 'http://192.168.1.77:11434/v1');
  await tapAi(tester, aiModelOptionKey('qwen3.5:4b'));
  await tapAi(tester, aiServerBackKey);
  final other = tester
      .widgetList<RadioListTile<String>>(find.byType(RadioListTile<String>))
      .map((tile) => tile.value)
      .singleWhere((id) => id != firstAiSourceId);
  await tapAi(tester, aiSourceKey(other));
}

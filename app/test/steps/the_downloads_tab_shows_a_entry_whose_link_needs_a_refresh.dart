import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';
import '../support/plugin_ui_harness.dart';

/// Usage: the Downloads tab shows a {'LibriVox'} entry whose link needs a refresh
Future<void> theDownloadsTabShowsAEntryWhoseLinkNeedsARefresh(
  WidgetTester tester,
  String param1,
) async {
  final s = downloadsScenario;
  s.titleOnScreen = 'Dracula';
  s.controller.set([
    s.item(
      'Dracula',
      source: param1,
      pluginId: pluginScenario.plugin(param1).id,
    ),
  ]);
  await openDownloadsTab(tester);
}

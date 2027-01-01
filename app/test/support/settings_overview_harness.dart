// The Settings tab as on an Android phone that has every section, over fakes
// of everything its rows read (settings-overview).
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import 'ai_server_harness.dart';
import 'import_harness.dart';
import 'library_harness.dart';
import 'listening_harness.dart';
import 'plugin_ui_harness.dart';
import 'settings_section.dart';
import 'shell_harness.dart';
import 'unlinked_texts_harness.dart';
import 'watched_folder_harness.dart';

/// What the running test put under the overview. It is its own AI server.
final class OverviewWorld implements AiServerConnection {
  /// The secure storage with the AI source.
  final secure = InMemorySecureKeyValueStore();
  final network = FakeLocalNetwork();

  /// How often the AI server was asked for anything.
  int asked = 0;

  @override
  Future<List<String>> models({CancelToken? cancel}) async {
    asked++;
    return const [];
  }

  @override
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    required int contextTokens,
  }) => _Model(this, name, contextTokens);
}

final class _Model implements SummaryModel {
  const _Model(this._world, this.name, this.contextTokens);

  final OverviewWorld _world;
  @override
  final String name;
  @override
  final int contextTokens;

  @override
  Future<SummaryAnswer> answer({
    required String instruction,
    required String text,
    CancelToken? cancel,
  }) async {
    _world.asked++;
    return const SummaryAnswer('');
  }
}

/// Opens the overview. [watched] chooses the folder of [watchedTree],
/// [aiAddress] sets a source up, [storageFailure] breaks the secure storage it
/// is in, and [overrides] come last.
Future<OverviewWorld> openFullOverview(
  WidgetTester tester, {
  bool watched = false,
  String? aiAddress,
  SecureStoreFailure? storageFailure,
  WatchedFolderPlatform platform = WatchedFolderPlatform.android,
  bool hasListening = true,
  List<Override> overrides = const [],
}) async {
  final world = OverviewWorld();
  final rig = importRig();
  if (hasListening) showListeningSwitchOfAndroid();
  await testLibrary.ready;
  final settings = DriftSettingsStore(testLibrary.db);
  if (watched) {
    await settings.setString(watchedFolderTreeSettingKey, watchedTree);
  }
  if (aiAddress != null) {
    await seedAiServer(world.secure, address: aiAddress);
    await AiServerRecord(settings).markKept();
  }
  world.secure.failure = storageFailure;
  await pumpGolpoApp(
    tester,
    location: AppRoutes.settings,
    storagePath: rig.storage.path,
    overrides: [
      ...pluginScenario.overrides(),
      ...rig.overridesWithScript,
      staleImportCleanupProvider.overrideWith((ref) async {}),
      watchedFolderPlatformProvider.overrideWithValue(platform),
      unlinkedTextsPortProvider.overrideWithValue(unlinkedScenario.port),
      aiServerSecureStoreProvider.overrideWithValue(world.secure),
      localNetworkAccessProvider.overrideWithValue(world.network),
      aiServerConnectorProvider.overrideWithValue((_, _) => world),
      ...overrides,
    ],
  );
  return world;
}

/// Where the row of the scenario was before its page opened.
Offset? overviewPlace;

/// The line under the name of [section]; null when it has none.
String? settingsStateLine(WidgetTester tester, SettingsSection section) {
  final texts = tester
      .widgetList<Text>(
        find.descendant(of: settingsRow(section), matching: find.byType(Text)),
      )
      .toList();
  expect(texts.first.data, section.title);
  expect(texts.length, lessThan(3), reason: 'a name and one line');
  return texts.length == 1 ? null : texts.last.data;
}

/// The sections whose row is there, from top to bottom.
List<SettingsSection> settingsRowsShown() => [
  for (final section in SettingsSection.values)
    if (settingsRow(section).evaluate().isNotEmpty) section,
];

/// Every word in the overview is drawn in full, inside the window.
void expectOverviewReadable(WidgetTester tester) {
  expect(tester.takeException(), isNull);
  final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  for (final section in settingsRowsShown()) {
    final row = tester.getRect(settingsRow(section));
    final texts = find.descendant(
      of: settingsRow(section),
      matching: find.byType(Text),
    );
    for (final element in texts.evaluate()) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byWidget(element.widget),
          matching: find.byType(RichText),
        ),
      );
      final words = paragraph.text.toPlainText();
      expect(paragraph.didExceedMaxLines, isFalse, reason: words);
      final box = paragraph.localToGlobal(Offset.zero) & paragraph.size;
      expect(box.left >= 0 && box.right <= width, isTrue, reason: words);
      expect(
        box.top >= row.top && box.bottom <= row.bottom,
        isTrue,
        reason: '"$words" in its row',
      );
    }
  }
}

// The download network settings (task 3.33 of add-search-and-downloads; spec
// downloads, "Network policy"): the "Download over Wi-Fi only" switch in
// Settings, a plugin's override on its screen, and "Download now on cellular"
// on rows waiting for Wi-Fi. Goldens in the dark and the light theme.
// Regenerate them from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/downloads/network_settings_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/downloads/network_settings_text.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart'
    show detailListKey;
import 'package:golpo/features/plugins/detail/plugin_network_override.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart'
    show pluginDetailLocation;
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/settings/downloads_section.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_harness.dart';
import '../../support/import_harness.dart' show appContainer;
import '../../support/player_ui_harness.dart' show nodeOf, spokenText;
import '../../support/plugin_ui_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

const _themes = [('dark', true), ('light', false)];
const _waiting = DownloadEntryState.waiting;

Future<void> twice(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

/// What the settings store holds, as the download manager would read it.
Future<Map<String, String>> _stored(WidgetTester tester) async =>
    DriftSettingsStore(
      await appContainer(tester).read(libraryDatabaseProvider.future),
    ).readAll();

Future<void> _brightness(WidgetTester tester, {required bool dark}) async {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

Future<void> _openSettings(WidgetTester tester, {bool dark = false}) async {
  await _brightness(tester, dark: dark);
  await pumpGolpoApp(tester, location: AppRoutes.settings);
  await tester.scrollUntilVisible(
    find.byKey(wifiOnlySwitchKey),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  // Back a little, so the heading shows above the switch.
  await tester.drag(find.byType(Scrollable).first, const Offset(0, 140));
  await tester.pumpAndSettle();
}

ScenarioPlugin _sourcePlugin() {
  final p = pluginScenario.plugin('Mock Store');
  p.capabilities = {PluginCapability.source, PluginCapability.account};
  return p;
}

Future<void> _openDetail(WidgetTester tester, {bool dark = false}) async {
  await _brightness(tester, dark: dark);
  await openPluginScreen(tester, pluginDetailLocation(_sourcePlugin().id));
}

Finder _option(String pluginId, NetworkMode mode) =>
    find.byKey(pluginNetworkOptionKey(pluginId, mode));

Future<void> _choose(WidgetTester tester, String id, NetworkMode m) async {
  await tester.ensureVisible(_option(id, m));
  await tester.pumpAndSettle();
  await tester.tap(_option(id, m));
  await tester.pumpAndSettle();
}

Future<void> _scrollToOverride(WidgetTester tester, String id) async {
  await tester.dragUntilVisible(
    _option(id, NetworkMode.anyNetwork),
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.ensureVisible(_option(id, NetworkMode.anyNetwork));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGolpoFonts);

  group('Download over Wi-Fi only', () {
    testWidgets('is on by default, spoken with its state, at least 44 pt', (
      tester,
    ) async {
      await _openSettings(tester);
      expect(find.text('Downloads'), findsWidgets);
      expect(find.text(wifiOnlyExplanation), findsOneWidget);
      expect(
        spokenText(nodeOf(tester, wifiOnlySwitchKey)),
        'Download over Wi-Fi only, on',
      );
      expect(
        tester.getSize(find.byKey(wifiOnlySwitchKey)).height,
        greaterThanOrEqualTo(44),
      );
      expect(await _stored(tester), isNot(contains('downloads.wifiOnly')));
    });

    testWidgets('turning it off is stored and kept across a restart', (
      tester,
    ) async {
      await _openSettings(tester);
      await tester.tap(find.byKey(wifiOnlySwitchKey));
      await tester.pumpAndSettle();
      expect((await _stored(tester))['downloads.wifiOnly'], 'false');
      expect(
        spokenText(nodeOf(tester, wifiOnlySwitchKey)),
        'Download over Wi-Fi only, off',
      );
      await restartGolpoApp(tester, location: AppRoutes.settings);
      await tester.scrollUntilVisible(
        find.byKey(wifiOnlySwitchKey),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        spokenText(nodeOf(tester, wifiOnlySwitchKey)),
        'Download over Wi-Fi only, off',
      );
      // Back on: the default is not stored.
      await tester.tap(find.byKey(wifiOnlySwitchKey));
      await tester.pumpAndSettle();
      expect(await _stored(tester), isNot(contains('downloads.wifiOnly')));
    });

    testWidgets('the core policy reads what the switch stored', (tester) async {
      await _openSettings(tester);
      await tester.tap(find.byKey(wifiOnlySwitchKey));
      await tester.pumpAndSettle();
      final db = await appContainer(tester)
          .read(libraryDatabaseProvider.future);
      final settings = await DownloadNetworkSettings.load(
        DriftSettingsStore(db),
      );
      expect(settings.wifiOnly, isFalse);
    });
  });

  group('per-plugin override', () {
    testWidgets('is shown for a source plugin, default Use global setting', (
      tester,
    ) async {
      await _openDetail(tester);
      final id = _sourcePlugin().id;
      await _scrollToOverride(tester, id);
      expect(find.text('Download network'), findsOneWidget);
      for (final t in ['Use global setting', 'Wi-Fi only', 'Any network']) {
        expect(find.text(t), findsOneWidget);
      }
      expect(
        spokenText(
          nodeOf(tester, pluginNetworkOptionKey(id, NetworkMode.inherit)),
        ),
        contains('Downloads from Mock Store: Use global setting'),
      );
      for (final m in NetworkMode.values) {
        expect(tester.getSize(_option(id, m)).height, greaterThanOrEqualTo(44));
      }
    });

    testWidgets('a plugin that supplies no downloads has none', (tester) async {
      pluginScenario.plugin('Clock').capabilities = {PluginCapability.account};
      await openPluginScreen(
        tester,
        pluginDetailLocation(pluginScenario.plugin('Clock').id),
      );
      expect(find.text('Download network'), findsNothing);
    });

    testWidgets('a choice is stored, and the default removes the key', (
      tester,
    ) async {
      await _openDetail(tester);
      final id = _sourcePlugin().id;
      final key = DownloadNetworkSettings.pluginKey(id);
      await _scrollToOverride(tester, id);
      await _choose(tester, id, NetworkMode.anyNetwork);
      expect((await _stored(tester))[key], 'any');
      await _choose(tester, id, NetworkMode.wifiOnly);
      expect((await _stored(tester))[key], 'wifi');
      await _choose(tester, id, NetworkMode.inherit);
      expect(await _stored(tester), isNot(contains(key)));
    });

    testWidgets('removing the plugin clears its override', (tester) async {
      await _openDetail(tester);
      final id = _sourcePlugin().id;
      final container = appContainer(tester);
      final settings = await container.read(
        downloadNetworkSettingsProvider.future,
      );
      await settings.setMode(id, NetworkMode.anyNetwork);
      pluginScenario.host.removeResult = Removed(
        id,
        RemoveReport(signOut: RemoteSignOut.notNeeded, steps: const []),
      );
      await container.read(pluginActionsProvider.notifier).remove(id);
      expect(settings.modeOf(id), NetworkMode.inherit);
      expect(
        await _stored(tester),
        isNot(contains(DownloadNetworkSettings.pluginKey(id))),
      );
    });
  });

  group('Download now on cellular', () {
    Future<void> open(WidgetTester tester) async {
      await openDownloadsTab(tester);
      await twice(tester);
    }

    testWidgets('is offered only for the waiting-wifi reason', (tester) async {
      final s = downloadsScenario;
      s.controller.set([
        s.item('A', state: _waiting, reason: 'waiting-wifi'),
        s.item('B', state: _waiting, reason: 'waiting-network'),
        s.item('C', state: _waiting, reason: 'low-storage'),
        s.item('D', state: DownloadEntryState.queued),
        s.item('E', state: DownloadEntryState.paused, percent: 5),
        s.item('F'),
      ]);
      await open(tester);
      expect(find.text('Download now on cellular'), findsOneWidget);
      final a = s.controller.current.first.id;
      expect(find.byKey(downloadControlKey(a, 'cellular')), findsOneWidget);
    });

    testWidgets('is named with the title, 44 pt, and acts once on a double '
        'tap', (tester) async {
      final s = downloadsScenario;
      s.controller.set([
        s.item('Moby Dick', state: _waiting, reason: 'waiting-wifi'),
      ]);
      await open(tester);
      final handle = tester.ensureSemantics();
      expect(
        find.bySemanticsLabel('Download now on cellular Moby Dick'),
        findsOneWidget,
      );
      final id = s.controller.current.single.id;
      final button = find.byKey(downloadControlKey(id, 'cellular'));
      final size = tester.getSize(
        find.descendant(of: button, matching: find.byType(TextButton)),
      );
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
      s.controller.hold = Completer<void>();
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await twice(tester);
      expect(s.controller.calls, ['cellular:$id']);
      s.controller.hold!.complete();
      await twice(tester);
      handle.dispose();
    });
  });

  group('200% text on 320 pt and goldens', () {
    for (final (theme, dark) in _themes) {
      testWidgets('the Downloads section, $theme', tags: ['golden'], (
        tester,
      ) async {
        useDevice(tester, phone, textScale: 2, size: const Size(320, 1100));
        await _openSettings(tester, dark: dark);
        final handle = tester.ensureSemantics();
        try {
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/network_settings_section_$theme.png'),
          );
        } finally {
          handle.dispose();
        }
      });

      testWidgets('the plugin override, $theme', tags: ['golden'], (
        tester,
      ) async {
        useDevice(tester, phone, textScale: 2, size: const Size(320, 1100));
        await _openDetail(tester, dark: dark);
        await _scrollToOverride(tester, _sourcePlugin().id);
        await _choose(tester, _sourcePlugin().id, NetworkMode.wifiOnly);
        // Back a little, so the heading shows above the choices.
        await tester.drag(find.byKey(detailListKey), const Offset(0, 260));
        await tester.pumpAndSettle();
        final handle = tester.ensureSemantics();
        try {
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/network_settings_override_$theme.png'),
          );
        } finally {
          handle.dispose();
        }
      });
    }
  });
}

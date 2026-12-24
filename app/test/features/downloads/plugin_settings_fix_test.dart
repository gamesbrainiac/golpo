// Fixes for a plugin without an account (task DBR-208 of add-librivox-debrid;
// downloads spec "Fixes for a plugin without an account"): the host sentence
// with "Try again" and "Plugin settings" on the book screen and in a Downloads
// needs-attention row, 44 pt targets, no overflow at 200% text, and "Plugin
// settings" opens the plugin's detail screen. Regenerate the golden from the
// `app/` directory with:
//   fvm flutter test --update-goldens test/features/downloads/plugin_settings_fix_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/preparing_world.dart';
import '../../support/search_a11y_harness.dart';
import '../../theme/font_loader.dart';

Future<void> _bookWith(WidgetTester tester, String code) async {
  preparingWorld.descriptors.handler = (_) async =>
      StartDescriptorFailed(code, pluginHasAccount: false);
  useNarrowPhone(tester, height: 1100);
  await openFreeBookScreen(tester);
  useNarrowPhone(tester);
  await tester.pumpAndSettle();
  await tapBookButton(tester, 'Download');
  await tester.pumpAndSettle();
}

void _targetsAre44(WidgetTester tester, List<String> labels) {
  for (final label in labels) {
    final size = tester.getSize(
      find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(size.width, greaterThanOrEqualTo(44), reason: label);
    expect(size.height, greaterThanOrEqualTo(44), reason: label);
  }
}

void main() {
  setUpAll(loadGolpoFonts);

  const cases = <(String, String, List<String>)>[
    ('auth-required', "Check this plugin's settings", ['Plugin settings']),
    (
      'not-entitled',
      'LibriVox could not prepare this download. Its activity log says why.',
      ['Try again', 'Plugin settings'],
    ),
    (
      'network',
      'LibriVox could not be reached. Try again.',
      ['Try again', 'Plugin settings'],
    ),
  ];

  group('book screen at 200% text on 320 pt', () {
    for (final (code, sentence, buttons) in cases) {
      testWidgets('$code shows its sentence and $buttons', (tester) async {
        await _bookWith(tester, code);
        expect(tester.takeException(), isNull);
        expect(find.text(sentence), findsOneWidget);
        for (final b in buttons) {
          expect(find.text(b), findsOneWidget);
        }
        if (buttons.length == 1) {
          expect(find.text('Try again'), findsNothing);
        }
        expect(find.text('Download now'), findsNothing);
        _targetsAre44(tester, buttons);
      });
    }

    testWidgets('Plugin settings opens the plugin detail screen', (
      tester,
    ) async {
      await _bookWith(tester, 'not-entitled');
      await tester.tap(find.text('Plugin settings'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PluginDetailScreen>(find.byType(PluginDetailScreen))
            .pluginId,
        pluginScenario.plugin('LibriVox').id,
      );
    });

    testWidgets('Try again asks getDownload again', (tester) async {
      await _bookWith(tester, 'not-entitled');
      final calls = preparingWorld.descriptors.calls;
      preparingWorld.descriptors.handler = (_) async =>
          StartDescriptorFetched(preparedDescriptor());
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(preparingWorld.descriptors.calls, calls + 1);
      expect(find.text('Added to downloads'), findsOneWidget);
    });
  });

  group('Downloads tab at 200% text', () {
    const rows = <(String, String, List<String>)>[
      (
        'plugin-settings-auth-required',
        PluginSettingsAttentionFix.settingsOnly,
        ['Plugin settings', 'Remove'],
      ),
      (
        'plugin-settings-not-entitled',
        PluginSettingsAttentionFix.retryAndSettings,
        ['Try again', 'Plugin settings', 'Remove'],
      ),
      (
        'plugin-settings-network',
        PluginSettingsAttentionFix.retryAndSettings,
        ['Try again', 'Plugin settings', 'Remove'],
      ),
    ];
    for (final (code, fix, buttons) in rows) {
      testWidgets('$code offers $buttons', tags: ['golden'], (tester) async {
        useDevice(tester, phone, textScale: 2, size: const Size(320, 900));
        final s = downloadsScenario;
        s.controller.set([
          s.item(
            'Dracula',
            state: DownloadEntryState.needsAttention,
            reason: code,
            fix: fix,
            pluginId: pluginScenario.plugin('LibriVox').id,
          ),
        ]);
        await openDownloadsTab(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final b in buttons) {
          expect(find.text(b), findsOneWidget);
        }
        _targetsAre44(tester, buttons);
        if (code == 'plugin-settings-not-entitled') {
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/plugin_settings_fix_row.png'),
          );
          // "Try again" retries the entry.
          await tester.tap(
            find.byKey(
              downloadControlKey(s.controller.current.first.id, 'try-again'),
            ),
          );
          await tester.pump();
          expect(s.controller.calls, [
            'retry:${s.controller.current.first.id}',
          ]);
        }
      });
    }

    testWidgets('Plugin settings opens the plugin detail screen', (
      tester,
    ) async {
      useDevice(tester, phone, size: const Size(400, 1200));
      final s = downloadsScenario;
      s.controller.set([
        s.item(
          'Dracula',
          state: DownloadEntryState.needsAttention,
          reason: 'plugin-settings-auth-required',
          fix: PluginSettingsAttentionFix.settingsOnly,
          pluginId: pluginScenario.plugin('LibriVox').id,
        ),
      ]);
      await openDownloadsTab(tester);
      await tester.tap(find.text('Plugin settings'));
      // The tab has a clock-driven timer: no pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester
            .widget<PluginDetailScreen>(find.byType(PluginDetailScreen))
            .pluginId,
        pluginScenario.plugin('LibriVox').id,
      );
    });
  });
}

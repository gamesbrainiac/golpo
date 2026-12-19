// The "Texts" capability (task 6.12 of add-plugin-runtime; spec "Plugin list
// screen" and "Pre-install consent summary"): the chip on the plugin row, its
// screen reader label, and the consent line, at 200% text size, with goldens.
// Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/plugins/texts_capability_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart'
    show pluginListKey, pluginsLocation;
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/device_fixtures.dart';
import '../../support/player_ui_harness.dart';
import '../../support/plugin_ui_harness.dart';

const _textsLine =
    'Texts: find and download ebooks to read alongside audiobooks';

/// Gutenberg is a plugin declaring only `texts`.
void _gutenbergTexts() {
  pluginScenario.plugin('Gutenberg').capabilities = {PluginCapability.texts};
}

/// Opens the list and scrolls the Gutenberg row into view. At 200% the
/// intro text pushes rows past the built range, so the row is scrolled to.
Future<void> _openGutenbergRow(WidgetTester tester) async {
  await openPluginScreen(tester, pluginsLocation);
  final row = find.byKey(pluginRowKey(pluginScenario.plugin('Gutenberg').id));
  if (row.evaluate().isEmpty) {
    await tester.dragUntilVisible(
      row,
      find.byKey(pluginListKey),
      const Offset(0, -100),
    );
  }
  expect(row, findsOneWidget);
}

void main() {
  group('list chip', () {
    testWidgets('a plugin declaring texts shows the Texts chip', (
      tester,
    ) async {
      _gutenbergTexts();
      await openPluginScreen(tester, pluginsLocation);
      final id = pluginScenario.plugin('Gutenberg').id;
      expect(
        find.descendant(
          of: find.byKey(pluginRowKey(id)),
          matching: find.text('Texts'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the Texts chip is read as "Texts capability"', (tester) async {
      ensureScreenReader(tester);
      _gutenbergTexts();
      await openPluginScreen(tester, pluginsLocation);
      expect(
        find.bySemanticsLabel(capabilitySpoken(PluginCapability.texts)),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Texts capability'), findsOneWidget);
      releaseScreenReader();
    });

    testWidgets('the Texts chip is shown at 200% text size', (tester) async {
      useDevice(tester, phone, textScale: 2);
      _gutenbergTexts();
      await _openGutenbergRow(tester);
      expect(tester.takeException(), isNull);
      final id = pluginScenario.plugin('Gutenberg').id;
      expect(
        find.descendant(
          of: find.byKey(pluginRowKey(id)),
          matching: find.text('Texts'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'golden: the row with the Texts chip at 200%',
      tags: ['golden'],
      (tester) async {
        useDevice(tester, phone, textScale: 2);
        _gutenbergTexts();
        await _openGutenbergRow(tester);
        await expectLater(
          find.byKey(pluginRowKey(pluginScenario.plugin('Gutenberg').id)),
          matchesGoldenFile('goldens/texts_chip_row_200.png'),
        );
      },
    );
  });

  group('consent line', () {
    void textsConsent() {
      pluginScenario.consent
        ..capabilities = ['texts']
        ..network = ['www.gutenberg.org']
        ..secureStorage = false;
    }

    testWidgets('the consent sheet lists the texts line', (tester) async {
      textsConsent();
      await openConsentSheet(tester);
      await showsInConsent(tester, _textsLine);
      await showsInConsent(tester, 'www.gutenberg.org');
      expect(
        find.text('Stores sign-in tokens securely on this device'),
        findsNothing,
      );
    });

    testWidgets('the texts line is shown at 200% text size', (tester) async {
      useDevice(tester, phone, textScale: 2);
      textsConsent();
      await openConsentSheet(tester);
      expect(tester.takeException(), isNull);
      await showsInConsent(tester, _textsLine);
    });

    testWidgets(
      'golden: the consent sheet with the texts line at 200%',
      tags: ['golden'],
      (tester) async {
        useDevice(tester, phone, textScale: 2);
        textsConsent();
        await openConsentSheet(tester);
        await expectLater(
          find.byKey(consentSheetKey),
          matchesGoldenFile('goldens/texts_consent_200.png'),
        );
      },
    );
  });
}

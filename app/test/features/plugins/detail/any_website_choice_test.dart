// The switch "Allow any website" on a plugin's page and its warning
// (allow-any-host design D12, task 2.1). Regenerate the goldens from `app/`
// with:
//   fvm flutter test --update-goldens test/features/plugins/detail/any_website_choice_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_access_section.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_dialog.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_row.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/device_fixtures.dart';
import '../../../support/plugin_ui_harness.dart';
import '../../../theme/font_loader.dart';

const _name = 'Cloud Library';

Future<ScenarioPlugin> _open(
  WidgetTester tester, {
  bool allowed = false,
  bool keys = false,
}) async {
  final plugin = pluginScenario.plugin(_name)
    ..network = ['api.example.org', '*.files.example.org']
    ..signIn = []
    ..capabilities = {PluginCapability.search, PluginCapability.source}
    ..secureStorage = keys
    ..anyWebsiteAllowed = allowed;
  await openPluginScreen(tester, detailLocationOf(_name));
  await showInPluginDetail(tester, find.byType(PluginAnyWebsiteRow));
  return plugin;
}

Future<void> _turnOn(WidgetTester tester) async {
  await tester.tap(find.byKey(accessAllowAnyWebsiteKey));
  await tester.pumpAndSettle();
  expect(find.byKey(anyWebsiteDialogKey), findsOneWidget);
}

Future<void> _armed(WidgetTester tester) async {
  await tester.pump(anyWebsiteArmDelay);
  await tester.pumpAndSettle();
}

bool _on(WidgetTester tester) =>
    tester.widget<Switch>(find.byKey(accessAllowAnyWebsiteKey)).value;

void _dark(WidgetTester tester) {
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

/// Applied when the app is opened.
void _largeText() => device.textScale = 2;

void main() {
  setUpAll(loadGolpoFonts);

  group('turning it on', () {
    for (final (way, leave) in <(String, Future<void> Function(WidgetTester))>[
      ('Cancel', (t) => t.tap(find.byKey(anyWebsiteCancelKey))),
      ('a tap outside', (t) => t.tapAt(const Offset(4, 4))),
      ('back', (t) async => t.binding.handlePopRoute()),
    ]) {
      testWidgets('$way leaves it off', (tester) async {
        final plugin = await _open(tester);
        await _turnOn(tester);
        await _armed(tester);
        expect(plugin.anyWebsiteAllowed, isFalse, reason: 'before the answer');
        await leave(tester);
        await tester.pumpAndSettle();
        expect(find.byKey(anyWebsiteDialogKey), findsNothing);
        expect(find.byType(PluginAnyWebsiteRow), findsOneWidget);
        expect(plugin.anyWebsiteAllowed, isFalse);
        expect(_on(tester), isFalse);
      });
    }

    testWidgets('only its own button allows it, and not at once', (
      tester,
    ) async {
      final plugin = await _open(tester);
      await tester.tap(find.byKey(accessAllowAnyWebsiteKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(anyWebsiteConfirmKey), warnIfMissed: false);
      await tester.pump();
      expect(find.byKey(anyWebsiteDialogKey), findsOneWidget);
      await _armed(tester);
      await tester.tap(find.byKey(anyWebsiteConfirmKey));
      await tester.pumpAndSettle();
      expect(plugin.anyWebsiteAllowed, isTrue);
      expect(_on(tester), isTrue);
      expect(find.text(anyWebsiteByUserLine), findsOneWidget);
      expect(find.byKey(accessDomainKey('api.example.org')), findsOneWidget);
    });

    testWidgets('the warning names keys only when there may be some', (
      tester,
    ) async {
      await _open(tester);
      await _turnOn(tester);
      expect(
        find.text(
          'Cloud Library can then send anything it knows to any website: what '
          'you type into it and the books it looks up. Golpo does not check '
          'those websites.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a choice that cannot be stored is said and stays off', (
      tester,
    ) async {
      pluginScenario.host.canStoreAnyWebsite = false;
      await _open(tester);
      await _turnOn(tester);
      await _armed(tester);
      await tester.tap(find.byKey(anyWebsiteConfirmKey));
      await tester.pumpAndSettle();
      expect(find.text(allowAnyWebsiteFailedText(_name)), findsOneWidget);
      expect(_on(tester), isFalse);
    });
  });

  testWidgets('turning it off asks nothing', (tester) async {
    final plugin = await _open(tester, allowed: true);
    expect(_on(tester), isTrue);
    await tester.tap(find.byKey(accessAllowAnyWebsiteKey));
    await tester.pumpAndSettle();
    expect(find.byKey(anyWebsiteDialogKey), findsNothing);
    expect(plugin.anyWebsiteAllowed, isFalse);
    expect(find.byKey(accessAnyWebsiteKey), findsNothing);
  });

  test('the search sources sheet says it too', () {
    expect(
      SearchScreenText.domainsLine(['api.example.org'], anyWebsiteByUser: true),
      'Can contact any website (allowed by you), api.example.org',
    );
  });

  group('accessibility', () {
    testWidgets('a screen reader hears one switch and can flip it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      final node = tester.getSemantics(find.byType(PluginAnyWebsiteRow));
      expect(node.label, '$allowAnyWebsiteLabel. $allowAnyWebsiteHint');
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isToggled, Tristate.isFalse);
      expect(data.flagsCollection.isEnabled, Tristate.isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      tester.semantics.tap(find.semantics.byLabel(node.label));
      await tester.pumpAndSettle();
      expect(find.byKey(anyWebsiteDialogKey), findsOneWidget);
      handle.dispose();
    });

    testWidgets('48 px targets, also at 200 percent text, and nothing '
        'overflows', (tester) async {
      _largeText();
      await _open(tester, keys: true);
      final row = tester.getSize(find.byKey(accessAllowAnyWebsiteKey));
      expect(row.height, greaterThanOrEqualTo(48));
      expect(row.width, greaterThanOrEqualTo(48));
      await _turnOn(tester);
      await _armed(tester);
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      for (final key in [anyWebsiteCancelKey, anyWebsiteConfirmKey]) {
        final rect = tester.getRect(find.byKey(key));
        expect(rect.height, greaterThanOrEqualTo(48), reason: '$key');
        expect(rect.width, greaterThanOrEqualTo(48), reason: '$key');
        expect((Offset.zero & screen).expandToInclude(rect).size, screen);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('goldens', () {
    for (final (theme, dark) in [('light', false), ('dark', true)]) {
      for (final allowed in [false, true]) {
        final state = allowed ? 'on' : 'off';
        testWidgets('the card, $state, $theme', tags: ['golden'], (
          tester,
        ) async {
          if (dark) _dark(tester);
          await _open(tester, allowed: allowed);
          await expectLater(
            find.byKey(accessSectionKey),
            matchesGoldenFile('goldens/any_website_card_${state}_$theme.png'),
          );
        });
      }

      for (final (size, large) in [('', false), ('_200', true)]) {
        testWidgets('the warning$size, $theme', tags: ['golden'], (
          tester,
        ) async {
          if (dark) _dark(tester);
          if (large) _largeText();
          await _open(tester, keys: true);
          await _turnOn(tester);
          await _armed(tester);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/any_website_warning${size}_$theme.png'),
          );
        });
      }
    }
  });
}

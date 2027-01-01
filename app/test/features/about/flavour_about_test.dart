@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/about/about_text.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/about_harness.dart';
import '../../support/device_fixtures.dart';
import '../../support/settings_section.dart';
import '../../support/shell_harness.dart';

void main() {
  testWidgets('Settings shows the edition of the flavour this build is', (
    tester,
  ) async {
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    await openSettingsSection(tester, SettingsSection.about);

    expect(find.text(editionName(golpoFlavour)), findsOneWidget);
    expect(find.text(pluginInstallLine), findsOneWidget);
  });

  group('store edition', () {
    testWidgets(
      'states Store edition, version, build and the links line, no open channel',
      (tester) async {
        await pumpAbout(tester, flavour: Flavour.store);

        expect(find.text('Store edition'), findsOneWidget);
        expect(find.text('1.2.3 (45)'), findsOneWidget);
        expect(find.text(pluginInstallLine), findsOneWidget);
        expect(find.byKey(const ValueKey('about-open-line')), findsOneWidget);
        expect(
          aboutTexts(tester).where(
            (t) => RegExp(
              'open edition|releases|altstore|github',
              caseSensitive: false,
            ).hasMatch(t),
          ),
          isEmpty,
        );
      },
    );

    testWidgets('is announced to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpAbout(tester, flavour: Flavour.store);

      expect(find.bySemanticsLabel('Store edition'), findsOneWidget);
      expect(find.bySemanticsLabel('Version 1.2.3, build 45'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Plugins can be installed from links.'),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  group('open edition', () {
    testWidgets('states Open edition, version, build and the links line', (
      tester,
    ) async {
      await pumpAbout(tester, flavour: Flavour.open);

      expect(find.text('Open edition'), findsOneWidget);
      expect(find.text('Store edition'), findsNothing);
      expect(find.text('1.2.3 (45)'), findsOneWidget);
      expect(find.text('Plugins can be installed from links.'), findsOneWidget);
    });

    testWidgets('is announced to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpAbout(tester, flavour: Flavour.open);

      expect(find.bySemanticsLabel('Open edition'), findsOneWidget);
      expect(find.bySemanticsLabel('Version 1.2.3, build 45'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Plugins can be installed from links.'),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  for (final flavour in Flavour.values) {
    testWidgets('${flavour.name}: reflows at 200% with 48 pt actions', (
      tester,
    ) async {
      device.textScale = 2;
      await pumpAbout(tester, flavour: flavour);

      expect(tester.takeException(), isNull);
      expect(aboutTextTruncated(tester), isFalse);
      for (final size in aboutActionSizes(tester)) {
        expect(size.height, greaterThanOrEqualTo(48));
        expect(size.width, greaterThanOrEqualTo(48));
      }
    });

    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
        '${flavour.name} About, ${brightness.name}',
        tags: ['golden'],
        (tester) async {
          await pumpAbout(tester, flavour: flavour, brightness: brightness);
          await expectLater(
            find.byKey(const ValueKey('about')),
            matchesGoldenFile(
              'goldens/about_${flavour.name}_${brightness.name}.png',
            ),
          );
        },
      );
    }
  }
}

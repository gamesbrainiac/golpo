@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_harness.dart';
import '../../support/settings_section.dart';
import '../../support/shell_harness.dart';

ThemeMode _shown(WidgetTester tester) =>
    tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode!;

Future<String?> _stored() =>
    DriftSettingsStore(testLibrary.db).getString(themeModeSettingKey);

Future<void> _settle(WidgetTester tester) => tester.pumpAndSettle();

void main() {
  group('the one-time import of the old theme choice (LIB-118)', () {
    testWidgets('old value only: kept and copied into the store', (
      tester,
    ) async {
      await themeStore().save(ThemeMode.dark);
      await pumpGolpoApp(tester, settle: false);
      // First frame: the cache already says dark.
      expect(_shown(tester), ThemeMode.dark);
      await _settle(tester);
      expect(_shown(tester), ThemeMode.dark);
      expect(await _stored(), 'dark');
    });

    testWidgets('store value only: used, and the cache follows', (
      tester,
    ) async {
      await DriftSettingsStore(testLibrary.db)
          .setString(themeModeSettingKey, 'light');
      await pumpGolpoApp(tester);
      expect(_shown(tester), ThemeMode.light);
      expect(await themeStore().load(), ThemeMode.light);
    });

    testWidgets('both, different: the store wins and is not overwritten', (
      tester,
    ) async {
      await themeStore().save(ThemeMode.dark);
      await DriftSettingsStore(testLibrary.db)
          .setString(themeModeSettingKey, 'light');
      await pumpGolpoApp(tester);
      expect(_shown(tester), ThemeMode.light);
      expect(await _stored(), 'light');
      expect(await themeStore().load(), ThemeMode.light);
    });

    testWidgets('neither: System and no row written', (tester) async {
      await pumpGolpoApp(tester);
      expect(_shown(tester), ThemeMode.system);
      expect(await _stored(), isNull);
    });

    testWidgets('a corrupt old value is not imported', (tester) async {
      useThemeStore(_Junk());
      await pumpGolpoApp(tester);
      expect(_shown(tester), ThemeMode.system);
      expect(await _stored(), isNull);
    });

    testWidgets('restarts change nothing, and later choices survive', (
      tester,
    ) async {
      await themeStore().save(ThemeMode.dark);
      await pumpGolpoApp(tester);
      await restartGolpoApp(tester);
      await restartGolpoApp(tester);
      expect(_shown(tester), ThemeMode.dark);
      expect(await _stored(), 'dark');
      expect(await DriftSettingsStore(testLibrary.db).readAll(), {
        themeModeSettingKey: 'dark',
      });

      await restartGolpoApp(tester, location: AppRoutes.settings);
      await openSettingsSection(tester, SettingsSection.appearance);
      await tester.tap(themeOption('Light'));
      await _settle(tester);
      await restartGolpoApp(tester);
      expect(_shown(tester), ThemeMode.light);
      expect(await _stored(), 'light');
    });

    testWidgets('a store value changed by a restore is taken', (tester) async {
      await pumpGolpoApp(tester);
      await DriftSettingsStore(testLibrary.db)
          .setString(themeModeSettingKey, 'dark');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      await container.read(themeModeProvider.notifier).reloadFromStore();
      await _settle(tester);
      expect(_shown(tester), ThemeMode.dark);
      expect(await themeStore().load(), ThemeMode.dark);
    });
  });

  group('the Settings control reads and writes the store', () {
    testWidgets('each option round trips through the store', (tester) async {
      await pumpGolpoApp(tester, location: AppRoutes.settings);
      await openSettingsSection(tester, SettingsSection.appearance);
      for (final label in ['Dark', 'Light', 'System']) {
        await tester.tap(themeOption(label));
        await _settle(tester);
        expect(await _stored(), label.toLowerCase());
        expect(await themeStore().load(), themeModeNamed(label));
      }
    });

    testWidgets('the control shows the stored value', (tester) async {
      await DriftSettingsStore(testLibrary.db)
          .setString(themeModeSettingKey, 'dark');
      await pumpGolpoApp(tester, location: AppRoutes.settings);
      await openSettingsSection(tester, SettingsSection.appearance);
      expect(
        tester
            .getSemantics(themeOption('Dark'))
            .flagsCollection
            .isSelected
            .name,
        'isTrue',
      );
    });
  });
}

class _Junk implements ThemeModeStore {
  @override
  Future<ThemeMode?> load() async => null; // what a corrupt value loads as

  @override
  Future<void> save(ThemeMode mode) async {}
}

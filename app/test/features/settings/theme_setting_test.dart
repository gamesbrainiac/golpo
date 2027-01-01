import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/device_fixtures.dart';
import '../../support/settings_section.dart';
import '../../support/shell_checks.dart';
import '../../support/shell_harness.dart';

class _FailingStore implements ThemeModeStore {
  @override
  Future<ThemeMode?> load() async => throw StateError('disk unavailable');

  @override
  Future<void> save(ThemeMode mode) async =>
      throw StateError('disk unavailable');
}

Brightness _shown(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).first)).brightness;

void main() {
  const labels = ['System', 'Dark', 'Light'];

  group('each option selects and persists', () {
    for (final label in labels) {
      testWidgets(label, (tester) async {
        // Start from the opposite explicit choice so every option is a change.
        await themeStore().save(
          label == 'Dark' ? ThemeMode.light : ThemeMode.dark,
        );
        await pumpGolpoApp(tester, location: AppRoutes.settings);
        await openSettingsSection(tester, SettingsSection.appearance);
        await tester.tap(themeOption(label));
        await tester.pumpAndSettle();

        expect(await themeStore().load(), themeModeNamed(label));
        final selected = tester.getSemantics(themeOption(label));
        expect(selected.flagsCollection.isSelected.name, 'isTrue');

        await restartGolpoApp(tester, location: AppRoutes.settings);
        await openSettingsSection(tester, SettingsSection.appearance);
        final restored = tester.getSemantics(themeOption(label));
        expect(restored.flagsCollection.isSelected.name, 'isTrue');
      });
    }
  });

  testWidgets('the shared_preferences store round trips and ignores junk', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final store = SharedPreferencesThemeModeStore();
    expect(await store.load(), isNull);
    await store.save(ThemeMode.light);
    expect(await store.load(), ThemeMode.light);
    await SharedPreferencesAsync().setString(
      SharedPreferencesThemeModeStore.key,
      'sepia',
    );
    expect(await store.load(), isNull);
    expect(await loadThemeMode(store), ThemeMode.system);
  });

  testWidgets('an unknown stored value falls back to System', (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          SharedPreferencesThemeModeStore.key: 'sepia',
        });
    useThemeStore(SharedPreferencesThemeModeStore());
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    await openSettingsSection(tester, SettingsSection.appearance);
    expect(_shown(tester), Brightness.light);
    expect(
      tester.getSemantics(themeOption('System')).flagsCollection.isSelected,
      isNotNull,
    );
    expect(
      tester
          .getSemantics(themeOption('System'))
          .flagsCollection
          .isSelected
          .name,
      'isTrue',
    );
  });

  testWidgets('a failing store does not crash and falls back to System', (
    tester,
  ) async {
    useThemeStore(_FailingStore());
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    await openSettingsSection(tester, SettingsSection.appearance);
    expect(_shown(tester), Brightness.light);

    await tester.tap(themeOption('Dark'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The choice still applies for this session.
    expect(_shown(tester), Brightness.dark);
  });

  group('accessibility', () {
    testWidgets('options are labelled with their selected state', (
      tester,
    ) async {
      await pumpGolpoApp(tester, location: AppRoutes.settings);
      await openSettingsSection(tester, SettingsSection.appearance);
      for (final label in labels) {
        final node = tester.getSemantics(themeOption(label));
        expect(node.label, 'Theme: $label');
        expect(node.flagsCollection.isButton, isTrue);
        expect(
          node.flagsCollection.isSelected.name,
          label == 'System' ? 'isTrue' : 'isFalse',
        );
      }
    });

    for (final scale in [1.0, 2.0]) {
      for (final landscape in [false, true]) {
        testWidgets('tap targets are at least 44 high at ${scale}x, '
            '${landscape ? 'rail' : 'bar'}', (tester) async {
          useDevice(tester, phone, landscape: landscape, textScale: scale);
          await pumpGolpoApp(tester, location: AppRoutes.settings);
          await openSettingsSection(tester, SettingsSection.appearance);
          for (final label in labels) {
            final size = tester.getSize(themeOption(label));
            expect(size.height, greaterThanOrEqualTo(44));
            expect(size.width, greaterThanOrEqualTo(44));
          }
          expectNoClippedOrOverlappingText(tester);
        });
      }
    }
  });
}

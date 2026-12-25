@Timeout(Duration(seconds: 30))
library;

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  late LibraryDatabase db;
  late DriftSettingsStore store;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    store = DriftSettingsStore(db);
  });
  tearDown(() => db.close());

  test('old value only: copied into the store', () async {
    expect(await adoptLegacyThemeMode(store, 'dark'), 'dark');
    expect(await store.getString(themeModeSettingKey), 'dark');
  });

  test('store value only: kept', () async {
    await store.setString(themeModeSettingKey, 'light');
    expect(await adoptLegacyThemeMode(store, null), 'light');
    expect(await store.getString(themeModeSettingKey), 'light');
  });

  test('both, different: the store wins and is not rewritten', () async {
    await store.setString(themeModeSettingKey, 'light');
    expect(await adoptLegacyThemeMode(store, 'dark'), 'light');
    expect(await store.getString(themeModeSettingKey), 'light');
  });

  test('neither: nothing is written', () async {
    expect(await adoptLegacyThemeMode(store, null), isNull);
    expect(await store.readAll(), isEmpty);
  });

  test('a corrupt old value is not imported', () async {
    expect(await adoptLegacyThemeMode(store, 'sepia'), isNull);
    expect(await store.readAll(), isEmpty);
  });

  test('an unrecognised store value is left alone', () async {
    await store.setString(themeModeSettingKey, 'sepia');
    expect(await adoptLegacyThemeMode(store, 'dark'), isNull);
    expect(await store.getString(themeModeSettingKey), 'sepia');
  });

  test('running again changes nothing', () async {
    await adoptLegacyThemeMode(store, 'dark');
    await adoptLegacyThemeMode(store, 'light');
    await adoptLegacyThemeMode(store, 'dark');
    expect(await store.readAll(), {themeModeSettingKey: 'dark'});
  });

  test('the theme mode travels in a backup', () {
    expect(isBackupSettingExcluded(themeModeSettingKey, 'dark'), isFalse);
  });
}

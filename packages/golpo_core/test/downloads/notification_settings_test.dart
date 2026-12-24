// The three download notification switches (task 3.26 of
// add-search-and-downloads): on by default, only an "off" is stored, a failing
// store reads as on, and the keys travel in backups (they are not the
// download network settings, which stay out).
@Timeout(Duration(seconds: 30))
library;

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  late LibraryDatabase db;
  late DriftSettingsStore store;
  late DownloadNotificationSettings settings;

  setUp(() {
    db = LibraryDatabase(NativeDatabase.memory());
    store = DriftSettingsStore(db);
    settings = DownloadNotificationSettings(store);
  });
  tearDown(() => db.close());

  test('every switch is on when nothing is stored', () async {
    expect(await settings.all(), {
      DownloadNotificationType.progress: true,
      DownloadNotificationType.finished: true,
      DownloadNotificationType.attention: true,
    });
  });

  test('an off is stored under its own key and leaves the others on', () async {
    await settings.setOn(DownloadNotificationType.finished, on: false);
    expect(await store.readAll(), {'downloads.notify.finished': 'false'});
    expect(await settings.isOn(DownloadNotificationType.finished), isFalse);
    expect(await settings.isOn(DownloadNotificationType.progress), isTrue);
    expect(await settings.isOn(DownloadNotificationType.attention), isTrue);
  });

  test('turning a switch back on removes its row', () async {
    await settings.setOn(DownloadNotificationType.attention, on: false);
    await settings.setOn(DownloadNotificationType.attention, on: true);
    expect(await store.readAll(), isEmpty);
    expect(await settings.isOn(DownloadNotificationType.attention), isTrue);
  });

  test('a garbled value reads as the default, on', () async {
    await store.setString('downloads.notify.progress', 'maybe');
    expect(await settings.isOn(DownloadNotificationType.progress), isTrue);
  });

  test('a failing store reads as on', () async {
    await db.close();
    expect(await settings.isOn(DownloadNotificationType.progress), isTrue);
    db = LibraryDatabase(NativeDatabase.memory());
  });

  test('the keys are distinct and in no way the network settings', () {
    final keys = {
      for (final t in DownloadNotificationType.values) t.settingKey,
    };
    expect(keys, hasLength(3));
    for (final key in keys) {
      expect(key, startsWith('downloads.notify.'));
      expect(key, isNot(DownloadNetworkSettings.wifiOnlyKey));
      expect(key.startsWith(DownloadNetworkSettings.pluginKeyPrefix), isFalse);
    }
  });

  test('backups carry the switches: they are not excluded', () {
    for (final type in DownloadNotificationType.values) {
      expect(isBackupSettingExcluded(type.settingKey, 'false'), isFalse);
    }
    // The network settings still are.
    expect(isBackupSettingExcluded('downloads.wifiOnly', 'false'), isTrue);
  });
}

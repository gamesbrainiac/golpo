@Timeout(Duration(seconds: 30))
library;

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  late LibraryDatabase db;
  late ListeningSetting setting;

  setUp(() {
    db = LibraryDatabase(NativeDatabase.memory());
    setting = ListeningSetting(DriftSettingsStore(db));
  });
  tearDown(() => db.close());

  test('is off until the listener turns it on', () async {
    expect(await setting.isOn(), isFalse);
    await setting.setOn(on: true);
    expect(await setting.isOn(), isTrue);
    await setting.setOn(on: false);
    expect(await setting.isOn(), isFalse);
    expect(await DriftSettingsStore(db).getString(listeningSettingKey), isNull);
  });

  test('watch follows the switch', () async {
    final seen = <bool>[];
    final sub = setting.watch().listen(seen.add);
    await pumpEventQueue();
    await setting.setOn(on: true);
    await pumpEventQueue();
    await setting.setOn(on: false);
    await pumpEventQueue();
    await sub.cancel();
    expect(seen, [false, true, false]);
  });

  test('the switch stays out of a backup', () {
    expect(isBackupSettingExcluded(listeningSettingKey, 'true'), isTrue);
    expect(isBackupSettingExcluded('companion.reader.size', '3'), isFalse);
  });
}

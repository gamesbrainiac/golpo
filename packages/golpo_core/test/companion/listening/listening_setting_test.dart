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

  test(
    'unasked until the listener chooses, and both choices are kept',
    () async {
      expect(await setting.choice(), ListeningChoice.unasked);
      await setting.setOn(on: true);
      expect(await setting.choice(), ListeningChoice.on);
      await setting.setOn(on: false);
      expect(await setting.choice(), ListeningChoice.off);
    },
  );

  test('declined languages are kept, sorted, and forgotten', () async {
    expect(await setting.declinedLanguages(), isEmpty);
    await setting.declineLanguage('fr');
    await setting.declineLanguage('de');
    await setting.declineLanguage('fr');
    expect(await setting.declinedLanguages(), {'de', 'fr'});
    await setting.forgetDeclined();
    expect(await setting.declinedLanguages(), isEmpty);
    expect(isBackupSettingExcluded(listeningDeclinedKey, 'de'), isTrue);
  });

  test('what an installation before LOC-612 has stored', () async {
    final store = DriftSettingsStore(db);
    // On was a row with "true". Never touched was no row, and so was off.
    await store.setString('companion.listening', 'true');
    expect(await setting.choice(), ListeningChoice.on);
    await store.remove('companion.listening');
    expect(await setting.choice(), ListeningChoice.unasked);
    await store.setString('companion.listening', 'perhaps');
    expect(await setting.choice(), ListeningChoice.unasked);
  });

  test('the switch stays out of a backup', () {
    expect(isBackupSettingExcluded(listeningSettingKey, 'true'), isTrue);
    expect(isBackupSettingExcluded(listeningSettingKey, 'false'), isTrue);
    expect(isBackupSettingExcluded('companion.reader.size', '3'), isFalse);
  });
}

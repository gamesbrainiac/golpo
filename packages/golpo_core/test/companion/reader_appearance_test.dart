@Timeout(Duration(seconds: 30))
library;

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  late LibraryDatabase db;
  late DriftSettingsStore store;
  late ReaderAppearanceSettings settings;

  setUp(() {
    db = LibraryDatabase(NativeDatabase.memory());
    store = DriftSettingsStore(db);
    settings = ReaderAppearanceSettings(store);
  });
  tearDown(() => db.close());

  test('steps run 80 to 250 percent, at least eight, default 100', () {
    expect(ReaderAppearance.fontPercents.length, greaterThanOrEqualTo(8));
    expect(ReaderAppearance.fontPercents.first, 80);
    expect(ReaderAppearance.fontPercents.last, 250);
    expect(const ReaderAppearance().fontPercent, 100);
    expect(
      ReaderAppearance.maxFontStep,
      ReaderAppearance.fontPercents.length - 1,
    );
  });

  test('the font step is clamped', () {
    expect(const ReaderAppearance(fontStep: -4).fontStep, 0);
    expect(const ReaderAppearance(fontStep: 99).fontPercent, 250);
    expect(const ReaderAppearance(fontStep: 0).canDecrease, isFalse);
    expect(const ReaderAppearance(fontStep: 9).canIncrease, isFalse);
  });

  test('nothing stored gives the defaults', () async {
    expect(await settings.load(), const ReaderAppearance());
  });

  test('a saved appearance round trips', () async {
    const chosen = ReaderAppearance(
      fontStep: 7,
      typeface: ReaderTypeface.sans,
      lineSpacing: ReaderLineSpacing.relaxed,
      margin: ReaderMargin.wide,
    );
    await settings.save(chosen);
    // A second reader (another book's Text tab) sees the same values.
    expect(await ReaderAppearanceSettings(store).load(), chosen);
  });

  test('unknown or out of range values fall back field by field', () async {
    await store.setString(readerFontStepSettingKey, '42');
    await store.setString(readerTypefaceSettingKey, 'sans');
    await store.setString(readerLineSpacingSettingKey, 'huge');
    await store.setString(readerMarginSettingKey, '');
    expect(
      await settings.load(),
      const ReaderAppearance(typeface: ReaderTypeface.sans),
    );
    await store.setString(readerFontStepSettingKey, 'big');
    expect((await settings.load()).fontStep, ReaderAppearance.defaultFontStep);
    await store.setString(readerFontStepSettingKey, '-1');
    expect((await settings.load()).fontStep, ReaderAppearance.defaultFontStep);
  });

  test('reset removes the rows', () async {
    await settings.save(const ReaderAppearance(fontStep: 5));
    await settings.reset();
    expect(await settings.load(), const ReaderAppearance());
    expect(await store.getString(readerFontStepSettingKey), isNull);
  });

  test('watch emits now and after each change, without repeats', () async {
    final seen = <ReaderAppearance>[];
    final sub = settings.watch().listen(seen.add);
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 50));
    await settle();
    expect(seen, [const ReaderAppearance()]);
    await store.setString(readerTypefaceSettingKey, 'sans');
    await settle();
    await store.setInt(readerFontStepSettingKey, 4);
    await settle();
    await store.setString(readerMarginSettingKey, 'medium');
    await settle();
    await sub.cancel();
    expect(seen, [
      const ReaderAppearance(),
      const ReaderAppearance(typeface: ReaderTypeface.sans),
      const ReaderAppearance(typeface: ReaderTypeface.sans, fontStep: 4),
    ]);
  });

  test('the keys stay in a backup', () {
    for (final key in [
      readerFontStepSettingKey,
      readerTypefaceSettingKey,
      readerLineSpacingSettingKey,
      readerMarginSettingKey,
    ]) {
      expect(isBackupSettingExcluded(key, 'x'), isFalse, reason: key);
    }
  });
}

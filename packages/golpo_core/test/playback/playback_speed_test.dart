import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  group('PlaybackSpeed.of', () {
    test('bounds are inclusive', () {
      expect(PlaybackSpeed.of(0.5).value, 0.5);
      expect(PlaybackSpeed.of(4.0).value, 4.0);
      expect(PlaybackSpeed.min.value, 0.5);
      expect(PlaybackSpeed.max.value, 4.0);
      expect(PlaybackSpeed.normal.value, 1.0);
    });

    test('clamps out-of-range values', () {
      for (final (input, expected) in [
        (0.0, 0.5),
        (0.49, 0.5),
        (-1.0, 0.5),
        (4.01, 4.0),
        (5.0, 4.0),
        (1e300, 4.0),
        (-1e300, 0.5),
      ]) {
        expect(PlaybackSpeed.of(input).value, expected, reason: '$input');
      }
    });

    test('snaps to the nearest 0.05, halfway up', () {
      for (final (input, expected) in [
        (1.0, 1.0),
        (1.02, 1.0),
        (1.024, 1.0),
        (1.026, 1.05),
        (1.37, 1.35),
        (1.38, 1.4),
        (1.349999, 1.35),
        (0.52, 0.5),
        (0.53, 0.55),
        (3.98, 4.0),
        (3.97, 3.95),
      ]) {
        expect(PlaybackSpeed.of(input).value, expected, reason: '$input');
      }
    });

    test('non-finite input falls back to normal speed', () {
      expect(PlaybackSpeed.of(double.nan), PlaybackSpeed.normal);
      expect(PlaybackSpeed.of(double.infinity), PlaybackSpeed.normal);
      expect(PlaybackSpeed.of(double.negativeInfinity), PlaybackSpeed.normal);
    });

    test('every step from 0.5 to 4.0 is its own exact decimal', () {
      for (var h = 50; h <= 400; h += 5) {
        final speed = PlaybackSpeed.of(h / 100);
        expect(speed.hundredths, h);
        expect(speed.value, double.parse((h / 100).toStringAsFixed(2)));
        expect(PlaybackSpeed.of(speed.value), speed);
      }
    });
  });

  group('stepping', () {
    test('up and down move by 0.05 and stop at the bounds', () {
      expect(PlaybackSpeed.of(1.0).up.value, 1.05);
      expect(PlaybackSpeed.of(1.0).down.value, 0.95);
      expect(PlaybackSpeed.max.up, PlaybackSpeed.max);
      expect(PlaybackSpeed.min.down, PlaybackSpeed.min);
      expect(PlaybackSpeed.of(3.95).up, PlaybackSpeed.max);
      expect(PlaybackSpeed.of(0.55).down, PlaybackSpeed.min);
    });

    test('1.05 plus a step is exactly 1.10 and labelled so', () {
      final speed = PlaybackSpeed.of(1.05).up;
      expect(speed.value, 1.1);
      expect(speed.label, '1.1x');
      expect(speed.hundredths, 110);
    });

    test('70 steps up and down do not drift', () {
      var speed = PlaybackSpeed.min;
      for (var i = 1; i <= 70; i++) {
        speed = speed.up;
        expect(speed.hundredths, 50 + 5 * i);
        expect(speed.value, (50 + 5 * i) / 100);
      }
      expect(speed.value, 4.0);
      expect(speed, PlaybackSpeed.max);
      for (var i = 69; i >= 0; i--) {
        speed = speed.down;
        expect(speed.hundredths, 50 + 5 * i);
      }
      expect(speed.value, 0.5);
      expect(speed, PlaybackSpeed.min);
    });
  });

  group('label', () {
    test('follows the spec: one decimal, two when needed, then x', () {
      for (final (input, label) in [
        (0.5, '0.5x'),
        (0.55, '0.55x'),
        (1.0, '1.0x'),
        (1.05, '1.05x'),
        (1.2, '1.2x'),
        (1.35, '1.35x'),
        (2.0, '2.0x'),
        (3.95, '3.95x'),
        (4.0, '4.0x'),
      ]) {
        expect(PlaybackSpeed.of(input).label, label);
        expect('${PlaybackSpeed.of(input)}', label);
      }
    });
  });

  group('value type', () {
    test('equality, ordering and hashing use the hundredths', () {
      expect(PlaybackSpeed.of(1.2), PlaybackSpeed.of(1.21));
      expect(PlaybackSpeed.of(1.2).hashCode, PlaybackSpeed.of(1.2).hashCode);
      expect(PlaybackSpeed.of(1.2), isNot(PlaybackSpeed.of(1.25)));
      expect(PlaybackSpeed.of(1.2).compareTo(PlaybackSpeed.of(1.25)), -1);
      expect(PlaybackSpeed.fromHundredths(123), PlaybackSpeed.of(1.25));
      expect(PlaybackSpeed.fromHundredths(9000), PlaybackSpeed.max);
    });
  });

  group('settings stores', () {
    test('in memory: starts at 1.0x and keeps the last value', () async {
      final store = InMemoryPlaybackSettingsStore();
      expect(await store.defaultSpeed(), PlaybackSpeed.normal);
      await store.setDefaultSpeed(PlaybackSpeed.of(1.25));
      expect(await store.defaultSpeed(), PlaybackSpeed.of(1.25));
    });

    test('on the library settings table: survives a reopen', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = LibraryPlaybackSettingsStore(db);
      expect(await store.defaultSpeed(), PlaybackSpeed.normal);
      await store.setDefaultSpeed(PlaybackSpeed.of(1.35));
      await store.setDefaultSpeed(PlaybackSpeed.of(1.4));
      expect(
        await LibraryPlaybackSettingsStore(db).defaultSpeed(),
        PlaybackSpeed.of(1.4),
      );
      final rows = await db.select(db.settings).get();
      expect(rows.map((r) => (r.key, r.value)), [
        (LibraryPlaybackSettingsStore.key, '140'),
      ]);
    });
  });
}

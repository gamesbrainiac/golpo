@Tags(['playback-engine'])
library;

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

Duration _s(int s) => Duration(seconds: s);
Duration _ms(int ms) => Duration(milliseconds: ms);

void main() {
  group('standard table', () {
    final policy = SmartRewindPolicy.standard();

    // (pause, rewind) just below, at and just above each threshold.
    final cases = <(Duration, Duration)>[
      (Duration.zero, Duration.zero),
      (_ms(9999), Duration.zero),
      (_s(10), _s(5)),
      (_ms(10001), _s(5)),
      (_ms(59999), _s(5)),
      (_s(60), _s(10)),
      (_ms(60001), _s(10)),
      (_ms(599999), _s(10)),
      (const Duration(minutes: 10), _s(15)),
      (_ms(600001), _s(15)),
      (const Duration(minutes: 59, seconds: 59, milliseconds: 999), _s(15)),
      (const Duration(hours: 1), _s(30)),
      (const Duration(hours: 1, milliseconds: 1), _s(30)),
      (const Duration(days: 30), _s(30)),
    ];
    for (final (pause, rewind) in cases) {
      test('a pause of $pause rewinds $rewind', () {
        expect(policy.rewindFor(pause), rewind);
      });
    }

    test('a negative pause (clock set back) rewinds nothing', () {
      expect(policy.rewindFor(const Duration(hours: -3)), Duration.zero);
    });

    test('is on by default and equals itself', () {
      expect(policy.enabled, isTrue);
      expect(policy, SmartRewindPolicy.standard());
      expect(policy.hashCode, SmartRewindPolicy.standard().hashCode);
    });
  });

  group('custom table', () {
    test('uses its own thresholds and amounts', () {
      final policy = SmartRewindPolicy(
        steps: [
          SmartRewindStep(under: _s(30), rewind: _s(2)),
          SmartRewindStep(under: _s(300), rewind: _s(20)),
        ],
        beyond: _s(45),
      );
      expect(policy.rewindFor(_s(29)), _s(2));
      expect(policy.rewindFor(_s(30)), _s(20));
      expect(policy.rewindFor(_s(299)), _s(20));
      expect(policy.rewindFor(_s(300)), _s(45));
    });

    test('an empty table is one amount for every pause', () {
      final policy = SmartRewindPolicy(steps: const [], beyond: _s(7));
      expect(policy.rewindFor(Duration.zero), _s(7));
      expect(policy.rewindFor(const Duration(hours: 5)), _s(7));
    });

    test('is disabled by withEnabled(false) and back', () {
      final off = SmartRewindPolicy.standard().withEnabled(false);
      expect(off.enabled, isFalse);
      expect(off.rewindFor(const Duration(hours: 2)), Duration.zero);
      expect(off.withEnabled(true), SmartRewindPolicy.standard());
    });

    test('the step list cannot be changed afterwards', () {
      final steps = [SmartRewindStep(under: _s(10), rewind: _s(1))];
      final policy = SmartRewindPolicy(steps: steps, beyond: _s(2));
      steps.clear();
      expect(policy.steps, hasLength(1));
      expect(
        () => policy.steps.add(SmartRewindStep(under: _s(20), rewind: _s(1))),
        throwsUnsupportedError,
      );
    });
  });

  group('validation', () {
    test('rejects descending thresholds', () {
      expect(
        () => SmartRewindPolicy(
          steps: [
            SmartRewindStep(under: _s(60), rewind: _s(5)),
            SmartRewindStep(under: _s(10), rewind: _s(1)),
          ],
          beyond: _s(9),
        ),
        throwsArgumentError,
      );
    });

    test('rejects equal thresholds', () {
      expect(
        () => SmartRewindPolicy(
          steps: [
            SmartRewindStep(under: _s(10), rewind: _s(5)),
            SmartRewindStep(under: _s(10), rewind: _s(1)),
          ],
          beyond: _s(9),
        ),
        throwsArgumentError,
      );
    });

    test('rejects a zero or negative threshold', () {
      for (final under in [Duration.zero, _s(-5)]) {
        expect(
          () => SmartRewindPolicy(
            steps: [SmartRewindStep(under: under, rewind: _s(1))],
            beyond: _s(9),
          ),
          throwsArgumentError,
        );
      }
    });

    test('rejects a negative amount in a step or beyond', () {
      expect(
        () => SmartRewindPolicy(
          steps: [SmartRewindStep(under: _s(10), rewind: _s(-1))],
          beyond: _s(9),
        ),
        throwsArgumentError,
      );
      expect(
        () => SmartRewindPolicy(steps: const [], beyond: _s(-1)),
        throwsArgumentError,
      );
    });

    test('accepts a zero amount', () {
      expect(
        SmartRewindPolicy(
          steps: [SmartRewindStep(under: _s(10), rewind: Duration.zero)],
          beyond: Duration.zero,
        ).rewindFor(_s(100)),
        Duration.zero,
      );
    });
  });

  group('text form', () {
    test('round-trips the standard and a disabled custom policy', () {
      final custom = SmartRewindPolicy(
        enabled: false,
        steps: [SmartRewindStep(under: _s(30), rewind: _s(2))],
        beyond: _s(45),
      );
      for (final policy in [SmartRewindPolicy.standard(), custom]) {
        expect(SmartRewindPolicy.decode(policy.encode()), policy);
      }
      expect(
        SmartRewindPolicy.standard().encode(),
        '1;10000:0,60000:5000,'
        '600000:10000,3600000:15000;30000',
      );
    });

    test('rejects malformed text', () {
      for (final text in [
        '',
        'x',
        '1;;',
        '2;;1000',
        '1;10:5;abc',
        '1;60000:1000,10000:1000;5',
        '1;10000:-5;5',
        '1;10000;5',
      ]) {
        expect(
          () => SmartRewindPolicy.decode(text),
          throwsFormatException,
          reason: text,
        );
      }
    });
  });

  group('settings stores', () {
    test('in memory: boost off and standard table until set', () async {
      final store = InMemoryPlaybackSettingsStore();
      expect(await store.volumeBoost(), isFalse);
      expect(await store.smartRewind(), SmartRewindPolicy.standard());
      await store.setVolumeBoost(on: true);
      final off = SmartRewindPolicy.standard().withEnabled(false);
      await store.setSmartRewind(off);
      expect(await store.volumeBoost(), isTrue);
      expect(await store.smartRewind(), off);
    });

    test('on the library settings table: survive a reopen', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = LibraryPlaybackSettingsStore(db);
      expect(await store.volumeBoost(), isFalse);
      expect(await store.smartRewind(), SmartRewindPolicy.standard());
      final custom = SmartRewindPolicy(
        steps: [SmartRewindStep(under: _s(30), rewind: _s(2))],
        beyond: _s(45),
      );
      await store.setVolumeBoost(on: true);
      await store.setSmartRewind(custom);
      final reopened = LibraryPlaybackSettingsStore(db);
      expect(await reopened.volumeBoost(), isTrue);
      expect(await reopened.smartRewind(), custom);
      await reopened.setVolumeBoost(on: false);
      expect(await store.volumeBoost(), isFalse);
    });

    test('a corrupt stored policy reads as the standard table', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.settings)
          .insert(
            SettingsCompanion.insert(
              key: LibraryPlaybackSettingsStore.smartRewindKey,
              value: 'garbage',
            ),
          );
      expect(
        await LibraryPlaybackSettingsStore(db).smartRewind(),
        SmartRewindPolicy.standard(),
      );
    });
  });
}

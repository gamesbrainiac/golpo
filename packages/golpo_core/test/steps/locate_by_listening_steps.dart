/// Steps of `features/locate-by-listening/` that run without a screen.
///
/// A step that throws [UnimplementedError] belongs to a scenario that is still
/// deferred; the task that implements the scenario makes it real.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/playback_backup_device.dart';
import 'registry.dart';

/// Registers the locate-by-listening steps.
void registerLocateByListeningSteps(StepRegistry registry) {
  for (final text in _deferred) {
    registry.define(text, (ctx, args) => throw UnimplementedError(text));
  }
  registry
    ..define('a backup made while the switch was on', (ctx, args) async {
      final world = _SwitchBackup.of(ctx);
      await ListeningSetting(world.source.settingsStore).setOn(on: true);
      expect(await ListeningSetting(world.source.settingsStore).isOn(), isTrue);
    })
    ..define('it is restored on another device', (ctx, args) async {
      final world = _SwitchBackup.of(ctx);
      await world.target.import(
        await world.source.export(),
        BackupImportMode.merge,
      );
    })
    ..define('the switch is off there', (ctx, args) async {
      final world = _SwitchBackup.of(ctx);
      expect(
        await ListeningSetting(world.target.settingsStore).isOn(),
        isFalse,
      );
      // The row is not even in the restored settings.
      expect(
        await world.target.settingsStore.getString(listeningSettingKey),
        isNull,
      );
    });
}

/// Two devices: the first makes the backup, the second restores it.
final class _SwitchBackup {
  final PlaybackBackupDevice source = PlaybackBackupDevice();
  final PlaybackBackupDevice target = PlaybackBackupDevice();

  static _SwitchBackup of(ScenarioContext ctx) {
    final existing = ctx.state['listeningBackup'] as _SwitchBackup?;
    if (existing != null) return existing;
    final world = _SwitchBackup();
    addTearDown(() async {
      await world.source.close();
      await world.target.close();
    });
    return ctx.state['listeningBackup'] = world;
  }
}

/// Steps of scenarios that are still deferred.
const _deferred = <String>[
  'a recognition is running',
  'the listener switches the feature off',
  'the recognition is cancelled and no place is stored',
  'a book paused at 12:00 of a chapter',
  'Golpo listens',
  "the audio given to the system is 11:45 to 12:00 of that book's file",
  'the device is offline and the language data is installed',
  'the listener asks for "Find my place"',
  'the place is found as when online',
  'a recognition ends, with or without a result',
  'neither the audio window nor the recognised words are in the database, the logs, a backup or a file',
  'the part of the book before the position is not downloaded or its file is missing',
  'Golpo would listen',
  'no recognition starts, and on request the listener reads that this part is not on the device',
  'the sleep timer is fading the sound or has just paused the book',
  'the Text tab is showing',
  'no recognition starts',
  'the listener leaves the app or the screen goes off',
  'the recognition is cancelled and nothing changes',
  'a recognition that a pause started',
  'the listener plays on, seeks or opens another book',
  'a place was found at 12:00 of the chapter',
  'the listener pauses at 12:40',
  'no recognition runs',
  'the device is in low power mode',
  'the listener pauses with the Text tab showing',
  'no recognition runs, and "Find my place" still works',
  'the device reports that it is hot',
  'a recognition has no result after 10 seconds',
  'it is cancelled, nothing changes and the controls worked all the time',
  'the estimate is 40 paragraphs behind the narrator',
  'the listener pauses and the words are found once in the matched chapter',
  'the marker moves to the paragraph being read and later positions follow from there',
  'the recognised words stand in two places of the text',
  'the search ends',
  'the result is not sure and the estimate does not change',
  'the window holds only music, silence or words that are not in the text',
  'the estimate does not change',
  'the listener marked 10:00 as paragraph 30',
  'listening at 12:00 finds paragraph 25',
  "the listener's point is unchanged and the automatic one is not stored",
  'an automatic point at 12:00 for paragraph 40',
  'the listener marks 11:00 as paragraph 50',
  "the listener's point is stored and the automatic one is gone",
  'a place was found by listening',
  'Golpo is closed and opened again',
  'the estimate still uses it',
  'a backup is made and restored',
  "the listener's own points are there and the automatic ones are not",
  'chapters 3 and 5 have automatic points',
  'the match of chapter 5 changes',
  'the automatic points of chapter 5 are gone and those of chapter 3 stay',
  'the text is unlinked and its file is kept',
  "the automatic points are gone and the listener's own points are kept for a new link",
];

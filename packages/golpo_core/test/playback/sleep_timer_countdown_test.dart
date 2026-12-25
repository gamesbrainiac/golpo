@Tags(['sleep-timer'])
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import '../steps/playback_world.dart';
import '../steps/registry.dart';

void main() {
  late PlaybackWorld world;
  late SleepTimer timer;
  late FakeLocalNotifier notifier;
  late InMemoryPlaybackSettingsStore settings;
  late SleepTimerCountdown countdown;
  var screen = true;

  const second = Duration(seconds: 1);

  Future<void> start({bool permission = true}) async {
    notifier = FakeLocalNotifier(
      permission
          ? NotificationPermissionStatus.granted
          : NotificationPermissionStatus.denied,
    );
    settings = InMemoryPlaybackSettingsStore();
    countdown = SleepTimerCountdown(
      timer: timer,
      engine: world.engine,
      notifications: SleepTimerNotifications(
        notifier: notifier,
        settings: settings,
      ),
      actions: notifier.taps,
      screenOn: () => screen,
    );
    addTearDown(countdown.dispose);
  }

  Future<void> pass(Duration by) async {
    await world.advance(by);
    await countdown.settled;
  }

  LocalNotification? shown() => notifier.active[sleepTimerNotificationId];

  setUp(() async {
    screen = true;
    world = PlaybackWorld.of(ScenarioContext())
      ..defineBook(const [Duration(hours: 10)]);
    timer = SleepTimer(engine: world.engine, clock: world.clock);
    addTearDown(timer.dispose);
    await world.play();
    await start();
  });

  test('nothing shows before the last 5 minutes', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 4, seconds: 59));
    expect(shown(), isNull);
    expect(notifier.shown, isEmpty);
  });

  test('it appears with 5 minutes left, on the Sleep timer channel', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 5));
    final note = shown()!;
    expect(note.title, 'Sleep timer');
    expect(note.body, '5 minutes left');
    expect(note.channel.id, 'sleep_timer');
    expect(
      [for (final a in note.actions) a.label],
      ['Add 10 minutes', 'Turn off sleep timer'],
    );
    expect(note.actions.every((a) => !a.opensApp), isTrue);
    expect(isSleepTimerActionId(note.actions.first.id), isTrue);
    expect(parseableAsLink(note.actions.first.id), isFalse);
  });

  test(
    'before the last minute it updates every 15 seconds, not every second',
    () async {
      timer.startPreset(10);
      await pass(const Duration(minutes: 5));
      final first = notifier.shown.length;
      for (var i = 0; i < 59; i++) {
        await pass(second);
      }
      // Five minutes to 4:01 left: four refreshes (4:45, 4:30, 4:15, 4:00 is
      // not reached yet) at most.
      expect(notifier.shown.length - first, lessThanOrEqualTo(4));
      expect(notifier.shown.length - first, greaterThanOrEqualTo(3));
    },
  );

  test(
    'in the last minute it updates every second while the screen is on',
    () async {
      timer.startPreset(10);
      await pass(const Duration(minutes: 9));
      final before = notifier.shown.length;
      for (var i = 0; i < 10; i++) {
        await pass(second);
      }
      expect(notifier.shown.length - before, 10);
      expect(shown()!.body, '50 seconds left');
    },
  );

  test(
    'in the last minute with the screen off it keeps the 15 second pace',
    () async {
      timer.startPreset(10);
      await pass(const Duration(minutes: 9));
      screen = false;
      final before = notifier.shown.length;
      for (var i = 0; i < 30; i++) {
        await pass(second);
      }
      expect(notifier.shown.length - before, lessThanOrEqualTo(3));
    },
  );

  test(
    'Add 10 min adds 10 minutes in the background and the countdown reads it',
    () async {
      timer.startPreset(10);
      await pass(const Duration(minutes: 6));
      expect(timer.remaining, const Duration(minutes: 4));
      notifier.tap(actionId: sleepAddActionId, inBackground: true);
      await pass(Duration.zero);
      expect(timer.remaining, const Duration(minutes: 14));
      expect(shown()!.body, '14 minutes left');
    },
  );

  test('Add 10 min cancels a fade that already started', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 9, seconds: 45));
    expect(world.engine.fadeGain, lessThan(1));
    notifier.tap(actionId: sleepAddActionId, inBackground: true);
    await pass(Duration.zero);
    expect(world.engine.fadeGain, 1);
  });

  test(
    'Turn off cancels the timer, removes the notification, playback goes on',
    () async {
      timer.startPreset(10);
      await pass(const Duration(minutes: 6));
      expect(shown(), isNotNull);
      notifier.tap(actionId: sleepOffActionId, inBackground: true);
      await pass(Duration.zero);
      expect(timer.state.status, SleepTimerStatus.idle);
      expect(shown(), isNull);
      expect(world.state.status, PlaybackStatus.playing);
    },
  );

  test('the notification goes when the timer fires', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 9));
    expect(shown(), isNotNull);
    await pass(const Duration(minutes: 1, seconds: 1));
    expect(timer.state.status, SleepTimerStatus.expired);
    expect(shown(), isNull);
  });

  test(
    'it goes when playback pauses and returns when it plays again',
    () async {
      timer.startPreset(10);
      await pass(const Duration(minutes: 6));
      await world.pause();
      await countdown.settled;
      expect(shown(), isNull);
      await world.play();
      await countdown.settled;
      expect(shown(), isNotNull);
    },
  );

  test('it is not shown while the notification type is off', () async {
    await settings.setSleepTimerNotifications(on: false);
    timer.startPreset(10);
    await pass(const Duration(minutes: 6));
    expect(shown(), isNull);
    expect(timer.state.status, SleepTimerStatus.running);
  });

  test('it is not shown without the permission', () async {
    await countdown.dispose();
    await start(permission: false);
    timer.startPreset(10);
    await pass(const Duration(minutes: 6));
    expect(shown(), isNull);
  });

  test('other action ids and body taps do nothing to the timer', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 6));
    notifier
      ..tap(actionId: '/downloads')
      ..tap(payload: sleepTimerNotificationPayload);
    await pass(Duration.zero);
    expect(timer.remaining, const Duration(minutes: 4));
  });

  group('SleepTimer.addTime', () {
    test(
      'adds anywhere while running, refuses when idle or past 12 hours',
      () async {
        expect(timer.addTime(const Duration(minutes: 10)), isFalse);
        timer.startPreset(60);
        expect(timer.addTime(const Duration(minutes: 10)), isTrue);
        expect(timer.remaining, const Duration(minutes: 70));
        expect(timer.addTime(const Duration(hours: 12)), isFalse);
        expect(timer.remaining, const Duration(minutes: 70));
        expect(timer.addTime(Duration.zero), isFalse);
      },
    );
  });

  test('the words round minutes up and count seconds in the last minute', () {
    expect(sleepCountdownText(const Duration(minutes: 5)), '5 minutes left');
    expect(
      sleepCountdownText(const Duration(minutes: 4, seconds: 1)),
      '5 minutes left',
    );
    expect(sleepCountdownText(const Duration(minutes: 1)), '1 minute left');
    expect(sleepCountdownText(const Duration(seconds: 59)), '59 seconds left');
    expect(sleepCountdownText(const Duration(seconds: 1)), '1 second left');
  });

  test('the spoken strings for 59 s, 1 min, 12 min and 1 h 5 min', () {
    expect(sleepCountdownText(const Duration(seconds: 59)), '59 seconds left');
    expect(sleepCountdownText(const Duration(minutes: 1)), '1 minute left');
    expect(sleepCountdownText(const Duration(minutes: 12)), '12 minutes left');
    expect(
      sleepCountdownText(const Duration(hours: 1, minutes: 5)),
      '1 hour 5 minutes left',
    );
    expect(sleepCountdownText(const Duration(hours: 2)), '2 hours left');
    expect(
      sleepCountdownText(const Duration(hours: 2, minutes: 1)),
      '2 hours 1 minute left',
    );
  });
}

/// Mirrors the three link shapes the app's tap router accepts: all start
/// with a slash. The sleep timer ids must never match.
bool parseableAsLink(String id) => id.startsWith('/');

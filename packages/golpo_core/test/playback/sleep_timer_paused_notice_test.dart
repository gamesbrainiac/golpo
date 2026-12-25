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
  late SleepTimerPausedNotice notice;
  var foreground = false;

  Future<void> start({
    NotificationPermissionStatus permission =
        NotificationPermissionStatus.granted,
  }) async {
    notifier = FakeLocalNotifier(permission);
    settings = InMemoryPlaybackSettingsStore();
    notice = SleepTimerPausedNotice(
      timer: timer,
      engine: world.engine,
      notifications: SleepTimerNotifications(
        notifier: notifier,
        settings: settings,
      ),
      inForeground: () => foreground,
    );
    addTearDown(notice.dispose);
  }

  Future<void> pass(Duration by) async {
    await world.advance(by);
    await notice.settled;
  }

  LocalNotification? shown() => notifier.active[sleepTimerNotificationId];

  setUp(() async {
    foreground = false;
    world = PlaybackWorld.of(ScenarioContext())
      ..defineBook(const [Duration(hours: 10)]);
    timer = SleepTimer(engine: world.engine, clock: world.clock);
    addTearDown(timer.dispose);
    await world.play();
    await start();
  });

  test('nothing is posted while the timer runs', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 9, seconds: 59));
    expect(notifier.shown, isEmpty);
  });

  test(
    'one notification when the timer paused playback, exact words',
    () async {
      timer.startPreset(10);
      await pass(const Duration(minutes: 11));
      expect(timer.state.status, SleepTimerStatus.expired);
      expect(world.engine.state.isPlaying, isFalse);
      final note = shown()!;
      expect('${note.title} ${note.body}', 'Sleep timer paused A book');
      expect(note.title, 'Sleep timer paused');
      expect(note.payload, sleepTimerNotificationPayload);
      expect(note.actions, isEmpty);
      expect(note.passive, isTrue);
      expect(note.silent, isTrue);
      expect(note.channel.id, 'sleep_timer');
      expect(notifier.shown, hasLength(1));
      expect(notifier.requests, 0, reason: 'posting never prompts');
    },
  );

  test('it carries no path, url or position', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 11));
    final text = '${shown()!.title} ${shown()!.body} ${shown()!.payload}';
    expect(text, isNot(contains('/')));
    expect(text, isNot(contains('mp3')));
    expect(text, isNot(matches(RegExp(r'\d'))));
  });

  test('a long or odd book title is made plain and cut', () {
    final note = SleepTimerPausedNotice.notificationFor(
      'Dra\ncula\u0007   ${'x' * 200}',
    );
    expect(note.body, startsWith('Dra cula xxx'));
    expect(note.body.length, lessThanOrEqualTo(sleepPausedTitleLimit));
    expect(
      SleepTimerPausedNotice.notificationFor('  ').body,
      sleepPausedFallbackBody,
    );
    expect(
      SleepTimerPausedNotice.notificationFor(null).body,
      sleepPausedFallbackBody,
    );
  });

  test('it is removed when playback resumes', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 11));
    expect(shown(), isNotNull);
    await world.play();
    await notice.settled;
    expect(shown(), isNull);
  });

  test('it is removed when the app is opened', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 11));
    notice.appOpened();
    await notice.settled;
    expect(shown(), isNull);
  });

  test('a second fire posts under the same id: never two', () async {
    timer.startPreset(5);
    await pass(const Duration(minutes: 6));
    expect(shown(), isNotNull);
    await world.play();
    timer.startPreset(5);
    await pass(const Duration(minutes: 6));
    expect(notifier.active, hasLength(1));
    expect(
      notifier.shown.every((n) => n.id == sleepTimerNotificationId),
      isTrue,
    );
    // And the same expiry never posts twice by itself.
    final count = notifier.shown.length;
    await pass(const Duration(seconds: 30));
    expect(notifier.shown, hasLength(count));
  });

  test('a timer that is cancelled posts nothing', () async {
    timer.startPreset(10);
    await pass(const Duration(minutes: 3));
    timer.cancel();
    await pass(const Duration(minutes: 20));
    expect(notifier.shown, isEmpty);
  });

  test('nothing is posted while the app is in the foreground', () async {
    foreground = true;
    timer.startPreset(5);
    await pass(const Duration(minutes: 6));
    expect(notifier.shown, isEmpty);
  });

  test('type off: no notification, the timer still pauses playback', () async {
    await settings.setSleepTimerNotifications(on: false);
    timer.startPreset(5);
    await pass(const Duration(minutes: 6));
    expect(timer.state.status, SleepTimerStatus.expired);
    expect(world.engine.state.isPlaying, isFalse);
    expect(notifier.shown, isEmpty);
    expect(notifier.requests, 0);
  });

  test('permission denied: nothing posted, no prompt, timer works', () async {
    await start(permission: NotificationPermissionStatus.denied);
    timer.startPreset(5);
    await pass(const Duration(minutes: 6));
    expect(world.engine.state.isPlaying, isFalse);
    expect(notifier.shown, isEmpty);
    expect(notifier.requests, 0, reason: 'the notice never asks');
    // A second expiry still does not ask or post.
    await world.play();
    timer.startPreset(5);
    await pass(const Duration(minutes: 6));
    expect(notifier.shown, isEmpty);
    expect(notifier.requests, 0);
  });
}

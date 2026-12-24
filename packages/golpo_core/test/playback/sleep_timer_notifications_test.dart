import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _note = LocalNotification(
  id: sleepTimerNotificationId,
  channel: sleepTimerChannel,
  title: 'Sleep timer',
  body: '5 minutes left',
);

void main() {
  late FakeLocalNotifier notifier;
  late InMemoryPlaybackSettingsStore settings;

  SleepTimerNotifications make() =>
      SleepTimerNotifications(notifier: notifier, settings: settings);

  setUp(() {
    notifier = FakeLocalNotifier(NotificationPermissionStatus.denied);
    settings = InMemoryPlaybackSettingsStore();
  });

  test('the channel is called Sleep timer and is quiet', () {
    expect(sleepTimerChannel.name, 'Sleep timer');
    expect(sleepTimerChannel.importance, LocalNotificationImportance.low);
  });

  test(
    'the first timer start asks once, a later start never asks again',
    () async {
      final n = make();
      expect(notifier.requests, 0);
      await n.onTimerStarted();
      expect(notifier.requests, 1);
      expect(await settings.notificationPermissionAsked(), isTrue);
      await n.onTimerStarted();
      expect(notifier.requests, 1);
    },
  );

  test(
    'a refusal is remembered and the timer notification stays silent',
    () async {
      notifier.answer = NotificationPermissionStatus.denied;
      final n = make();
      await n.onTimerStarted();
      await n.onTimerStarted();
      expect(notifier.requests, 1);
      expect(await n.post(_note), isFalse);
      expect(notifier.shown, isEmpty);
      expect(notifier.channels, isEmpty);
    },
  );

  test('nothing is asked while the switch is off or when allowed', () async {
    await settings.setSleepTimerNotifications(on: false);
    await make().onTimerStarted();
    expect(notifier.requests, 0);
    await settings.setSleepTimerNotifications(on: true);
    notifier.current = NotificationPermissionStatus.granted;
    await make().onTimerStarted();
    expect(notifier.requests, 0);
  });

  test('a prompt asked for by the media session counts as asked', () async {
    await settings.setNotificationPermissionAsked();
    await make().onTimerStarted();
    expect(notifier.requests, 0);
  });

  test('post creates the channel lazily and shows on it', () async {
    notifier.current = NotificationPermissionStatus.granted;
    final n = make();
    expect(notifier.channels, isEmpty);
    expect(await n.post(_note), isTrue);
    expect(await n.post(_note), isTrue);
    expect(notifier.channels.map((c) => c.id), [sleepTimerChannel.id]);
    expect(notifier.active, hasLength(1));
    await n.cancel();
    expect(notifier.active, isEmpty);
  });

  test('post shows nothing when the switch is off', () async {
    notifier.current = NotificationPermissionStatus.granted;
    await settings.setSleepTimerNotifications(on: false);
    expect(await make().post(_note), isFalse);
    expect(notifier.shown, isEmpty);
  });

  test('a failing platform never throws', () async {
    final n = SleepTimerNotifications(notifier: _Broken(), settings: settings);
    await n.onTimerStarted();
    expect(await n.post(_note), isFalse);
    await n.cancel();
  });
}

final class _Broken implements LocalNotifier {
  @override
  Future<void> cancel(int id) => Future.error(StateError('x'));

  @override
  Future<void> ensureChannel(LocalNotificationChannel channel) =>
      Future.error(StateError('x'));

  @override
  Future<NotificationPermissionStatus> permissionStatus() =>
      Future.error(StateError('x'));

  @override
  Future<NotificationPermissionStatus> requestPermission() =>
      Future.error(StateError('x'));

  @override
  Future<void> show(LocalNotification notification) =>
      Future.error(StateError('x'));

  @override
  Stream<LocalNotificationTap> get taps => const Stream.empty();

  @override
  Future<LocalNotificationTap?> launchTap() async => null;
}

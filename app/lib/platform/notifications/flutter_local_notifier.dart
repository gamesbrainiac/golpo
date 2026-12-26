import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as fln;
import 'package:golpo_core/golpo_core.dart';

/// The name the main isolate registers its port under, so the background
/// isolate the plugin starts for a button that does not open the app can
/// hand the tap back.
const String notificationBackgroundPortName = 'golpo/notification-actions';

/// The plugin's entry point for a tap on a button with
/// `showsUserInterface: false` ([LocalNotificationAction.opensApp] false):
/// Android starts it in a separate isolate with no app state. It only hands
/// the button's id to the main isolate, which owns the timer and the audio
/// handler. With no main isolate (the process was killed) there is nothing to
/// act on and the tap is dropped; the plugin has already removed the
/// notification.
@pragma('vm:entry-point')
void notificationBackgroundResponse(fln.NotificationResponse response) {
  if (response.notificationResponseType ==
      fln.NotificationResponseType.notificationDismissed) {
    return;
  }
  IsolateNameServer.lookupPortByName(notificationBackgroundPortName)
      ?.send(<String?>[response.actionId, response.payload]);
}

/// The Android button for [action]: one that does not open the app is
/// handled by [notificationBackgroundResponse].
fln.AndroidNotificationAction androidActionOf(LocalNotificationAction action) =>
    fln.AndroidNotificationAction(
      action.id,
      action.spokenLabel ?? action.label,
      showsUserInterface: action.opensApp,
    );

/// The iOS category of a notification with one "Play" button (a finished
/// download). iOS needs buttons declared when the plugin starts, with fixed
/// ids, so the button comes back as [iosPlayActionId] and the app reads the
/// book from the notification's payload.
const String iosPlayCategory = 'golpo.play';

/// The id of the iOS "Play" button of [iosPlayCategory].
const String iosPlayActionId = 'play';

/// The Android details of [notification] on its channel.
fln.AndroidNotificationDetails androidDetailsOf(
  LocalNotification notification,
) {
  final channel = notification.channel;
  final low = channel.importance == LocalNotificationImportance.low;
  return fln.AndroidNotificationDetails(
    channel.id,
    channel.name,
    channelDescription: channel.description,
    icon: FlutterLocalNotifier.androidIcon,
    importance: low ? fln.Importance.low : fln.Importance.defaultImportance,
    priority: low ? fln.Priority.low : fln.Priority.defaultPriority,
    ongoing: notification.ongoing,
    visibility: notification.publicOnLockScreen
        ? fln.NotificationVisibility.public
        : null,
    onlyAlertOnce: true,
    silent: notification.silent,
    groupKey: notification.groupKey,
    setAsGroupSummary: notification.groupSummary,
    styleInformation: notification.lines.isEmpty
        ? null
        : fln.InboxStyleInformation(
            notification.lines,
            contentTitle: notification.title,
          ),
    actions: [for (final a in notification.actions) androidActionOf(a)],
  );
}

/// The iOS details of [notification]: grouped by thread, never with sound
/// while the app is open, with its declared buttons.
fln.DarwinNotificationDetails darwinDetailsOf(LocalNotification notification) =>
    fln.DarwinNotificationDetails(
      presentSound: false,
      presentBadge: notification.passive ? false : null,
      interruptionLevel: notification.passive
          ? fln.InterruptionLevel.passive
          : null,
      threadIdentifier: notification.groupKey,
      categoryIdentifier: notification.category,
    );

/// golpo_core's [LocalNotifier] on `flutter_local_notifications` (add-playback
/// task 4.9). The only file that names the plugin's types.
///
/// **Lifecycle.** The plugin is initialised on first use, never at launch,
/// and initialising never asks for a permission (every iOS `request*` flag is
/// off): [requestPermission] is the only prompt. Android 13 and later asks
/// for `POST_NOTIFICATIONS` there; iOS asks for alert and sound. Platforms
/// other than Android and iOS (hosts, tests) answer
/// [NotificationPermissionStatus.denied] and post nothing, never touching the
/// plugin.
final class FlutterLocalNotifier implements LocalNotifier {
  /// Creates the notifier. [plugin] and [platform] are seams for tests.
  FlutterLocalNotifier({
    fln.FlutterLocalNotificationsPlugin? plugin,
    TargetPlatform? platform,
  }) : _plugin = plugin ?? fln.FlutterLocalNotificationsPlugin(),
       _platform = platform ?? (kIsWeb ? null : defaultTargetPlatform);

  /// The small icon, the same drawable the media notification uses.
  static const String androidIcon = '@drawable/ic_stat_golpo';

  final fln.FlutterLocalNotificationsPlugin _plugin;
  final TargetPlatform? _platform;
  Future<void>? _initialised;
  final Set<String> _channels = {};

  bool get _android => _platform == TargetPlatform.android;
  bool get _ios => _platform == TargetPlatform.iOS;

  final _taps = StreamController<LocalNotificationTap>.broadcast();
  ReceivePort? _backgroundPort;

  // Android only: receives the buttons handled in the background.
  void _listenForBackgroundActions() {
    if (!_android || _backgroundPort != null) return;
    final port = _backgroundPort = ReceivePort();
    IsolateNameServer.removePortNameMapping(notificationBackgroundPortName);
    IsolateNameServer.registerPortWithName(
      port.sendPort,
      notificationBackgroundPortName,
    );
    port.listen((Object? message) {
      if (message is! List || message.length != 2) return;
      final id = message[0];
      final payload = message[1];
      _taps.add(
        LocalNotificationTap(
          actionId: id is String ? id : null,
          payload: payload is String ? payload : null,
          inBackground: true,
        ),
      );
    });
  }

  void _onResponse(fln.NotificationResponse response) {
    // A dismissal is not a tap.
    if (response.notificationResponseType ==
        fln.NotificationResponseType.notificationDismissed) {
      return;
    }
    _taps.add(
      LocalNotificationTap(
        payload: response.payload,
        actionId: response.actionId,
      ),
    );
  }

  Future<void> _init() => _initialised ??= _plugin
      .initialize(
        onDidReceiveNotificationResponse: _onResponse,
        onDidReceiveBackgroundNotificationResponse:
            notificationBackgroundResponse,
        settings: fln.InitializationSettings(
          android: const fln.AndroidInitializationSettings(androidIcon),
          iOS: fln.DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
            notificationCategories: [
              fln.DarwinNotificationCategory(
                iosPlayCategory,
                actions: [
                  fln.DarwinNotificationAction.plain(
                    iosPlayActionId,
                    'Play',
                    options: {fln.DarwinNotificationActionOption.foreground},
                  ),
                ],
              ),
            ],
          ),
        ),
      )
      .then((_) => _listenForBackgroundActions());

  @override
  Future<void> ensureChannel(LocalNotificationChannel channel) async {
    if (!_android || _channels.contains(channel.id)) return;
    await _init();
    final low = channel.importance == LocalNotificationImportance.low;
    await _plugin
        .resolvePlatformSpecificImplementation<
          fln.AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          fln.AndroidNotificationChannel(
            channel.id,
            channel.name,
            description: channel.description,
            importance: low
                ? fln.Importance.low
                : fln.Importance.defaultImportance,
            playSound: !low,
            enableVibration: !low,
            showBadge: false,
          ),
        );
    _channels.add(channel.id);
  }

  @override
  Future<NotificationPermissionStatus> permissionStatus() async {
    if (_android) {
      await _init();
      final on = await _plugin
          .resolvePlatformSpecificImplementation<
            fln.AndroidFlutterLocalNotificationsPlugin
          >()
          ?.areNotificationsEnabled();
      return on ?? false
          ? NotificationPermissionStatus.granted
          : NotificationPermissionStatus.denied;
    }
    if (_ios) {
      await _init();
      final options = await _plugin
          .resolvePlatformSpecificImplementation<
            fln.IOSFlutterLocalNotificationsPlugin
          >()
          ?.checkPermissions();
      return options?.isEnabled ?? false
          ? NotificationPermissionStatus.granted
          : NotificationPermissionStatus.denied;
    }
    return NotificationPermissionStatus.denied;
  }

  @override
  Future<NotificationPermissionStatus> requestPermission() async {
    if (_android) {
      await _init();
      await _plugin
          .resolvePlatformSpecificImplementation<
            fln.AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } else if (_ios) {
      await _init();
      await _plugin
          .resolvePlatformSpecificImplementation<
            fln.IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, sound: true);
    }
    return permissionStatus();
  }

  @override
  Future<void> show(LocalNotification notification) async {
    if (!_android && !_ios) return;
    // iOS groups a thread by itself: a summary would be one more alert.
    if (_ios && notification.groupSummary) return;
    await _init();
    await _plugin.show(
      id: notification.id,
      title: notification.title,
      body: notification.body,
      payload: notification.payload,
      notificationDetails: fln.NotificationDetails(
        android: androidDetailsOf(notification),
        iOS: darwinDetailsOf(notification),
      ),
    );
  }

  @override
  Future<void> cancel(int id) async {
    if (!_android && !_ios) return;
    await _init();
    await _plugin.cancel(id: id);
  }

  @override
  Stream<LocalNotificationTap> get taps => _taps.stream;

  @override
  Future<LocalNotificationTap?> launchTap() async {
    if (!_android && !_ios) return null;
    await _init();
    final details = await _plugin.getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details == null ||
        !details.didNotificationLaunchApp ||
        response == null) {
      return null;
    }
    return LocalNotificationTap(
      payload: response.payload,
      actionId: response.actionId,
    );
  }
}

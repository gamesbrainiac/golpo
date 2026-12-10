import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo_core/golpo_core.dart';

/// The method channel `MainActivity` answers on (Android only).
const notificationPermissionChannelName =
    'me.nafiulis.golpo/notification_permission';

/// golpo_core's [NotificationPermissionPort] over a small method channel to
/// `MainActivity` (no plugin: `ActivityCompat`-free, plain
/// `checkSelfPermission` and `requestPermissions` of `POST_NOTIFICATIONS`).
///
/// The channel has two methods, `status` and `request`, both answering
/// `granted`, `denied` or `notRequired` (Android before 13). Without
/// Android (iOS, where the media card needs no permission; hosts) the
/// adapter answers [NotificationPermissionStatus.notRequired] and never
/// touches the channel.
final class NotificationPermissionAdapter
    implements NotificationPermissionPort {
  /// Creates the adapter. [android] defaults to the running platform;
  /// [channel] is a seam for tests.
  NotificationPermissionAdapter({bool? android, MethodChannel? channel})
    : _android =
          android ??
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
      _channel =
          channel ?? const MethodChannel(notificationPermissionChannelName);

  final bool _android;
  final MethodChannel _channel;

  @override
  Future<NotificationPermissionStatus> status() => _call('status');

  @override
  Future<NotificationPermissionStatus> request() => _call('request');

  Future<NotificationPermissionStatus> _call(String method) async {
    if (!_android) return NotificationPermissionStatus.notRequired;
    final answer = await _channel.invokeMethod<String>(method);
    return switch (answer) {
      'granted' => NotificationPermissionStatus.granted,
      'notRequired' => NotificationPermissionStatus.notRequired,
      _ => NotificationPermissionStatus.denied,
    };
  }
}

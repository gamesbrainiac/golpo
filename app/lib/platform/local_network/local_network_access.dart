/// Whether the system lets Golpo reach devices in the home network
/// (add-book-summaries task 2.3).
///
/// Android 17 (API 37) wants the runtime permission `ACCESS_LOCAL_NETWORK`
/// from an app that targets API 37 or later. An app with a lower target is let
/// through and must not ask; which of the two Golpo is, the platform code
/// reads while it runs. iOS asks by itself at the first connection, has no way
/// to ask beforehand, and does not tell what the user answered (Apple TN3179).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the system says before a connection.
enum LocalNetworkStatus {
  /// Nothing stands in the way.
  allowed,

  /// Android wants the permission and Golpo does not have it.
  notAllowed,

  /// iOS: the system asks when the first connection is made, and does not
  /// tell what the answer was.
  askedOnConnect,

  /// The system does not say, and no question will come.
  unknown,
}

/// What is known after a connection to the home network has failed.
enum LocalNetworkVerdict {
  /// The system kept Golpo from the home network.
  refused,

  /// Another try can work: the server can be reached now.
  reached,

  /// The system does not say, or it was not the reason.
  unknown,
}

/// See the library comment. No method throws.
abstract interface class LocalNetworkAccess {
  /// Asks the user nothing.
  Future<LocalNetworkStatus> status();

  /// Shows the question of Android, and answers with the status after it. When
  /// the user has refused for good, Android shows nothing and refuses at once.
  /// Elsewhere it is [status].
  Future<LocalNetworkStatus> request();

  /// Why no connection to [host] at [port] could be made. iOS tries to connect
  /// to find out, and sends no data. While the question of iOS is on the
  /// screen, it waits for the answer, for one minute at most.
  Future<LocalNetworkVerdict> afterFailure(String host, int port);
}

/// The method channel of `LocalNetworkPermissionChannel.kt` and
/// `LocalNetworkProbe.swift`.
const localNetworkPermissionChannelName =
    'me.nafiulis.golpo/local_network_permission';

/// [LocalNetworkAccess] over [localNetworkPermissionChannelName]. Nothing here
/// logs a host.
final class ChannelLocalNetworkAccess implements LocalNetworkAccess {
  /// [platform] and [channel] are seams for tests.
  ChannelLocalNetworkAccess({TargetPlatform? platform, MethodChannel? channel})
    : _platform = platform ?? defaultTargetPlatform,
      _channel =
          channel ?? const MethodChannel(localNetworkPermissionChannelName);

  final TargetPlatform _platform;
  final MethodChannel _channel;

  @override
  Future<LocalNetworkStatus> status() => _status('status');

  @override
  Future<LocalNetworkStatus> request() => _status('request');

  Future<LocalNetworkStatus> _status(String method) async =>
      switch (_platform) {
        TargetPlatform.iOS => LocalNetworkStatus.askedOnConnect,
        TargetPlatform.android => switch (await _call(method)) {
          'granted' || 'notRequired' => LocalNetworkStatus.allowed,
          'denied' => LocalNetworkStatus.notAllowed,
          _ => LocalNetworkStatus.unknown,
        },
        _ => LocalNetworkStatus.allowed,
      };

  @override
  Future<LocalNetworkVerdict> afterFailure(String host, int port) async {
    if (_platform != TargetPlatform.iOS) {
      return await status() == LocalNetworkStatus.notAllowed
          ? LocalNetworkVerdict.refused
          : LocalNetworkVerdict.unknown;
    }
    return switch (await _call('probe', {'host': host, 'port': port})) {
      'refused' => LocalNetworkVerdict.refused,
      'reached' => LocalNetworkVerdict.reached,
      _ => LocalNetworkVerdict.unknown,
    };
  }

  Future<String?> _call(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<String>(method, arguments);
    } on Object catch (error) {
      debugPrint('Local network $method: ${error.runtimeType}');
      return null;
    }
  }
}

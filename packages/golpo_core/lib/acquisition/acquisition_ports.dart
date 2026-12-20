/// The ports the [AcquisitionController] depends on (task SRD-204).
///
/// Pure Dart: the real adapters (over the plugin host's `getDetails` and
/// `getAccount`, the library index and the platform connectivity probe) are
/// written by later tasks. Core never imports the plugin host.
library;

import '../src/search/cancel_token.dart';
import 'cost_authority.dart';

/// One plugin title: which plugin, which source id, and the plugin's
/// display name (from its manifest, kept out of every message).
final class PluginTitle {
  const PluginTitle({
    required this.pluginId,
    required this.pluginName,
    required this.sourceId,
  });

  final String pluginId;
  final String pluginName;
  final String sourceId;

  @override
  bool operator ==(Object other) =>
      other is PluginTitle &&
      other.pluginId == pluginId &&
      other.pluginName == pluginName &&
      other.sourceId == sourceId;

  @override
  int get hashCode => Object.hash(pluginId, pluginName, sourceId);

  @override
  String toString() => 'PluginTitle($pluginId, $sourceId)';
}

/// What a port throws when the plugin call fails, in the plugin API's error
/// taxonomy: `code` is `auth-required`, `not-entitled`, `rate-limited`,
/// `network` or `plugin-fault`; `reason` refines it (for example `not-found`
/// or `timeout`). Any other thrown object maps to a generic retryable
/// failure. The plugin's own message is deliberately not carried.
final class AcquisitionCallError implements Exception {
  const AcquisitionCallError(this.code, {this.reason, this.retryAfterSeconds});

  final String code;
  final String? reason;
  final int? retryAfterSeconds;

  @override
  String toString() =>
      'AcquisitionCallError($code${reason == null ? '' : ', $reason'})';
}

/// Fetches the validated details of one title (`getDetails`).
abstract interface class DetailsPort {
  /// Throws [AcquisitionCallError] on a plugin error. [cancel] is cancelled
  /// when the result is no longer wanted.
  Future<AcquisitionDetails> fetch(PluginTitle title, CancelToken cancel);
}

/// A refreshed account (`getAccount`) as the cost authority needs it.
final class AccountSnapshot {
  const AccountSnapshot({required this.account, required this.updatedAt});

  final AcquisitionAccount account;
  final DateTime updatedAt;
}

/// The last balance seen for a plugin account.
final class KnownBalance {
  const KnownBalance({required this.credits, required this.updatedAt});

  final int credits;
  final DateTime updatedAt;
}

/// Refreshes the plugin account and remembers the last good balance.
abstract interface class AccountPort {
  /// Refreshes the account for [title] (signed-in state, balance, whether the
  /// title is owned). A plugin without the account capability answers
  /// `AcquisitionAccount.none()`. Throws [AcquisitionCallError].
  Future<AccountSnapshot> refresh(PluginTitle title, CancelToken cancel);

  /// The last balance a refresh of [pluginId] returned, or null.
  KnownBalance? lastKnown(String pluginId);
}

/// Whether the title is already in the library (by recorded source).
abstract interface class LibraryLookup {
  Future<bool> contains(PluginTitle title);
}

/// Whether the device can reach the network right now.
abstract interface class ConnectivityPort {
  bool get isOnline;
}

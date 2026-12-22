/// Network and storage policy of the download queue (add-search-and-downloads
/// design D11; spec "Network policy" and "Storage checks").
///
/// Both policies are pure: they look at facts handed to them and answer
/// "allow" or "wait" with a typed [WaitingReason]. The manager supplies the
/// facts (connectivity, settings, free space) and re-runs its scheduler when
/// any of them changes.
library;

import 'dart:async';

import '../../library/settings_store.dart';
import '../search/search_connectivity.dart';
import 'download_limits.dart';
import 'download_models.dart';

/// What kind of network the device is on.
enum NetworkKind {
  wifi,
  ethernet,

  /// Mobile data.
  cellular,

  /// Wi-Fi the system marks as metered: treated as cellular (design D11).
  metered,

  /// No connectivity.
  offline;

  /// Whether Wi-Fi only blocks this network.
  bool get isMetered => this == cellular || this == metered;
}

/// The platform's connectivity as downloads need it: [SearchConnectivity]
/// (online or not) plus the kind of network. One platform object serves both.
abstract interface class NetworkConnectivity implements SearchConnectivity {
  /// The current network. Must not throw.
  NetworkKind get kind;

  /// Emits the new kind whenever it changes; a broadcast stream.
  Stream<NetworkKind> get kindChanges;
}

/// Why an entry waits. [code] is what the entry stores as `state_reason`.
enum WaitingReason {
  wifi('waiting-wifi', 'Waiting for Wi-Fi'),
  network('waiting-network', 'Waiting for network'),
  storage('low-storage', 'Not enough storage');

  const WaitingReason(this.code, this.userMessage);

  final String code;

  /// The text the user is shown.
  final String userMessage;

  /// The reason stored as [code], or null.
  static WaitingReason? fromCode(String? code) {
    for (final r in values) {
      if (r.code == code) return r;
    }
    return null;
  }
}

/// A policy's answer: [reason] is null when the entry may transfer.
final class PolicyDecision {
  const PolicyDecision.allow()
    : reason = null,
      neededBytes = null,
      freeBytes = null;

  const PolicyDecision.wait(
    WaitingReason this.reason, {
    this.neededBytes,
    this.freeBytes,
  });

  final WaitingReason? reason;

  /// Storage waits only: what was needed and what was free.
  final int? neededBytes;
  final int? freeBytes;

  bool get allowed => reason == null;
}

/// A plugin's choice for its downloads.
enum NetworkMode { inherit, wifiOnly, anyNetwork }

/// "Download over Wi-Fi only" and the per-plugin overrides, kept in the
/// settings store (`downloads.wifiOnly`, `downloads.network.<pluginId>`).
///
/// Defaults (spec): Wi-Fi only is ON when nothing is stored; a plugin without
/// a row inherits the global setting. Only non-default values are stored.
/// Changes publish on [changes] (a broadcast stream, sync) so the manager can
/// re-schedule.
final class DownloadNetworkSettings {
  DownloadNetworkSettings._(this._store, this._wifiOnly, this._modes);

  /// The global key; a missing row means on.
  static const wifiOnlyKey = 'downloads.wifiOnly';
  static const pluginKeyPrefix = 'downloads.network.';

  /// The key of [pluginId]'s override; a missing row means inherit.
  static String pluginKey(String pluginId) => '$pluginKeyPrefix$pluginId';

  /// The spec defaults without a store: Wi-Fi only on, every plugin inherits.
  /// Changes are kept in memory only.
  factory DownloadNetworkSettings.defaults() =>
      DownloadNetworkSettings._(null, true, {});

  /// Reads the stored values from [store].
  static Future<DownloadNetworkSettings> load(SettingsStore store) async {
    final all = await store.readAll();
    return DownloadNetworkSettings._(store, all[wifiOnlyKey] != 'false', {
      for (final e in all.entries)
        if (e.key.startsWith(pluginKeyPrefix) && _parse(e.value) != null)
          e.key.substring(pluginKeyPrefix.length): _parse(e.value)!,
    });
  }

  static NetworkMode? _parse(String v) => switch (v) {
    'wifi' => NetworkMode.wifiOnly,
    'any' => NetworkMode.anyNetwork,
    _ => null,
  };

  final SettingsStore? _store;
  bool _wifiOnly;
  final Map<String, NetworkMode> _modes;
  final _changes = StreamController<void>.broadcast(sync: true);

  /// Fires after every change of a value.
  Stream<void> get changes => _changes.stream;

  /// The global "Download over Wi-Fi only" (default true).
  bool get wifiOnly => _wifiOnly;

  /// [pluginId]'s override (default inherit).
  NetworkMode modeOf(String pluginId) =>
      _modes[pluginId] ?? NetworkMode.inherit;

  /// Whether [pluginId]'s downloads are limited to unmetered networks.
  bool wifiOnlyFor(String pluginId) => switch (modeOf(pluginId)) {
    NetworkMode.inherit => _wifiOnly,
    NetworkMode.wifiOnly => true,
    NetworkMode.anyNetwork => false,
  };

  Future<void> setWifiOnly(bool value) async {
    if (value == _wifiOnly) return;
    if (value) {
      await _store?.remove(wifiOnlyKey);
    } else {
      await _store?.setBool(wifiOnlyKey, false);
    }
    _wifiOnly = value;
    _changes.add(null);
  }

  Future<void> setMode(String pluginId, NetworkMode mode) async {
    if (mode == modeOf(pluginId)) return;
    switch (mode) {
      case NetworkMode.inherit:
        await _store?.remove(pluginKey(pluginId));
        _modes.remove(pluginId);
      case NetworkMode.wifiOnly:
        await _store?.setString(pluginKey(pluginId), 'wifi');
        _modes[pluginId] = mode;
      case NetworkMode.anyNetwork:
        await _store?.setString(pluginKey(pluginId), 'any');
        _modes[pluginId] = mode;
    }
    _changes.add(null);
  }

  /// Drops a removed plugin's override.
  Future<void> forgetPlugin(String pluginId) =>
      setMode(pluginId, NetworkMode.inherit);

  Future<void> dispose() => _changes.close();
}

/// Decides whether an entry may use the current network.
final class NetworkPolicy {
  const NetworkPolicy();

  /// Offline always waits for network (a one-off override cannot conjure a
  /// connection). Unmetered networks always pass. A metered one passes when
  /// the plugin's effective setting is "any network" or [oneOffCellular] is
  /// set for this entry; otherwise it waits for Wi-Fi.
  PolicyDecision decide(
    DownloadEntry entry,
    NetworkKind kind,
    DownloadNetworkSettings settings, {
    bool oneOffCellular = false,
  }) {
    if (kind == NetworkKind.offline) {
      return const PolicyDecision.wait(WaitingReason.network);
    }
    if (!kind.isMetered) return const PolicyDecision.allow();
    if (oneOffCellular || !settings.wifiOnlyFor(entry.pluginId)) {
      return const PolicyDecision.allow();
    }
    return const PolicyDecision.wait(WaitingReason.wifi);
  }
}

/// Free space of the downloads volume, supplied by the platform.
abstract interface class DownloadFreeSpaceProbe {
  /// Bytes free now. May throw; the manager then does not block on storage.
  Future<int> freeBytes();

  /// Emits when free space may have changed (a broadcast stream).
  Stream<void> get changes;
}

/// Decides whether the free space fits a transfer.
final class StoragePolicy {
  const StoragePolicy();

  /// [remainingBytes] plus the margin of [DownloadLimits.storageMarginPercent]
  /// (rounded up).
  static int requiredFor(int remainingBytes) =>
      remainingBytes +
      (remainingBytes * DownloadLimits.storageMarginPercent + 99) ~/ 100;

  PolicyDecision check(int remainingBytes, int freeBytes) {
    final needed = requiredFor(remainingBytes);
    if (needed <= freeBytes) return const PolicyDecision.allow();
    return PolicyDecision.wait(
      WaitingReason.storage,
      neededBytes: needed,
      freeBytes: freeBytes,
    );
  }
}

/// What a `low-storage` entry shows: how much it needs and what is free.
final class StorageShortfall {
  const StorageShortfall({required this.neededBytes, required this.freeBytes});

  /// The action offered next to the message.
  static const action = 'Manage storage';

  final int neededBytes;
  final int freeBytes;

  /// "Needs 2.2 GB, 1 GB free".
  String get message =>
      'Needs ${formatDownloadBytes(neededBytes)}, '
      '${formatDownloadBytes(freeBytes)} free';
}

/// Decimal units with at most one decimal ("2.2 GB", "1 GB", "500 MB").
String formatDownloadBytes(int bytes) {
  const units = ['B', 'kB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  final text = unit == 0 ? '$bytes' : value.toStringAsFixed(1);
  return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text} '
      '${units[unit]}';
}

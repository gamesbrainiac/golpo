import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo_core/golpo_core.dart';

/// The free space of the storage volume (named so it does not clash with
/// golpo_core's `FreeSpaceProbe` typedef of the zip import) (task 3.39 of
/// add-search-and-downloads; owner decision of 2026-12-22: our own small
/// platform channel, no package).
abstract interface class DeviceFreeSpace {
  /// Bytes this app can still write under [path] (an absolute folder inside
  /// the app's own storage), or null when unknown. Never throws.
  Future<int?> freeBytes(String path);

  /// Emits when free space may have changed (a broadcast stream).
  Stream<void> get changes;

  /// Drops any reused answer, so the next [freeBytes] asks the platform.
  /// Does not announce a change.
  void forget();
}

/// A probe that answers a settable figure (tests, and hosts without a
/// channel).
final class FakeFreeSpaceProbe implements DeviceFreeSpace {
  /// Creates the fake with [free] as its answer.
  FakeFreeSpaceProbe([this.free]);

  /// The answer; null is "unknown".
  int? free;

  /// Paths asked, in order.
  final List<String> asked = [];

  final _changes = StreamController<void>.broadcast();

  @override
  Future<int?> freeBytes(String path) async {
    asked.add(path);
    return free;
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  void forget() {}

  /// Sets the figure and announces the change.
  void setFree(int? bytes) {
    free = bytes;
    _changes.add(null);
  }
}

/// Limits of [ChannelFreeSpaceProbe].
abstract final class FreeSpaceLimits {
  /// How long an answer is reused (the download manager asks often).
  static const cacheFor = Duration(seconds: 5);

  /// How long the platform may take before the answer is "unknown".
  static const timeout = Duration(seconds: 5);

  /// A figure above this (1 PiB) is not believable: unknown.
  static const maxPlausibleBytes = 1 << 50;
}

/// [DeviceFreeSpace] over `me.nafiulis.golpo/free_space`, method `freeBytes`
/// with `{path}`, answering a 64-bit integer or a channel error. Android
/// answers with `StatFs.availableBytes`, iOS with the volume's available
/// capacity for important usage.
final class ChannelFreeSpaceProbe implements DeviceFreeSpace {
  /// Creates the probe; [channel], [clock] and [timeout] are test seams.
  ChannelFreeSpaceProbe({
    MethodChannel? channel,
    this._clock = const SystemClock(),
    this._cacheFor = FreeSpaceLimits.cacheFor,
    this._timeout = FreeSpaceLimits.timeout,
  }) : _channel = channel ?? const MethodChannel(channelName);

  /// The platform channel's name.
  static const channelName = 'me.nafiulis.golpo/free_space';

  final MethodChannel _channel;
  final Clock _clock;
  final Duration _cacheFor;
  final Duration _timeout;
  final _changes = StreamController<void>.broadcast();
  final Map<String, ({DateTime at, int? bytes})> _cache = {};

  @override
  Stream<void> get changes => _changes.stream;

  @override
  void forget() => _cache.clear();

  /// Forgets cached answers and announces that space may have changed (the
  /// app came back to the foreground).
  void invalidate() {
    _cache.clear();
    _changes.add(null);
  }

  @override
  Future<int?> freeBytes(String path) async {
    final hit = _cache[path];
    if (hit != null && _clock.now().difference(hit.at) < _cacheFor) {
      return hit.bytes;
    }
    final bytes = await _ask(path);
    _cache[path] = (at: _clock.now(), bytes: bytes);
    return bytes;
  }

  Future<int?> _ask(String path) async {
    try {
      final value = await _channel
          .invokeMethod<int>('freeBytes', {'path': path})
          .timeout(_timeout);
      if (value == null ||
          value < 0 ||
          value > FreeSpaceLimits.maxPlausibleBytes) {
        return null;
      }
      return value;
    } on Object catch (error) {
      debugPrint('Free space not read: $error');
      return null;
    }
  }
}

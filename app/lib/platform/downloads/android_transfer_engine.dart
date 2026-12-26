/// The Android background transfer engine's Dart side (task 3.16 of
/// add-search-and-downloads; design D8, D12, D13): a [QueueAheadChannelEngine]
/// over the method channel [androidDownloadsChannelName] and the event
/// channel [androidDownloadsEventsName], answered by `DownloadsChannel.kt`,
/// which runs each title's files as one WorkManager work in a `dataSync`
/// foreground service, also those behind the current one while the app is
/// not there (task 3.46). The channel contract and what this side checks
/// before the platform is asked are in `native_transfer_engine.dart` (shared
/// with the iOS engine, task 3.17).
///
/// The bytes move natively, with the SAME rules as the Dart engine enforced
/// again natively (HTTPS only; the allowlist on every redirect hop; one DNS
/// lookup per hop whose every address must be public, and the connection
/// pinned to a vetted address; descriptor headers only to the descriptor's
/// own origin; size limits; `If-Range` resume; part files only at the
/// engine's own path inside `<storage root>/Downloads`).
///
/// Development builds only (`GOLPO_DEV_HOSTS`, add-reference-plugins task
/// 4.19): every `start` map also carries the development names and the
/// configured address ([devHostStartArgs]); other builds send neither.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:golpo/platform/downloads/dev_hosts_channel.dart';
import 'package:golpo/platform/downloads/native_transfer_engine.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show DevHostOverrides;

export 'package:golpo/platform/downloads/native_transfer_engine.dart'
    show
        NativeEngineInputs,
        NativeTransferEngine,
        NativeTransferEngineBuilder,
        unmeteredOnlyFor;

/// The method channel `DownloadsChannel.kt` answers.
const androidDownloadsChannelName = nativeDownloadsChannelName;

/// The event channel of transfer events.
const androidDownloadsEventsName = nativeDownloadsEventsName;

/// See the library comment.
final class AndroidTransferEngine extends QueueAheadChannelEngine {
  /// `paths` is where part files must be. `unmeteredOnly` answers the
  /// network constraint per entry, `titleOf` the notification's title.
  /// `askNotificationPermission` runs once, at the first start, and is
  /// never awaited (a refused or pending prompt never holds a download).
  /// `networkRuleChanges` fires when an answer of `unmeteredOnly` may have
  /// changed: the constraint of the files already handed over follows.
  /// `channel`, `platformEvents` and `devHostOverrides` are seams for
  /// tests (the last changes nothing unless the build has
  /// `GOLPO_DEV_HOSTS`).
  AndroidTransferEngine({
    required super.paths,
    required super.unmeteredOnly,
    super.titleOf,
    Future<void> Function()? askNotificationPermission,
    MethodChannel? channel,
    Stream<Object?>? platformEvents,
    Stream<Object?>? networkRuleChanges,
    this._devHostOverrides,
  }) : super(
         label: 'Android engine',
         askOnFirstStart: askNotificationPermission,
         channel: channel ?? const MethodChannel(androidDownloadsChannelName),
         platformEvents:
             platformEvents ??
             const EventChannel(androidDownloadsEventsName)
                 .receiveBroadcastStream(),
       ) {
    _rules = networkRuleChanges?.listen(
      (_) => unawaited(networkRulesChanged()),
    );
  }

  late final StreamSubscription<Object?>? _rules;

  @override
  Future<void> close() async {
    await _rules?.cancel();
    await super.close();
  }

  final DevHostOverrides? _devHostOverrides;

  @override
  Map<String, Object?> platformStartArgs() =>
      devHostStartArgs(_devHostOverrides);

  /// Builds the engine of a composition.
  static NativeTransferEngineBuilder builder({
    Future<void> Function()? askNotificationPermission,
  }) =>
      (inputs) => AndroidTransferEngine(
        paths: inputs.paths,
        unmeteredOnly: (id) => unmeteredOnlyFor(inputs, id),
        titleOf: (id) async => (await inputs.store.find(id))?.entry.title,
        askNotificationPermission: askNotificationPermission,
        networkRuleChanges: inputs.networkSettings.changes,
      );
}

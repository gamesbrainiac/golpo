/// The iOS background transfer engine's Dart side (task 3.17 of
/// add-search-and-downloads; design D8, D12, D13): a [ChannelTransferEngine]
/// over the SAME channel names and contract as the Android engine
/// ([nativeDownloadsChannelName], [nativeDownloadsEventsName]), answered by
/// `app/ios/Runner/Downloads/DownloadsChannel.swift`, which runs every file
/// as a task of one background `URLSession`.
///
/// Differences from Android, all on the platform side:
/// * the system moves the bytes, also while the app is suspended or not
///   running, and relaunches the app to deliver the result; the native
///   side keeps what Dart did not hear in a journal and reports it through
///   `recovered()` at the next launch ("deferred finalisation": the hash,
///   decryption and hand-off run in Dart when the app runs);
/// * the connection cannot be pinned to a vetted address: the engine
///   pre-resolves each hop's host and refuses any non-public address before
///   the task is made and on every redirect it is shown, then audits every
///   hop of the finished task from its connection metrics (a residual DNS
///   rebinding window remains; see `PreResolution.swift`);
/// * `recovered()` may also report `failed` (a transfer that failed while
///   nobody listened): its kind and detail are logged and the platform
///   forgets it; the reconciler resumes the file from its part file.
///
/// What this side refuses before the platform call, besides the shared URL
/// and part file checks: descriptor headers the plugin contract forbids or
/// too many of them, sizes outside [DownloadLimits], an offset outside the
/// file ([preflightRefusal]). The native side checks all of it again.
/// No notification permission is asked here (iOS asks at the first
/// download through the `DownloadNotifier`, task 3.26).
///
/// Development builds only (`GOLPO_DEV_HOSTS`, add-reference-plugins task
/// 4.20): every `start` map also carries the development names and the
/// configured address ([devHostStartArgs]; `127.0.0.1` on the simulator);
/// other builds send neither, and the Swift side ignores both unless it was
/// compiled for DEBUG (`DevHostExemption.swift`).
library;

import 'package:flutter/services.dart';
import 'package:golpo/platform/downloads/dev_hosts_channel.dart';
import 'package:golpo/platform/downloads/native_transfer_engine.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show DevHostOverrides;

/// See the library comment.
final class IosTransferEngine extends ChannelTransferEngine {
  /// `paths` is where part files must be (in the CURRENT container: the
  /// platform derives its own path again and compares canonical spellings).
  /// `unmeteredOnly` answers the network constraint per entry. `channel`,
  /// `platformEvents` and `devHostOverrides` are seams for tests (the last
  /// changes nothing unless the build has `GOLPO_DEV_HOSTS`).
  IosTransferEngine({
    required super.paths,
    required super.unmeteredOnly,
    super.titleOf,
    MethodChannel? channel,
    Stream<Object?>? platformEvents,
    this._devHostOverrides,
  }) : super(
         label: 'iOS engine',
         reportsFailuresWhileAway: true,
         channel: channel ?? const MethodChannel(nativeDownloadsChannelName),
         platformEvents:
             platformEvents ??
             const EventChannel(nativeDownloadsEventsName)
                 .receiveBroadcastStream(),
       );

  final DevHostOverrides? _devHostOverrides;

  @override
  Map<String, Object?> platformStartArgs() =>
      devHostStartArgs(_devHostOverrides);

  /// Builds the engine of a composition.
  static NativeTransferEngineBuilder builder() =>
      (inputs) => IosTransferEngine(
        paths: inputs.paths,
        unmeteredOnly: (id) => unmeteredOnlyFor(inputs, id),
        titleOf: (id) async => (await inputs.store.find(id))?.entry.title,
      );

  @override
  String? preflightRefusal(TransferRequest request) {
    final headers = request.headers;
    if (headers.length > ContractLimits.maxDownloadHeaders) {
      return 'too many headers';
    }
    final seen = <String>{};
    for (final name in headers.keys) {
      final lower = name.toLowerCase();
      if (forbiddenDownloadHeaders.contains(lower) ||
          lower.startsWith('proxy-')) {
        return 'forbidden header';
      }
      if (!seen.add(lower)) return 'duplicate header';
    }
    final size = request.expectedBytes;
    if (size < 0 || size > DownloadLimits.maxFileBytes) {
      return 'expectedBytes out of range';
    }
    final cap = request.maxBytesWhenUnknown;
    if (cap != null &&
        (size != 0 || cap <= 0 || cap > DownloadLimits.maxUnknownSizeBytes)) {
      return 'maxBytesWhenUnknown out of range';
    }
    final limit = cap ?? size;
    if (request.offset < 0 || request.offset > limit) {
      return 'offset out of range';
    }
    return null;
  }
}

/// The pending acquisitions in the app (task SRD-334): the core
/// `PendingDownloads` list over the app's one audit store and shared
/// `PendingAcquisitions`, with its triggers (launch, connectivity returns,
/// a plugin's account signs in) and the actions of a row.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Whether plugin [pluginId] is installed. A host that is not (yet) running
/// cannot say: the plugin counts as installed, so nothing is given up
/// before the host started.
final pluginInstalledProvider = Provider<Future<bool> Function(String)>((ref) {
  return (pluginId) async {
    final handle = await ref.read(pluginHostProvider.future);
    if (handle is! PluginHostReady) return true;
    return await handle.host.installed.byId(pluginId) != null;
  };
});

/// The pending list of this scope, attached to the Downloads controller. Recovery of the stored `pending` rows
/// starts as soon as it is built (the app keeps it alive from launch, see
/// [DownloadsStarter]).
final pendingDownloadsProvider = FutureProvider<PendingDownloads>((ref) async {
  final services = await ref.watch(acquisitionServicesProvider.future);
  final composition = await ref.watch(downloadsCompositionProvider.future);
  final list = PendingDownloads(
    audit: services.audit,
    pending: services.pending,
    clock: services.clock,
    isInstalled: ref.read(pluginInstalledProvider),
  );
  // The pending acquisitions join the Downloads list, above the queue.
  composition.controller.attachPending(list);
  final online = ref
      .read(platformConnectivityProvider)
      .changes
      .where((isOnline) => isOnline)
      .listen((_) => unawaited(list.onOnline().catchError((Object _) {})));
  final signedIn = ref.read(downloadsAccountChangesProvider).listen((change) {
    final state = change.snapshot.state;
    if (state == PluginAccountState.signedIn ||
        state == PluginAccountState.unknown) {
      unawaited(list.onSignedIn(change.pluginId).catchError((Object _) {}));
    }
  });
  ref.onDispose(() {
    unawaited(online.cancel());
    unawaited(signedIn.cancel());
    list.dispose();
  });
  // Every download the plugin was still preparing when the app closed asks
  // again at once, without a tap (add-librivox-debrid design D15).
  unawaited(
    (services.downloads?.resumePreparing() ?? Future<void>.value()).catchError((
      Object e,
    ) {
      logDownloadsProblem('Preparing downloads could not be resumed', e);
    }),
  );
  unawaited(
    list.recover().catchError((Object e) {
      logDownloadsProblem('Pending acquisitions could not be resumed', e);
    }),
  );
  return list;
});

/// What a pending row's buttons do. Tests override it.
abstract interface class PendingDownloadsActions {
  /// "Check again": false when nothing was done (too soon, already
  /// checking).
  Future<bool> checkAgain(String attemptId);

  /// "Dismiss": gives the attempt up (recorded as unverified).
  Future<void> dismiss(String attemptId);

  /// "Download now" after a failed hand-off: repeats only the download step.
  Future<void> downloadNow(PendingDownloadItem item);
}

final class _CorePendingActions implements PendingDownloadsActions {
  const _CorePendingActions(this._list, this._starter);

  final PendingDownloads _list;
  final DownloadStarter? _starter;

  @override
  Future<bool> checkAgain(String attemptId) => _list.checkAgain(attemptId);

  @override
  Future<void> dismiss(String attemptId) => _list.dismiss(attemptId);

  @override
  Future<void> downloadNow(PendingDownloadItem item) async {
    await _starter?.start(item.title, bookTitle: item.bookTitle);
  }
}

/// The row actions of this scope; unwired (nothing happens) until the
/// acquisition services exist.
final pendingDownloadsActionsProvider = Provider<PendingDownloadsActions>((
  ref,
) {
  final list = ref.watch(pendingDownloadsProvider).value;
  final services = ref.watch(acquisitionServicesProvider).value;
  if (list == null) return const _NoPendingActions();
  return _CorePendingActions(list, services?.downloads);
});

final class _NoPendingActions implements PendingDownloadsActions {
  const _NoPendingActions();

  @override
  Future<bool> checkAgain(String attemptId) async => false;

  @override
  Future<void> dismiss(String attemptId) async {}

  @override
  Future<void> downloadNow(PendingDownloadItem item) async {}
}

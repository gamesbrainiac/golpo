/// The providers behind the plugin-result book detail screen (task SRD-209).
///
/// What this wires for production, once per provider scope:
/// * the REAL audit store (`DriftAcquisitionAuditStore` on the library
///   database) built with the REAL redactor, the plugin log's own
///   `SecretRedactor` of the running host;
/// * ONE shared `PendingAcquisitions`, so checking of a pending title
///   outlives the screen;
/// * the ports over the plugin host ([HostPluginBookPorts]), including the
///   `SignInPort` over the host's account service;
/// * one `AcquisitionController` per open title.
///
/// Tests override [acquisitionServicesProvider] (or only the ports).
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/book_detail/plugin_book_ports.dart';
import 'package:golpo/features/book_detail/plugin_book_spend.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The acquisition services of the app scope.
final class AcquisitionServices {
  const AcquisitionServices({
    required this.audit,
    required this.ports,
    required this.pending,
    required this.library,
    required this.connectivity,
    required this.clock,
    this.downloads,
  });

  /// The download step after an acquisition, or null while the downloads
  /// feature is not wired ([downloadStartWiringProvider]).
  final DownloadStarter? downloads;

  final AcquisitionAuditStore audit;
  final PluginBookPorts ports;
  final PendingAcquisitions pending;
  final LibraryLookup library;
  final ConnectivityPort connectivity;
  final Clock clock;
}

final class _SearchConnectivityPort implements ConnectivityPort {
  const _SearchConnectivityPort(this._source);
  final SearchConnectivity Function() _source;
  @override
  bool get isOnline => _source().isOnline;
}

/// Whether a library book was downloaded from this plugin title (its source
/// is the plugin and its source URL names the item).
final class _RepositoryLibraryLookup implements LibraryLookup {
  const _RepositoryLibraryLookup(this._books);
  final Future<List<LibraryBook>> Function() _books;

  @override
  Future<bool> contains(PluginTitle title) async =>
      await libraryBookIdOf(_books, title) != null;
}

/// The id of the library book downloaded from [title], or null.
Future<String?> libraryBookIdOf(
  Future<List<LibraryBook>> Function() books,
  PluginTitle title,
) async {
  for (final book in await books()) {
    final source = parsePluginBookSourceUrl(book.sourceUrl);
    if (source != null &&
        book.sourceId == title.pluginId &&
        source.pluginId == title.pluginId &&
        source.itemId == title.sourceId) {
      return book.id;
    }
  }
  return null;
}

String _newAttemptId() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// The app's one [SpendConfirmationIssuer]: it remembers every redeemed
/// token for the life of the process. It mints only from a redeemed core
/// approval (`GatewayAcquirePort`); the old confirm-and-mint path is gone.
final spendConfirmationIssuerProvider = Provider<SpendConfirmationIssuer>(
  (ref) => SpendConfirmationIssuer(),
);

/// What the download step needs from the downloads feature (task SRD-214).
final class DownloadStartWiring {
  const DownloadStartWiring({
    required this.descriptors,
    required this.manager,
    this.keys,
    this.preparing,
    this.pluginNameOf,
  });

  /// The preparing entries of the download queue (design D15); null keeps
  /// the wait in memory only.
  final PreparingEntries? preparing;

  /// A plugin's display name, for a download resumed after a restart.
  final Future<String?> Function(String pluginId)? pluginNameOf;

  /// `getDownload` for an owned title, WITHOUT storing the content key.
  final DownloadDescriptorPort descriptors;

  /// The download manager (`DownloadManagerSink(manager)` in production).
  final DownloadEnqueueSink manager;

  /// Stores the content key under the entry's book id after the enqueue.
  final DownloadKeyWriter? keys;
}

/// The download step over the app's one download pipeline (task 3.37:
/// [downloadsCompositionProvider]). Each call waits for the pipeline, so the
/// wiring exists from the start; a pipeline that could not be built makes
/// the step "Download will retry". Null only when a test says so.
final downloadStartWiringProvider = Provider<DownloadStartWiring?>(
  downloadStartWiringFor,
);

/// TEST ONLY: ports that replace the plugin host's (scripted `acquire`,
/// `getDownload`, account). Null in production.
final pluginBookPortsOverrideProvider = Provider<PluginBookPorts?>(
  (ref) => null,
);

/// The services, built once the library database and the plugin host are
/// settled. Never an error state: a host that did not start yields ports
/// that fail as "could not reach the plugin".
final acquisitionServicesProvider = FutureProvider<AcquisitionServices>((
  ref,
) async {
  final db = await ref.watch(libraryDatabaseProvider.future);
  final handle = await ref.watch(pluginHostProvider.future);
  final PluginBookPorts ports =
      ref.watch(pluginBookPortsOverrideProvider) ??
      (handle is PluginHostReady
          ? HostPluginBookPorts(
              handle.host,
              ref.watch(spendConfirmationIssuerProvider),
            )
          : UnavailablePluginBookPorts());
  final audit = DriftAcquisitionAuditStore(
    db,
    redact: ports.auditRedactor,
    newId: _newAttemptId,
  );
  final connectivity = _SearchConnectivityPort(
    () => ref.read(searchConnectivityProvider),
  );
  final clock = ref.watch(searchClockProvider);
  final pending = PendingAcquisitions(
    entitlement: ports.entitlement,
    connectivity: connectivity,
    clock: clock,
    audit: audit,
  );
  ref.onDispose(pending.dispose);
  final wiring = ref.watch(downloadStartWiringProvider);
  AcquisitionEnqueuer? downloads;
  if (wiring != null) {
    downloads = AcquisitionEnqueuer(
      descriptors: wiring.descriptors,
      manager: wiring.manager,
      keys: wiring.keys,
      onEnqueued: pending.forget,
      clock: clock,
      preparing: wiring.preparing,
      connectivity: connectivity,
      onlineChanges: ref.read(searchConnectivityProvider).changes,
      pluginNameOf: wiring.pluginNameOf,
    );
    pending.downloads = downloads;
    ref.onDispose(downloads.dispose);
  }
  return AcquisitionServices(
    downloads: downloads,
    audit: audit,
    ports: ports,
    pending: pending,
    library: _RepositoryLibraryLookup(
      () async =>
          allLibraryBooks(await ref.read(libraryRepositoryProvider.future)),
    ),
    connectivity: connectivity,
    clock: clock,
  );
});

/// Which plugin title a screen shows, and the header the search result
/// already had. Two requests are the same title when plugin and item match.
final class PluginBookRequest {
  const PluginBookRequest({
    required this.pluginId,
    required this.pluginName,
    required this.itemId,
    required this.title,
    this.authors = const [],
    this.badge,
  });

  final String pluginId;
  final String pluginName;
  final String itemId;
  final String title;
  final List<String> authors;
  final SearchBadge? badge;

  PluginTitle get pluginTitle =>
      PluginTitle(pluginId: pluginId, pluginName: pluginName, sourceId: itemId);

  @override
  bool operator ==(Object other) =>
      other is PluginBookRequest &&
      other.pluginId == pluginId &&
      other.itemId == itemId;

  @override
  int get hashCode => Object.hash(pluginId, itemId);
}

/// What the screen shows beside the controller's state: the full validated
/// details and the ports (for the balance's age).
final class PluginBookSession {
  const PluginBookSession({required this.controller, required this.services});

  final AcquisitionController controller;
  final AcquisitionServices services;
}

/// The controller of one open title. Disposed with the screen; the pending
/// service it uses is shared and outlives it.
final pluginBookSessionProvider = FutureProvider.autoDispose
    .family<PluginBookSession, PluginBookRequest>((ref, request) async {
      final services = await ref.watch(acquisitionServicesProvider.future);
      final ports = services.ports;
      final controller = AcquisitionController(
        title: request.pluginTitle,
        header: AcquisitionHeader(
          title: request.title,
          authors: request.authors,
        ),
        details: ports.details,
        account: ports.account,
        library: services.library,
        connectivity: services.connectivity,
        clock: services.clock,
        audit: services.audit,
        acquirer: ports.acquire,
        entitlement: ports.entitlement,
        generations: ports.generations,
        searchBadge: request.badge,
        pending: services.pending,
        signIn: ports.signIn,
        downloads: services.downloads,
      );
      ref.onDispose(controller.dispose);
      // Back online: an offline screen loads by itself.
      final changes = ref.read(searchConnectivityProvider).changes.listen((
        online,
      ) {
        if (online && controller.state is AcquisitionOffline) {
          unawaited(controller.load());
        }
      });
      ref.onDispose(() => unawaited(changes.cancel()));
      unawaited(controller.load());
      return PluginBookSession(controller: controller, services: services);
    });

/// What a tap on the primary action leads to once the controller allowed it.
class PluginBookActionTarget {
  const PluginBookActionTarget({
    required this.controller,
    required this.title,
    required this.action,
  });

  final AcquisitionController controller;
  final PluginTitle title;
  final PrimaryAction action;
}

/// The hand-offs of later tasks. The screen decides nothing about cost or
/// ownership: it passes the tap on. Every default does nothing.
abstract interface class PluginBookActions {
  /// SRD-210: the credit spend. Opens the host confirmation (the controller's
  /// `tapPrimaryAction`, the sheet, `confirm`, `acquire`).
  Future<void> spendCredits(BuildContext context, PluginBookActionTarget t);

  /// A "Try again" put the controller in the confirming state: show the
  /// sheet again (the same flow as [spendCredits] from its second step).
  Future<void> resumeConfirmation(
    BuildContext context,
    PluginBookActionTarget t,
  );

  /// SRD-214: the title is free, owned or verified: enqueue the download.
  Future<void> startDownload(BuildContext context, PluginBookActionTarget t);

  /// The title is already in the library: open it (SRD-214 / TXT-113).
  Future<void> openInLibrary(BuildContext context, PluginBookActionTarget t);
}

/// Does nothing; nothing is spent, nothing is downloaded.
final class NoPluginBookActions implements PluginBookActions {
  const NoPluginBookActions();

  @override
  Future<void> spendCredits(
    BuildContext context,
    PluginBookActionTarget t,
  ) async {}

  @override
  Future<void> resumeConfirmation(
    BuildContext context,
    PluginBookActionTarget t,
  ) async {}

  @override
  Future<void> startDownload(
    BuildContext context,
    PluginBookActionTarget t,
  ) async {}

  @override
  Future<void> openInLibrary(
    BuildContext context,
    PluginBookActionTarget t,
  ) async {}
}

final pluginBookActionsProvider = Provider<PluginBookActions>(
  (ref) => HostPluginBookActions(
    trustOf: (pluginId) async {
      final plugins = await ref.read(installedPluginsProvider.future);
      for (final p in plugins) {
        if (p.pluginId == pluginId) return p.trust;
      }
      return PluginTrust.unverified;
    },
    libraryBookOf: (title) async => libraryBookIdOf(
      () async =>
          allLibraryBooks(await ref.read(libraryRepositoryProvider.future)),
      title,
    ),
  ),
);

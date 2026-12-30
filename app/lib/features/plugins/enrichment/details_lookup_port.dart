/// What the book actions and the candidate sheet need of the plugin host
/// (task 8.10 of add-plugin-runtime; design W11).
///
/// [DetailsLookupPort] is the one seam: the sheet never imports the host's
/// constructors, a widget test fakes it, and the production
/// [HostDetailsLookupPort] reads the enrichment service of a ready host. A
/// candidate's cover is only ever downloaded through the host's
/// `EnrichmentCoverFetcher` ([DetailsLookupPort.downloadCover]): the producing
/// plugin's allowlist, the size cap and the re-encode apply, and the app never
/// fetches an address a plugin supplied.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// One candidate as the sheet shows it. All text comes from a plugin and is
/// shown as plain text.
final class DetailCandidate {
  const DetailCandidate({
    required this.pluginId,
    required this.pluginName,
    required this.candidateId,
    required this.title,
    this.authors = const [],
    this.narrators = const [],
    this.lengthSeconds,
    this.year,
    this.hasCover = false,
  });

  final String pluginId;

  /// The plugin's display name (its manifest name).
  final String pluginName;

  /// The candidate's id inside its plugin.
  final String candidateId;
  final String title;
  final List<String> authors;

  /// Who reads it and how long it is: what tells two recordings of the same
  /// book apart.
  final List<String> narrators;
  final int? lengthSeconds;
  final int? year;

  /// Whether the candidate names a cover address.
  final bool hasCover;

  /// The authors as one line, or null when there are none.
  String? get authorLine {
    final names = [
      for (final a in authors)
        if (a.trim().isNotEmpty) a.trim(),
    ];
    return names.isEmpty ? null : names.join(', ');
  }

  /// Identifies the candidate across the sheet's rebuilds.
  String get key => '$pluginId/$candidateId';
}

/// How a fresh lookup ended.
sealed class LookupResult {
  const LookupResult();
}

/// At least one candidate was found, best first.
final class LookupFound extends LookupResult {
  const LookupFound(this.candidates);
  final List<DetailCandidate> candidates;
}

/// The plugins answered with no candidates.
final class LookupEmpty extends LookupResult {
  const LookupEmpty();
}

/// Nothing could be asked or answered (offline, a plugin failed, the host is
/// not running).
final class LookupFailed extends LookupResult {
  const LookupFailed();
}

/// What the book's actions offer.
final class DetailsActions {
  const DetailsActions({this.review = false, this.find = false});

  /// "Review details": the book has kept candidates.
  final bool review;

  /// "Find details online": an enabled plugin declares `metadata`.
  final bool find;

  static const none = DetailsActions();
}

/// A plugin a search for missing details asks: its id and display name.
typedef DetailSourcePlugin = ({String id, String name});

/// The host as the book actions and the sheet see it.
abstract interface class DetailsLookupPort {
  /// The id of each book whose background lookup just finished; the book's
  /// actions may have changed.
  Stream<String> get lookupsFinished;

  /// What the actions of book [bookId] offer now.
  Future<DetailsActions> actionsFor(String bookId);

  /// The candidates kept for [bookId] below the automatic threshold, best
  /// first (empty when none).
  Future<List<DetailCandidate>> kept(String bookId);

  /// Runs a fresh lookup for [bookId] and returns every candidate it kept.
  Future<LookupResult> lookUp(String bookId);

  /// The plugins that can look up details now, in name order.
  Future<List<DetailSourcePlugin>> sources();

  /// Looks for what [bookId] lacks with the plugins in [only] and fills it, or
  /// keeps matches to choose from. Nothing is sent for a book that lacks
  /// nothing. Never throws.
  Future<BookLookup> findMissing(String bookId, {required Set<String> only});

  /// The candidate's cover, downloaded and re-encoded by the host, or null.
  Future<Uint8List?> downloadCover(String bookId, DetailCandidate candidate);

  /// Adds the chosen [candidate]'s other details (all but title, author and
  /// cover) with its plugin as their source; what the user edited or the file
  /// says stays. False when they could not be stored.
  Future<bool> applyDetails(String bookId, DetailCandidate candidate);

  /// Marks the lookup of [candidate]'s plugin for [bookId] as applied.
  Future<void> markApplied(String bookId, DetailCandidate candidate);
}

/// The port while the host is not ready or cannot run: nothing is offered.
final class NoDetailsLookupPort implements DetailsLookupPort {
  const NoDetailsLookupPort();

  @override
  Stream<String> get lookupsFinished => const Stream.empty();

  @override
  Future<DetailsActions> actionsFor(String bookId) async => DetailsActions.none;

  @override
  Future<List<DetailCandidate>> kept(String bookId) async => const [];

  @override
  Future<LookupResult> lookUp(String bookId) async => const LookupFailed();

  @override
  Future<List<DetailSourcePlugin>> sources() async => const [];

  @override
  Future<BookLookup> findMissing(
    String bookId, {
    required Set<String> only,
  }) async => const BookLookup(BookLookupOutcome.failed);

  @override
  Future<Uint8List?> downloadCover(
    String bookId,
    DetailCandidate candidate,
  ) async => null;

  @override
  Future<bool> applyDetails(String bookId, DetailCandidate candidate) async =>
      false;

  @override
  Future<void> markApplied(String bookId, DetailCandidate candidate) async {}
}

/// The port over a ready [host].
final class HostDetailsLookupPort implements DetailsLookupPort {
  HostDetailsLookupPort(this.host);

  final PluginHost host;

  BookEnrichmentService? get _service => host.enrichment;

  @override
  Stream<String> get lookupsFinished =>
      _service?.lookupsFinished ?? const Stream.empty();

  @override
  Future<DetailsActions> actionsFor(String bookId) async {
    if (_service == null) return DetailsActions.none;
    try {
      final plugins = await host.metadataPluginIds();
      if (plugins.isEmpty) return DetailsActions.none;
      final review = await _records(bookId, plugins, {
        EnrichmentState.needsChoice,
      });
      return DetailsActions(review: review.isNotEmpty, find: true);
    } on Object {
      return DetailsActions.none;
    }
  }

  @override
  Future<List<DetailCandidate>> kept(String bookId) async {
    if (_service == null) return const [];
    try {
      final plugins = await host.metadataPluginIds();
      return await _candidates(
        await _records(bookId, plugins, {EnrichmentState.needsChoice}),
      );
    } on Object {
      return const [];
    }
  }

  @override
  Future<LookupResult> lookUp(String bookId) async {
    final service = _service;
    if (service == null) return const LookupFailed();
    try {
      final plugins = await host.metadataPluginIds();
      if (plugins.isEmpty) return const LookupFailed();
      await service.lookUp(bookId);
      final all = await _records(
        bookId,
        plugins,
        EnrichmentState.values.toSet(),
      );
      final found = await _candidates(
        all.where(
          (r) =>
              r.state == EnrichmentState.needsChoice ||
              r.state == EnrichmentState.applied,
        ),
      );
      if (found.isNotEmpty) return LookupFound(found);
      final answered = all.any((r) => r.state == EnrichmentState.noMatch);
      return answered ? const LookupEmpty() : const LookupFailed();
    } on Object {
      return const LookupFailed();
    }
  }

  @override
  Future<List<DetailSourcePlugin>> sources() async {
    if (_service == null) return const [];
    try {
      return [
        for (final id in await host.metadataPluginIds())
          (id: id, name: await _nameOf(id)),
      ];
    } on Object {
      return const [];
    }
  }

  @override
  Future<BookLookup> findMissing(
    String bookId, {
    required Set<String> only,
  }) async =>
      await _service?.lookUp(
        bookId,
        only: only,
        onlyMissing: true,
        mayWait: true,
      ) ??
      const BookLookup(BookLookupOutcome.failed);

  @override
  Future<bool> applyDetails(String bookId, DetailCandidate candidate) async {
    try {
      return await _service?.applyChoice(
            bookId,
            candidate.pluginId,
            candidate.candidateId,
          ) ??
          false;
    } on Object {
      return false;
    }
  }

  Future<String> _nameOf(String pluginId) async =>
      (await host.installed.byId(pluginId))?.manifest.name ?? pluginId;

  @override
  Future<Uint8List?> downloadCover(
    String bookId,
    DetailCandidate candidate,
  ) async {
    final service = _service;
    final fetcher = service?.covers;
    if (service == null || fetcher == null || !candidate.hasCover) return null;
    try {
      final record = await service.store.load(bookId, candidate.pluginId);
      final url = record?.candidates
          .where((c) => c.id == candidate.candidateId)
          .map((c) => c.details.item.coverUrl)
          .firstOrNull;
      if (url == null) return null;
      return (await fetcher.download(candidate.pluginId, url))?.bytes;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> markApplied(String bookId, DetailCandidate candidate) async {
    final store = _service?.store;
    if (store == null) return;
    try {
      final record = await store.load(bookId, candidate.pluginId);
      if (record == null) return;
      await store.save(
        bookId,
        candidate.pluginId,
        EnrichmentState.applied,
        record.candidates,
      );
    } on Object {
      // The book is already changed; the marker is only for the actions.
    }
  }

  Future<List<BookMetadataRecord>> _records(
    String bookId,
    List<String> pluginIds,
    Set<EnrichmentState> states,
  ) async {
    final store = _service!.store;
    final found = <BookMetadataRecord>[];
    for (final id in pluginIds) {
      final record = await store.load(bookId, id);
      if (record != null && states.contains(record.state)) found.add(record);
    }
    return found;
  }

  Future<List<DetailCandidate>> _candidates(
    Iterable<BookMetadataRecord> records,
  ) async {
    final ranked = <(double, DetailCandidate)>[];
    for (final record in records) {
      final name = await _nameOf(record.pluginId);
      for (final c in record.candidates) {
        final item = c.details.item;
        ranked.add((
          c.confidence,
          DetailCandidate(
            pluginId: record.pluginId,
            pluginName: name,
            candidateId: c.id,
            title: item.title,
            authors: item.authors,
            narrators: item.narrators,
            lengthSeconds: item.durationSeconds,
            year: c.details.releaseDate?.year,
            hasCover: item.coverUrl != null,
          ),
        ));
      }
    }
    ranked.sort((a, b) => b.$1.compareTo(a.$1));
    return [
      for (final r in ranked.take(ContractLimits.maxMetadataCandidates)) r.$2,
    ];
  }
}

/// The port the book actions and the sheet use: over the host once it is
/// ready, nothing otherwise (the actions are then not offered).
final detailsLookupPortProvider = Provider<DetailsLookupPort>((ref) {
  final handle = ref.watch(pluginHostProvider).value;
  return handle is PluginHostReady
      ? HostDetailsLookupPort(handle.host)
      : const NoDetailsLookupPort();
});

/// The port once the host has started, or the empty one when it cannot run.
Future<DetailsLookupPort> readyDetailsLookupPort(Ref ref) async {
  if (ref.read(detailsLookupPortProvider) is NoDetailsLookupPort) {
    await ref.read(pluginHostProvider.future);
  }
  return ref.read(detailsLookupPortProvider);
}

/// The plugins a search for missing details would ask now.
final detailSourcesProvider =
    FutureProvider.autoDispose<List<DetailSourcePlugin>>(
      (ref) async => (await readyDetailsLookupPort(ref)).sources(),
    );

/// What the actions of book [bookId] offer; read by the book row. It
/// refreshes when a background lookup of the book finishes (no polling) and
/// when invalidated (the sheet does after a choice).
final detailsActionsProvider = FutureProvider.autoDispose
    .family<DetailsActions, String>((ref, bookId) {
      final port = ref.watch(detailsLookupPortProvider);
      final sub = port.lookupsFinished
          .where((id) => id == bookId)
          .listen((_) => ref.invalidateSelf());
      ref.onDispose(sub.cancel);
      return port.actionsFor(bookId);
    });

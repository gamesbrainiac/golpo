/// The production Companion text card port over `CompanionTextService`
/// (add-companion-texts task 1.28).
///
/// The card's state has two sources:
/// - the STORED state, read from the service again whenever the
///   `companion_texts` or `items` rows change (whoever changed them: this
///   card, the Unlinked texts list, a text download, the library delete
///   flow, a backup restore): none, linked, or file missing. It survives a
///   restart because it is only the database and the files;
/// - the RUNNING state of an action of this scope: converting with its
///   fraction, or the failure sentence of the last attempt, from the
///   add-file flow ([AddTextFile]) or from this port's own "Add the file
///   again". A running state wins over the stored one until it ends or the
///   error is dismissed.
library;

import 'dart:async';

import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';

/// The display name of an installed plugin, or null.
typedef PluginNameLookup = Future<String?> Function(String pluginId);

/// The card port over [service].
final class ServiceCompanionTextCardPort implements CompanionTextCardPort {
  ServiceCompanionTextCardPort({
    required this.service,
    required this.flow,
    required this.picker,
    required this.confirmations,
    required this._changes,
    required this._ready,
    this._pluginName,
    this._openLinkText,
  });

  final CompanionTextService service;
  final AddTextFile flow;
  final TextFilePicker picker;
  final CompanionTextConfirmations confirmations;
  final Stream<void> _changes;

  /// Completes once the start-up sweep ended (it must run before any link).
  final Future<void> Function() _ready;
  final PluginNameLookup? _pluginName;

  /// Opens the Link a text screen of a book; null: not available.
  final Future<void> Function(String bookId)? _openLinkText;

  /// This port's own running states ("Add the file again"), by book.
  final _running = <String, CompanionCardState>{};
  final _runningChanges = StreamController<String>.broadcast();
  final _reattachTokens = <String, ImportCancelToken>{};

  void _setRunning(String bookId, CompanionCardState? state) {
    if (state == null) {
      _running.remove(bookId);
    } else {
      _running[bookId] = state;
    }
    if (!_runningChanges.isClosed) _runningChanges.add(bookId);
  }

  /// The stored state of [bookId].
  Future<CompanionCardState> storedState(String bookId) async {
    final link = await service.linkOf(bookId);
    if (link == null) return const CardUnlinked();
    String? pluginName;
    final pluginId = link.pluginId;
    if (link.sourceKind == TextSourceKind.plugin && pluginId != null) {
      try {
        pluginName = await _pluginName?.call(pluginId);
      } on Object {
        pluginName = null;
      }
    }
    final view = LinkedTextView.fromLink(link, pluginName: pluginName);
    if (await service.isFileMissing(link)) {
      return CardFileMissing(
        view,
        MissingFileAction.forSource(link.sourceKind).label,
      );
    }
    return CardLinked(view);
  }

  static bool _isRunning(CompanionCardState state) =>
      state is CardConverting || state is CardDownloading || state is CardError;

  @override
  Stream<CompanionCardState> watch(String bookId) {
    late final StreamController<CompanionCardState> controller;
    final subs = <StreamSubscription<Object?>>[];
    CompanionCardState? stored;
    CompanionCardState? flowState;
    // Reads can overlap; only the newest one may set [stored].
    var reads = 0;

    void emit() {
      if (controller.isClosed) return;
      final own = _running[bookId];
      final f = flowState;
      final state = own ?? (f != null && _isRunning(f) ? f : null) ?? stored;
      // Nothing until the first read: no placeholder the card would
      // announce a change from.
      if (state != null) controller.add(state);
    }

    Future<void> refresh() async {
      final read = ++reads;
      try {
        final state = await storedState(bookId);
        if (read != reads) return;
        stored = state;
        emit();
      } on Object {
        // A failed read keeps what the card shows; the next change reads
        // again.
      }
    }

    controller = StreamController<CompanionCardState>(
      onListen: () {
        subs
          ..add(
            flow.watch(bookId).listen((state) {
              flowState = state;
              emit();
            }),
          )
          ..add(_changes.listen((_) => unawaited(refresh())))
          ..add(
            _runningChanges.stream
                .where((id) => id == bookId)
                .listen((_) => emit()),
          );
        unawaited(refresh());
      },
      onCancel: () async {
        for (final s in subs) {
          unawaited(s.cancel());
        }
        await controller.close();
      },
    );
    return controller.stream;
  }

  @override
  Future<CardActionResult> findText(String bookId) async {
    final open = _openLinkText;
    if (open == null) return CardActionResult.notAvailable;
    await open(bookId);
    return CardActionResult.done;
  }

  @override
  Future<CardActionResult> addFile(String bookId) async {
    await _ready();
    return flow.run(bookId);
  }

  @override
  Future<CardActionResult> change(String bookId) async {
    await _ready();
    final current = await service.linkOf(bookId);
    if (current == null) return flow.run(bookId);
    return flow.replace(
      bookId,
      confirm: (file) => confirmations.replace(current, file),
    );
  }

  @override
  Future<CardActionResult> fixMissingFile(String bookId) async {
    await _ready();
    if (_reattachTokens.containsKey(bookId)) return CardActionResult.cancelled;
    final link = await service.linkOf(bookId);
    if (link == null || !await service.isFileMissing(link)) {
      return CardActionResult.done;
    }
    // "Download again" for a plugin text is handled before this port (it
    // needs the download pipeline: `DeferredCompanionTextCardPort`).
    if (link.sourceKind == TextSourceKind.plugin) {
      return CardActionResult.notAvailable;
    }
    final token = ImportCancelToken();
    _reattachTokens[bookId] = token;
    PickedTextFile? file;
    try {
      file = await picker.pick();
      if (file == null) return CardActionResult.cancelled;
      _setRunning(bookId, const CardConverting());
      final source = TextFileSource(
        path: file.path,
        sizeBytes: file.sizeBytes,
        displayName: file.name,
      );
      var outcome = await service.reattachFile(
        bookId,
        source,
        cancelToken: token,
      );
      if (outcome is CompanionReattachNeedsConfirmation) {
        _setRunning(bookId, null);
        if (!await confirmations.differentFile(link)) {
          return CardActionResult.cancelled;
        }
        _setRunning(bookId, const CardConverting());
        outcome = await service.reattachFile(
          bookId,
          source,
          acceptDifferent: true,
          cancelToken: token,
        );
      }
      switch (outcome) {
        case CompanionReattached() || CompanionNothingToReattach():
          _setRunning(bookId, null);
          return CardActionResult.done;
        case CompanionReattachNotStored(:final ingest):
          final failure = CardFailure.fromOutcome(ingest);
          _setRunning(bookId, failure == null ? null : CardError(failure));
          return failure == null
              ? CardActionResult.cancelled
              : CardActionResult.done;
        case CompanionReattachNeedsConfirmation():
          _setRunning(bookId, null);
          return CardActionResult.failed;
      }
    } on Object {
      _setRunning(bookId, null);
      rethrow;
    } finally {
      _reattachTokens.remove(bookId);
      if (file != null) await picker.discard(file);
    }
  }

  @override
  Future<CardActionResult> unlink(String bookId, UnlinkChoice choice) async {
    await _ready();
    // A second unlink (another screen, a double tap) finds nothing to
    // unlink: the outcome the user wanted already holds.
    await service.unlink(bookId, choice: choice);
    return CardActionResult.done;
  }

  @override
  Future<void> cancel(String bookId) async {
    _reattachTokens[bookId]?.cancel();
    await flow.cancel(bookId);
  }

  @override
  Future<void> dismissError(String bookId) async {
    flow.dismissError(bookId);
    if (_running[bookId] is CardError) _setRunning(bookId, null);
  }

  /// Releases the streams.
  Future<void> dispose() => _runningChanges.close();
}

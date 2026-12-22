/// "Add a file" (task TXT-115 of add-companion-texts; design "Add a file",
/// spec "Choosing a file from the device"): pick one file with the system
/// picker, copy it into staging with progress, validate and link it.
///
/// [AddTextFileUseCase] is the app-facing interface of the flow. It owns the
/// parts that are the app's: the one-picker-at-a-time guard, what the card
/// shows (converting with a throttled progress, linked, or the plain
/// sentence of a refusal) and cancel. The copy, the sniffing by content and
/// every refusal belong to the core ingest pipeline behind [TextLinkGateway]
/// (production: [ServiceTextLinkGateway] over `CompanionTextService`).
library;

import 'dart:async';

import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';

/// What a link run ended with.
sealed class TextLinkResult {
  const TextLinkResult();
}

/// The text is linked.
final class TextLinked extends TextLinkResult {
  const TextLinked(this.text);
  final LinkedTextView text;
}

/// The text was refused or could not be stored; nothing is linked and no
/// partial file remains.
final class TextLinkRefused extends TextLinkResult {
  const TextLinkRefused(this.failure);
  final CardFailure failure;
}

/// The user cancelled; nothing is linked and no partial file remains.
final class TextLinkCancelled extends TextLinkResult {
  const TextLinkCancelled();
}

/// The book is gone or already has a link; nothing was started.
final class TextLinkUnavailable extends TextLinkResult {
  const TextLinkUnavailable();
}

/// A running copy and link.
final class TextLinkRun {
  /// A run: [progress] is the completed fraction (null when unknown),
  /// [result] ends it, [cancel] asks it to stop.
  const TextLinkRun({
    required this.progress,
    required this.result,
    required this.cancel,
  });

  final Stream<double?> progress;
  final Future<TextLinkResult> result;
  final void Function() cancel;
}

/// Starts copying and linking a picked file.
abstract interface class TextLinkGateway {
  /// Copies [file] into staging, validates it and links it to [bookId].
  /// With [replace] the book's current text (confirmed by the user) becomes
  /// an unlinked text once the new one is fully validated.
  TextLinkRun start(
    PickedTextFile file, {
    required String bookId,
    bool replace = false,
  });
}

/// The words of the flow.
abstract final class AddFileText {
  /// Said when the picker found a file the app could not read at all.
  static const unreadable = 'This file could not be read.';
}

/// The completed fraction of [progress]: the bytes copied while copying, the
/// converter's own fraction later, null while unknown.
double? progressFraction(TextIngestProgress progress) {
  final done = progress.bytesDone;
  final total = progress.bytesTotal;
  if (progress.stage == TextIngestStage.copying &&
      done != null &&
      total != null &&
      total > 0) {
    return (done / total).clamp(0.0, 1.0);
  }
  return progress.fraction?.clamp(0.0, 1.0);
}

/// The result [outcome] means for the card.
TextLinkResult linkResultOf(CompanionLinkOutcome outcome) => switch (outcome) {
  CompanionLinked(:final link) => TextLinked(LinkedTextView.fromLink(link)),
  CompanionLinkNotStored(:final ingest) => switch (ingest) {
    TextIngestCancelled() => const TextLinkCancelled(),
    _ => TextLinkRefused(
      CardFailure.fromOutcome(ingest) ??
          const CardFailure(CardFailureKind.unreadable),
    ),
  },
  CompanionLinkNeedsConfirmation() ||
  CompanionLinkBookMissing() ||
  CompanionLinkTextUnavailable() => const TextLinkUnavailable(),
};

/// The production gateway over [CompanionTextService.link]: the picked file
/// is read by path and only read, never changed or moved. Constructed by the
/// app's companion text composition.
final class ServiceTextLinkGateway implements TextLinkGateway {
  /// A gateway over [service].
  const ServiceTextLinkGateway(this.service);

  final CompanionTextService service;

  @override
  TextLinkRun start(
    PickedTextFile file, {
    required String bookId,
    bool replace = false,
  }) {
    final token = ImportCancelToken();
    final task = service.link(
      TextFileSource(
        path: file.path,
        sizeBytes: file.sizeBytes,
        displayName: file.name,
      ),
      bookId: bookId,
      replace: replace,
      cancelToken: token,
    );
    final progress = task.events
        .where((e) => e is TextIngestProgressed)
        .map((e) => progressFraction((e as TextIngestProgressed).progress));
    return TextLinkRun(
      progress: progress,
      result: task.outcome.then(linkResultOf),
      cancel: token.cancel,
    );
  }
}

/// The app-facing interface of "Add a file": what the wiring task puts
/// behind the card's port.
abstract interface class AddTextFile {
  /// The card's state for [bookId] as this flow knows it, live; emits the
  /// current one first.
  Stream<CompanionCardState> watch(String bookId);

  /// Picks a file and links it to [bookId].
  Future<CardActionResult> run(String bookId);

  /// Picks a file and, once [confirm] said yes for it, links it to [bookId]
  /// in place of the book's current text (which stays on the device as an
  /// unlinked text). A no from [confirm] changes nothing.
  Future<CardActionResult> replace(
    String bookId, {
    required Future<bool> Function(PickedTextFile file) confirm,
  });

  /// Cancels the copy running for [bookId]; nothing when none runs.
  Future<void> cancel(String bookId);

  /// Leaves the error state.
  void dismissError(String bookId);
}

/// UNWIRED: opens no picker and answers "not available yet". The app uses
/// an [AddTextFileUseCase] over [SystemTextFilePicker] and a
/// [ServiceTextLinkGateway] over its `CompanionTextService`
/// (`companion_text_composition.dart`); the card port merges
/// [AddTextFile.watch] into its own `watch`.
final class UnwiredAddTextFile implements AddTextFile {
  /// The stub.
  const UnwiredAddTextFile();

  @override
  Stream<CompanionCardState> watch(String bookId) =>
      Stream.value(const CardUnlinked());

  @override
  Future<CardActionResult> run(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> replace(
    String bookId, {
    required Future<bool> Function(PickedTextFile file) confirm,
  }) async => CardActionResult.notAvailable;

  @override
  Future<void> cancel(String bookId) async {}

  @override
  void dismissError(String bookId) {}
}

/// The flow behind the card's "Add a file".
class AddTextFileUseCase implements AddTextFile {
  /// The flow over [picker] and [gateway].
  AddTextFileUseCase({required this.picker, required this.gateway});

  final TextFilePicker picker;
  final TextLinkGateway gateway;

  final _states = <String, CompanionCardState>{};
  final _changes = StreamController<(String, CompanionCardState)>.broadcast();
  final _running = <String, TextLinkRun?>{};

  @override
  Stream<CompanionCardState> watch(String bookId) {
    // Not `async*` with `yield*`: a change between the first state and the
    // subscription would be lost.
    late final StreamController<CompanionCardState> controller;
    StreamSubscription<CompanionCardState>? sub;
    controller = StreamController<CompanionCardState>(
      onListen: () {
        controller.add(_states[bookId] ?? const CardUnlinked());
        sub = _changes.stream
            .where((c) => c.$1 == bookId)
            .map((c) => c.$2)
            .listen(controller.add);
      },
      onCancel: () async {
        unawaited(sub?.cancel());
        await controller.close();
      },
    );
    return controller.stream;
  }

  /// Whether a picker or a copy is open for [bookId].
  bool isBusy(String bookId) => _running.containsKey(bookId);

  void _emit(String bookId, CompanionCardState state) {
    _states[bookId] = state;
    _changes.add((bookId, state));
  }

  /// Picks a file and links it to [bookId].
  ///
  /// A second call while the picker or a copy is open does nothing and
  /// answers [CardActionResult.cancelled]. A dismissed picker changes
  /// nothing. The picker's temporary copy is always discarded.
  @override
  Future<CardActionResult> run(String bookId) => _pickAndLink(bookId);

  /// As [run], replacing the book's text once [confirm] said yes. The same
  /// one-picker-at-a-time guard applies.
  @override
  Future<CardActionResult> replace(
    String bookId, {
    required Future<bool> Function(PickedTextFile file) confirm,
  }) => _pickAndLink(bookId, confirm: confirm);

  Future<CardActionResult> _pickAndLink(
    String bookId, {
    Future<bool> Function(PickedTextFile file)? confirm,
  }) async {
    if (isBusy(bookId)) return CardActionResult.cancelled;
    _running[bookId] = null;
    PickedTextFile? file;
    try {
      file = await picker.pick();
      if (file == null) return CardActionResult.cancelled;
      if (confirm != null && !await confirm(file)) {
        return CardActionResult.cancelled;
      }
      return await _link(bookId, file, replace: confirm != null);
    } finally {
      if (file != null) await picker.discard(file);
      _running.remove(bookId);
    }
  }

  Future<CardActionResult> _link(
    String bookId,
    PickedTextFile file, {
    required bool replace,
  }) async {
    final before = _states[bookId] ?? const CardUnlinked();
    _emit(bookId, const CardConverting(fraction: 0));
    final run = gateway.start(file, bookId: bookId, replace: replace);
    _running[bookId] = run;
    double? last = 0;
    final listening = run.progress.listen((fraction) {
      // About one update per percent: the card never redraws, and a screen
      // reader never hears, every tick.
      final moved = fraction == null
          ? last != null
          : last == null ||
                fraction >= 1 && last! < 1 ||
                (fraction - last!).abs() >= 0.01;
      if (!moved) return;
      last = fraction;
      _emit(bookId, CardConverting(fraction: fraction));
    });
    final TextLinkResult result;
    try {
      result = await run.result;
    } finally {
      unawaited(listening.cancel());
    }
    switch (result) {
      case TextLinked(:final text):
        _emit(bookId, CardLinked(text));
        return CardActionResult.done;
      case TextLinkRefused(:final failure):
        _emit(bookId, CardError(failure));
        return CardActionResult.done;
      case TextLinkCancelled():
        _emit(bookId, before is CardError ? const CardUnlinked() : before);
        return CardActionResult.cancelled;
      case TextLinkUnavailable():
        _emit(bookId, before);
        return CardActionResult.failed;
    }
  }

  @override
  Future<void> cancel(String bookId) async => _running[bookId]?.cancel();

  @override
  void dismissError(String bookId) {
    if (_states[bookId] is CardError) _emit(bookId, const CardUnlinked());
  }

  /// Releases the streams.
  Future<void> dispose() => _changes.close();
}

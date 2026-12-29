import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart' show isolateListeningSearch;

// What the reader needs from an opened text, and the adapter over the real
// opener (add-companion-texts task 2.13). The reader depends on the small
// interface below, never on `CompanionTextOpener` itself, so tests use a fake
// and the wiring of the companion service (task 1.28) does not matter here.

/// An opened text: its chapter list, chapters on demand and image files.
abstract interface class ReaderTextSource {
  /// The chapter list. Read once when the reader starts.
  TextManifest get manifest;

  /// Chapter [index], or null when it cannot be had (the reader then shows a
  /// retry row in its place).
  Future<TextChapter?> loadChapter(int index);

  /// The absolute path of the stored image at model path [path], or null for
  /// a path that is not a safe `img/<name>` one. Never an address.
  String? imageFile(String path);
}

/// A text that can give its word-offset index (add-companion-texts task
/// 3.21): what the estimate of the position inside a chapter is computed
/// from. A separate interface so a source that cannot (a fake, a test) is
/// simply a text with no estimate.
abstract interface class WordIndexSource {
  /// The index, built when missing; null when it cannot be had. Never throws.
  Future<WordIndex?> wordIndex();
}

/// A text that can be searched for words the device heard (locate-by-listening
/// task 6.2). A separate interface, like [WordIndexSource]: a source without it
/// cannot be searched by listening.
abstract interface class ListeningSearchSource {
  /// The search over this text, whose words [index] counts.
  ListeningTextSearch listeningSearch(WordIndex index);
}

/// What opening a text ended with, as the reader shows it.
sealed class ReaderOpenOutcome {
  const ReaderOpenOutcome();
}

/// Ready to read.
final class ReaderOpened extends ReaderOpenOutcome {
  const ReaderOpened(this.source);

  final ReaderTextSource source;
}

/// The cache needs rebuilding and the stored original is gone: "Text file
/// missing", with the fix the caller offers.
final class ReaderFileMissing extends ReaderOpenOutcome {
  const ReaderFileMissing();
}

/// The text could not be opened: "This text could not be opened", with
/// Retry and Unlink.
final class ReaderOpenFailed extends ReaderOpenOutcome {
  const ReaderOpenFailed([this.reason]);

  /// A short English reason for the logs and the details line, if any.
  final String? reason;
}

/// Opens a text. [onProgress] sees the rebuild fraction (null while it is
/// unknown) when a cache rebuild is running.
typedef ReaderOpen = Future<ReaderOpenOutcome> Function(
  void Function(double? fraction) onProgress,
);

/// [ReaderTextSource] over an [OpenedCompanionText].
final class OpenedCompanionReaderSource
    implements ReaderTextSource, WordIndexSource, ListeningSearchSource {
  const OpenedCompanionReaderSource(this._text);

  final OpenedCompanionText _text;

  @override
  TextManifest get manifest => _text.manifest;

  @override
  Future<TextChapter?> loadChapter(int index) => _text.loadChapter(index);

  @override
  String? imageFile(String path) => _text.imageFile(path);

  @override
  Future<WordIndex?> wordIndex() => _text.wordIndex();

  @override
  ListeningTextSearch listeningSearch(WordIndex index) =>
      isolateListeningSearch(
        store: _text.cache,
        manifest: _text.manifest,
        index: index,
      );
}

/// The [ReaderOpen] of [textId] on the real [opener]: maps every outcome of
/// `CompanionTextOpener.open` to the reader's states.
ReaderOpen readerOpenWith(CompanionTextOpener opener, String textId) {
  return (onProgress) async {
    final outcome = await opener.open(
      textId,
      onRebuildProgress: (p) => onProgress(p.fraction),
    );
    return switch (outcome) {
      CompanionTextOpened(:final text) => ReaderOpened(
        OpenedCompanionReaderSource(text),
      ),
      CompanionTextFileMissing() => const ReaderFileMissing(),
      CompanionTextNotFound() => const ReaderOpenFailed('not found'),
      CompanionTextOpenFailed(:final outcome) => ReaderOpenFailed(
        outcome.toString(),
      ),
    };
  };
}

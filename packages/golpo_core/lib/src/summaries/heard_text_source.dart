/// Puts the heard text of a book together from what the library stores
/// (add-book-summaries task 3.1).
library;

import '../companion/link/companion_text_opener.dart';
import '../companion/link/link_types.dart' show CompanionTextLink;
import '../companion/matching/audio_chapters.dart';
import '../companion/matching/chapter_matcher.dart';
import '../companion/position/chapter_estimate.dart';
import 'heard_plan.dart';
import 'heard_text.dart';
import 'played_audio.dart';

/// Reads the audio chapters, the matches, the estimate and the played audio
/// of a book anew on every call, so that a changed match or correction counts
/// at once.
final class HeardTextSource {
  /// Creates the source. [linkOf] is `CompanionTextService.linkOf`.
  const HeardTextSource({
    required this._linkOf,
    required this._opener,
    required this._audio,
    required this._matcher,
    required this._estimates,
    required this._played,
  });

  final Future<CompanionTextLink?> Function(String bookId) _linkOf;
  final CompanionTextOpener _opener;
  final AudioChapterSource _audio;
  final ChapterMatcher _matcher;
  final ChapterEstimateSource _estimates;
  final PlayedAudio _played;

  /// The heard text of [bookId], or null when the book has no text that can
  /// be read. A book of which nothing was heard has an empty
  /// [HeardText.plan].
  Future<HeardText?> of(String bookId) async {
    final link = await _linkOf(bookId);
    if (link == null) return null;
    final opened = await _opener.open(link.id);
    if (opened is! CompanionTextOpened) return null;
    final text = opened.text;
    final index = await text.wordIndex();
    final stored = (await _matcher.ensure(bookId)).snapshot?.stored;
    final audio = await _audio.chaptersOf(bookId);
    if (index == null ||
        stored == null ||
        stored.meta?.textId != link.id ||
        stored.rows.length != audio.chapters.length) {
      return null;
    }
    final plan = await planHeardText(
      played: await _played.playedSpans(bookId),
      audio: audio,
      matches: stored.rows,
      shiftFrom: (await _matcher.shiftSuggestion(bookId))?.audio,
      index: index,
      estimate: (audioChapter, durationMs, textChapter) => _estimates.estimate(
        bookId: bookId,
        audioChapter: audioChapter,
        index: index,
        origin: audio.origin!,
        durationMs: durationMs,
        textChapter: textChapter,
      ),
    );
    return HeardText(
      textId: link.id,
      plan: plan,
      index: index,
      loadChapter: text.loadChapter,
    );
  }
}

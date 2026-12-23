import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_announcer.dart'
    show chapterAnnouncement;
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

// What the Text tab's follow mode reads from the app (add-companion-texts
// task 3.11, design D9): the audio chapter being played, the chapter matches
// of the book, and the follow state machine itself, one per book while its
// reader is on screen. Each source is a provider tests replace.

/// How long the audio chapter must stay put before the reader follows it, so
/// that scrubbing across many chapters produces one move.
const Duration followAudioChapterDebounce = Duration(milliseconds: 250);

/// The chapter [bookId] is playing, or null when another book (or none) is
/// loaded or the book has no chapters. The index is the player's chapter
/// index: the same index space as the audio side of the chapter matches
/// (both come from `BookTimeline`, one chapter per file for a book without
/// chapter metadata).
final followAudioChapterProvider = Provider.autoDispose.family<int?, String>(
  (ref, bookId) => ref.watch(
    playbackStateProvider.select((state) {
      final value = state.value;
      return value != null && value.bookId == bookId
          ? value.chapterIndex
          : null;
    }),
  ),
);

/// The chapter matches of [bookId] as the follow controller reads them:
/// computed (or brought up to date) by the chapter matcher, and again on
/// every change of the companion texts or of the match rows (a manual
/// edit). No value until the first answer; an empty list when nothing is
/// linked or matching failed (logged). Never throws.
final followMatchesProvider = StreamProvider.autoDispose
    .family<FollowMatches, String>((ref, bookId) {
      final out = StreamController<FollowMatches>();
      final subscriptions = <StreamSubscription<Object?>>[];
      var closed = false;
      var running = false;
      var again = false;
      FollowMatches? last;

      Future<void> compute(CompanionTextComposition composition) async {
        if (running) {
          again = true;
          return;
        }
        running = true;
        try {
          do {
            again = false;
            FollowMatches next;
            try {
              final result = await composition.chapterMatcher.ensure(bookId);
              final snapshot = result.snapshot;
              next = snapshot == null
                  ? FollowMatches.none
                  : FollowMatches.fromRows(snapshot.rows);
            } on Object catch (e) {
              logCompanionTextProblem('The follow matches failed', e);
              next = FollowMatches.none;
            }
            if (!closed && next != last) {
              last = next;
              out.add(next);
            }
          } while (again && !closed);
        } finally {
          running = false;
        }
      }

      Future<void> start() async {
        try {
          final composition = await ref.read(
            companionTextCompositionProvider.future,
          );
          final database = await ref.read(libraryDatabaseProvider.future);
          if (closed) return;
          subscriptions
            ..add(composition.changes.listen((_) => compute(composition)))
            ..add(
              database
                  .tableUpdates(
                    TableUpdateQuery.onTable(database.textChapterMatches),
                  )
                  .listen((_) => compute(composition)),
            );
          await compute(composition);
        } on Object catch (e) {
          logCompanionTextProblem('The follow matches are not available', e);
          if (!closed) out.add(FollowMatches.none);
        }
      }

      ref.onDispose(() {
        closed = true;
        for (final s in subscriptions) {
          unawaited(s.cancel());
        }
        unawaited(out.close());
      });
      unawaited(start());
      return out.stream;
    });

/// The follow state machine of [bookId]'s Text tab, fed with the playing
/// chapter (debounced) and the matches. The reader feeds the rest.
final textFollowControllerProvider = Provider.autoDispose
    .family<TextFollowController, String>((ref, bookId) {
      final controller = TextFollowController()..bookChanged(bookId);
      Timer? debounce;
      var first = true;
      ref
        ..onDispose(() {
          debounce?.cancel();
          unawaited(controller.dispose());
        })
        ..listen<int?>(followAudioChapterProvider(bookId), (before, next) {
          if (first) {
            first = false;
            controller.audioChapterChanged(next);
            return;
          }
          debounce?.cancel();
          debounce = Timer(
            followAudioChapterDebounce,
            () => controller.audioChapterChanged(next),
          );
        }, fireImmediately: true)
        ..listen<AsyncValue<FollowMatches>>(followMatchesProvider(bookId), (
          before,
          next,
        ) {
          final matches = next.value;
          if (matches != null) controller.matchesChanged(matches);
        }, fireImmediately: true);
      return controller;
    });

/// What "Listen from this chapter" needs of playback (task 3.12): the book
/// that is loaded and the engine's chapter navigation. A seam so tests record
/// the calls (the engine itself cannot be faked).
abstract interface class ListenFromPort {
  /// The id of the book the engine has loaded, or null.
  Future<String?> loadedBookId();

  /// Moves to the start of audio chapter [index] through the engine's chapter
  /// navigation, keeping the play state, and returns what to announce (null
  /// for a book without chapters).
  Future<String?> seekToChapter(int index);
}

/// The port over the real engine: [PlaybackEngine.seekToChapter], nothing
/// else.
final listenFromPortProvider = Provider<ListenFromPort>(
  _EngineListenFromPort.new,
);

final class _EngineListenFromPort implements ListenFromPort {
  _EngineListenFromPort(this._ref);

  final Ref _ref;

  @override
  Future<String?> loadedBookId() async =>
      (await _ref.read(playbackEngineProvider.future)).state.bookId;

  @override
  Future<String?> seekToChapter(int index) async {
    final engine = await _ref.read(playbackEngineProvider.future);
    await engine.seekToChapter(index);
    return chapterAnnouncement(engine.state);
  }
}

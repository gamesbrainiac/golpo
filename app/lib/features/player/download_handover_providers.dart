import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// Moves the engine from a downloading book's staged files to the library
/// copy when the library commits the hand-off (add-search-and-downloads task
/// 3.21; design D14). Built once the engine and the book source exist.
final downloadPlaybackHandoverProvider =
    FutureProvider<DownloadPlaybackHandover>((ref) async {
      final engine = await ref.watch(playbackEngineProvider.future);
      final source = await ref.watch(bookSourceProvider.future);
      final handover = DownloadPlaybackHandover(
        engine: engine,
        // The download source answers from the library for a committed book.
        librarySource: () => source,
        clock: ref.watch(playbackClockProvider),
      );
      ref.onDispose(() => unawaited(handover.dispose()));
      return handover;
    });

/// What the library's hand-off calls after it committed a book and before it
/// deletes the staged files. Nothing plays when the player was never opened;
/// never throws (a scope that is going away is not an error).
final downloadLibraryCommittedProvider = Provider<LibraryCommitted>((ref) {
  return (bookId) async {
    try {
      if (!ref.read(playbackEngineProvider.exists)) return;
      final handover = await ref.read(downloadPlaybackHandoverProvider.future);
      await handover.libraryCommitted(bookId);
    } on Object {
      // The handover reports its own failures; nothing more can be done.
    }
  };
});

/// The latest switch that failed (the engine paused instead of playing files
/// that are being deleted), for the player to say so
/// ([DownloadPlaybackStrings.switchFailed]).
final downloadSwitchFailureProvider = StreamProvider<PlaybackHandoverResult>((
  ref,
) async* {
  final handover = await ref.watch(downloadPlaybackHandoverProvider.future);
  yield* handover.results.where((r) => !r.switched);
});

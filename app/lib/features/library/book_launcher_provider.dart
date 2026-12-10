import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// What the library asks of the player (add-library task 3.18). The Library
/// tab reaches playback only through this provider.
///
/// TEMPORARY: the default is [EngineBookLauncher], a thin adapter over what
/// exists today. Add-playback task 3.12 (PLY-312) replaces this default with
/// the real implementation (and deletes [EngineBookLauncher]).
final bookLauncherProvider = Provider<BookLauncher>(EngineBookLauncher.new);

/// TEMPORARY adapter, replaced by add-playback task 3.12: `open` is the
/// existing `playBook` path, `resume` plays the loaded book (or opens it),
/// and `unload` pauses the book when it is the loaded one (the engine has no
/// unload yet). It never reports missing files: the engine puts them in its
/// state, and the library checks before it asks.
final class EngineBookLauncher implements BookLauncher {
  EngineBookLauncher(this._ref);

  final Ref _ref;

  @override
  Future<BookLaunchResult> open(String bookId) async {
    await _ref.read(playBookProvider)(bookId);
    return BookLaunchResult.opened;
  }

  @override
  Future<BookLaunchResult> resume(String bookId) async {
    final engine = await _ref.read(playbackEngineProvider.future);
    if (engine.state.bookId == bookId) {
      await engine.play();
      return BookLaunchResult.opened;
    }
    return open(bookId);
  }

  @override
  Future<void> unload(String bookId) async {
    final engine = await _ref.read(playbackEngineProvider.future);
    if (engine.state.bookId == bookId) await engine.pause();
  }
}

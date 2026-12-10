import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// What the library asks of the player (add-library task 3.18). The Library
/// tab reaches playback only through this provider; the default is the
/// playback launcher over the engine (add-playback task 3.12), reached once
/// the engine exists.
final bookLauncherProvider = Provider<BookLauncher>(
  (ref) =>
      _EngineReadyLauncher(() => ref.read(playbackLauncherProvider.future)),
);

/// Waits for the playback launcher (which waits for the library database)
/// and forwards to it.
final class _EngineReadyLauncher implements BookLauncher {
  _EngineReadyLauncher(this._launcher);

  final Future<BookLauncher> Function() _launcher;

  @override
  Future<BookLaunchResult> open(String bookId) async =>
      (await _launcher()).open(bookId);

  @override
  Future<BookLaunchResult> resume(String bookId) async =>
      (await _launcher()).resume(bookId);

  @override
  Future<void> unload(String bookId) async =>
      (await _launcher()).unload(bookId);
}

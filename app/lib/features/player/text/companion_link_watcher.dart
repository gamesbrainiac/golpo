/// The player's remembered Cover / Text tab per book and the watcher that
/// returns the player to Cover when the book's companion link disappears
/// (add-companion-texts task 1.21; the switch itself is task 2.15).
///
/// What task 2.15's player UI must use:
/// - read [effectivePlayerTabProvider] (`bookId`) to decide what the cover
///   area shows: it is [PlayerTab.text] only while the tab is remembered as
///   Text AND the book has a link (a file-missing link counts: the Text tab
///   then shows "Text file missing"); otherwise [PlayerTab.cover];
/// - show the Cover / Text switch only while [textSwitchVisibleProvider]
///   (`bookId`) is true;
/// - call `ref.read(playerTabControllerProvider).select(bookId, tab)` when
///   the user picks a tab (it is remembered per book across restarts);
/// - `ref.watch(companionLinkWatcherProvider(bookId))` while the player of
///   that book is open, so the remembered tab is reset to Cover the moment
///   the link goes away (unlink with Keep or Delete, delete of the
///   audiobook, a replace that finished is NOT a disappearance: the new link
///   takes its place at once, the old text's reading position is dropped by
///   the service).
///
/// The remembered tab lives in the `settings` table under
/// `player.tab.<book id>` (the value `text` or `recap`; Cover is the absence of
/// the key). No table changed.
///
/// [PlayerTab.recap] (add-book-summaries design D13) shows while it is
/// remembered and [recapAvailableProvider] is true; it needs no link, because
/// it says itself that a text is missing.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/recap/recap_availability.dart';
import 'package:golpo_core/golpo_core.dart'
    show DriftSettingsStore, SettingsStore;

/// What the cover area of the player shows.
enum PlayerTab { cover, text, recap }

/// The remembered tab of every book, on the settings store.
final class PlayerTabStore {
  const PlayerTabStore(this._settings);

  final SettingsStore _settings;

  /// The settings key of [bookId].
  static String keyOf(String bookId) => 'player.tab.$bookId';

  /// The remembered tab now and after each change.
  Stream<PlayerTab> watch(String bookId) =>
      _settings.watchString(keyOf(bookId)).map(_tabOf).distinct();

  static PlayerTab _tabOf(String? stored) => switch (stored) {
    'text' => PlayerTab.text,
    'recap' => PlayerTab.recap,
    _ => PlayerTab.cover,
  };

  /// Remembers [tab] for [bookId].
  Future<void> set(String bookId, PlayerTab tab) => tab == PlayerTab.cover
      ? _settings.remove(keyOf(bookId))
      : _settings.setString(keyOf(bookId), tab.name);

  /// Goes back to Cover when Text is remembered.
  Future<void> leaveText(String bookId) async {
    if (_tabOf(await _settings.getString(keyOf(bookId))) == PlayerTab.text) {
      await set(bookId, PlayerTab.cover);
    }
  }
}

/// Tells whether a book has a link from the card states of its port.
///
/// A link exists in the states linked and file missing, and is gone in the
/// state unlinked. Converting, downloading and error states (a first link or
/// a replace in progress, a failed attempt) do not say: the old answer
/// holds, because a replace leaves the old link intact until the new text
/// is valid.
final class CompanionLinkWatcher {
  bool? _linked;

  /// Whether the book has a link, or null before the first answer.
  bool? get linked => _linked;

  /// Takes the next card state; returns [linked].
  bool? consume(CompanionCardState state) => _linked = switch (state) {
    CardLinked() || CardFileMissing() => true,
    CardUnlinked() => false,
    CardConverting() ||
    CardDownloading() ||
    CardDownloadFailed() ||
    CardError() => _linked,
  };
}

final playerTabStoreProvider = FutureProvider<PlayerTabStore>((ref) async {
  final db = await ref.watch(libraryDatabaseProvider.future);
  return PlayerTabStore(DriftSettingsStore(db));
});

/// The tab remembered for a book (Cover until the store answers).
final rememberedPlayerTabProvider = StreamProvider.autoDispose
    .family<PlayerTab, String>((ref, bookId) async* {
      final store = await ref.watch(playerTabStoreProvider.future);
      yield* store.watch(bookId);
    });

/// Whether the book has a link (null until known), changes only.
final bookHasLinkProvider = StreamProvider.autoDispose.family<bool, String>((
  ref,
  bookId,
) async* {
  final watcher = CompanionLinkWatcher();
  bool? last;
  await for (final state
      in ref.watch(companionTextCardPortProvider).watch(bookId)) {
    final now = watcher.consume(state);
    if (now != null && now != last) {
      last = now;
      yield now;
    }
  }
});

/// Whether the Cover / Text switch is shown for a book.
final textSwitchVisibleProvider = Provider.autoDispose.family<bool, String>(
  (ref, bookId) => ref.watch(bookHasLinkProvider(bookId)).value ?? false,
);

/// What the cover area shows for a book: Text only while it is remembered
/// and the book has a link, Recap only while a server is set up.
final effectivePlayerTabProvider = Provider.autoDispose
    .family<PlayerTab, String>((ref, bookId) {
      final remembered = ref.watch(rememberedPlayerTabProvider(bookId)).value;
      final linked = ref.watch(textSwitchVisibleProvider(bookId));
      final canRecap = ref.watch(recapAvailableProvider);
      return switch (remembered) {
        PlayerTab.text when linked => PlayerTab.text,
        PlayerTab.recap when canRecap => PlayerTab.recap,
        _ => PlayerTab.cover,
      };
    });

/// Changes the remembered tab.
final class PlayerTabController {
  const PlayerTabController(this._store);

  final Future<PlayerTabStore> Function() _store;

  /// Remembers [tab] for [bookId].
  Future<void> select(String bookId, PlayerTab tab) async =>
      (await _store()).set(bookId, tab);

  /// Goes back to Cover when Text is remembered for [bookId].
  Future<void> leaveText(String bookId) async =>
      (await _store()).leaveText(bookId);
}

final playerTabControllerProvider = Provider<PlayerTabController>(
  (ref) => PlayerTabController(() => ref.read(playerTabStoreProvider.future)),
);

/// While watched: when the book's link is gone, a remembered Text goes back
/// to Cover (also when the player opens on a stale Text tab of a book that
/// was unlinked while the player was closed).
final companionLinkWatcherProvider = Provider.autoDispose.family<void, String>((
  ref,
  bookId,
) {
  ref.listen(bookHasLinkProvider(bookId), (previous, next) {
    if (next.value != false) return;
    ref.read(playerTabControllerProvider).leaveText(bookId);
  }, fireImmediately: true);
});

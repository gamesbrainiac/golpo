import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/linked_file_picker.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';

/// How a call to [WatchedFolderController.choose] ended.
enum WatchedFolderChoice {
  /// The folder was chosen and is being watched.
  chosen,

  /// The user closed the system folder picker without choosing.
  cancelled,

  /// The picker gave a folder but Golpo could not keep access to it.
  failed,
}

/// The tree URI of the watched folder the user chose (Android), or null when
/// none is chosen. It is kept under [watchedFolderTreeSettingKey]; the grant
/// itself is held by the system (design L1).
final watchedFolderTreeProvider =
    AsyncNotifierProvider<WatchedFolderController, String?>(
      WatchedFolderController.new,
    );

/// What the running watcher is doing (the revoked state is
/// [WatchedFolderStatus.unavailable]).
final watchedFolderStatusProvider = StreamProvider<WatchedFolderStatus>((
  ref,
) async* {
  final watcher = await ref.watch(folderWatcherProvider.future);
  yield watcher.status;
  yield* watcher.statuses;
});

/// Chooses, changes and removes the watched folder.
class WatchedFolderController extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async {
    final db = await ref.watch(libraryDatabaseProvider.future);
    final uri = await DriftSettingsStore(db)
        .getString(watchedFolderTreeSettingKey);
    return uri == null || uri.isEmpty ? null : uri;
  }

  /// Opens the system folder picker (which keeps read access), stores the
  /// choice and starts watching it without a restart. A folder replaced by
  /// another is released unless a linked book still needs its grant.
  Future<WatchedFolderChoice> choose() async {
    final String? tree;
    try {
      tree = await ref.read(linkedFilePickerProvider).pickTree();
    } on Object {
      return WatchedFolderChoice.failed;
    }
    if (tree == null) return WatchedFolderChoice.cancelled;
    final previous = state.value;
    await _store().then((s) => s.setString(watchedFolderTreeSettingKey, tree!));
    state = AsyncData(tree);
    await _apply(
      DocumentTreeWatchedFolder(ref.read(documentAccessProvider), tree),
    );
    if (previous != null && previous != tree) await _releaseIfUnused(previous);
    return WatchedFolderChoice.chosen;
  }

  /// Stops watching and forgets the folder. Its access grant is released
  /// unless a linked book was added from the same folder.
  Future<void> remove() async {
    final previous = state.value;
    if (previous == null) return;
    await _store().then((s) => s.remove(watchedFolderTreeSettingKey));
    state = const AsyncData(null);
    await _apply(null);
    await _releaseIfUnused(previous);
  }

  Future<DriftSettingsStore> _store() async =>
      DriftSettingsStore(await ref.read(libraryDatabaseProvider.future));

  /// Tells the running watcher; the scan it starts is not waited for.
  Future<void> _apply(WatchedFolderSource? source) async {
    ref.invalidate(watchedFolderSourceProvider);
    final watcher = await ref.read(folderWatcherProvider.future);
    unawaited(watcher.setSource(source));
  }

  Future<void> _releaseIfUnused(String tree) async {
    final repository = await ref.read(libraryRepositoryProvider.future);
    await GrantReleaser(
      repository,
      ref.read(documentAccessProvider),
    ).releaseUnused([tree]);
  }
}

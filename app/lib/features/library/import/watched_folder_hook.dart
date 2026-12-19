import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/import_lifecycle.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:path_provider/path_provider.dart';

/// The folder the watcher looks at (task 2.14): the app Documents folder on
/// iOS; on Android the folder chosen in Settings (task 2.18 stores its tree
/// URI under [watchedFolderTreeSettingKey]), or null when none is chosen.
/// Tests override this provider.
final watchedFolderSourceProvider = FutureProvider<WatchedFolderSource?>((
  ref,
) async {
  if (kIsWeb) return null;
  if (Platform.isIOS) {
    final dir = await getApplicationDocumentsDirectory();
    return DirectoryWatchedFolder(dir.path);
  }
  if (!Platform.isAndroid) return null;
  final db = await ref.watch(libraryDatabaseProvider.future);
  final uri = await DriftSettingsStore(db)
      .getString(watchedFolderTreeSettingKey);
  if (uri == null || uri.isEmpty) return null;
  return DocumentTreeWatchedFolder(ref.read(documentAccessProvider), uri);
});

/// Imports with the app's importer; the watcher's sources are all of one kind.
Future<ImportSummary> _import(
  LibraryImporter importer,
  List<ImportRequest> requests,
) {
  if (requests.every((r) => r.isLinked)) {
    return importer.importLinked([
      for (final r in requests) ...r.linkedSources,
    ]);
  }
  return importer.importFiles([for (final r in requests) ...r.sourcePaths]);
}

/// The watcher, started after the first frame and driven by the app
/// lifecycle: a scan at launch, polling in the foreground, none in the
/// background.
final folderWatcherProvider = FutureProvider<FolderWatcher>((ref) async {
  final source = await ref.watch(watchedFolderSourceProvider.future);
  // No folder (Android before one is chosen): the importer is never needed,
  // so nothing about the library is opened for the watcher.
  final importer = source == null
      ? null
      : await ref.watch(libraryImporterProvider.future);
  if (importer != null) {
    await ref.watch(staleImportCleanupProvider.future);
  }
  final watcher = FolderWatcher(
    folder: source,
    importer: (requests) => importer == null
        ? Future.value(ImportSummary())
        : _import(importer, requests),
  );
  ref.onDispose(() => unawaited(watcher.dispose()));
  final foreground = !isAway(ref.read(appLifecycleProvider));
  unawaited(watcher.start(foreground: foreground));
  ref.listen(appLifecycleProvider, (_, state) {
    if (isAway(state)) {
      watcher.onBackground();
    } else if (state == AppLifecycleState.resumed) {
      unawaited(watcher.onForeground());
    }
  });
  return watcher;
});

/// Keeps [folderWatcherProvider] alive for the life of the app.
class WatchedFolderHook extends ConsumerWidget {
  const WatchedFolderHook({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(folderWatcherProvider);
    return child;
  }
}

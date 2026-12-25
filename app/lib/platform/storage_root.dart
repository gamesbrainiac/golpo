import 'package:golpo/platform/storage/backup_exclusion.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The app's [StorageRoot]: the application support directory.
///
/// Books go to `<root>/Books/<uuid>/`, covers to `<root>/Covers/` and the
/// library database is `<root>/golpo_library.sqlite`. The support directory is
/// private to the app, is not shown in the Files app (the iOS Documents folder
/// is the watched import folder, so nothing is stored there) and is the
/// directory the platform backup exclusions of task 1.19 apply to
/// (`backup_exclusion.dart`).
///
/// The directory is looked up once per process start ([resolve]), so a
/// container path that changed after an update is picked up at the next
/// launch. Nothing stored ever contains this path.
final class AppStorageRoot implements StorageRoot {
  /// A root at [path], which must be absolute.
  const AppStorageRoot(this.path);

  @override
  final String path;

  /// File name of the library database inside the root.
  static const databaseFileName = 'golpo_library.sqlite';

  /// The absolute path of the library database file.
  String get databasePath => p.join(path, databaseFileName);

  /// Looks the application support directory up (creating it if needed).
  ///
  /// On iOS it also creates and excludes from backup the directories of
  /// [backupExcludedDirectories] (task 1.19), at every start.
  static Future<AppStorageRoot> resolve({BackupExclusion? exclusion}) async {
    final dir = await getApplicationSupportDirectory();
    final backup = exclusion ?? platformBackupExclusion();
    if (backup != null) await applyBackupExclusion(dir.path, backup);
    return AppStorageRoot(dir.path);
  }
}

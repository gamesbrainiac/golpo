import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/downloads/downloads_options.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as p;

/// The directories under the storage root that the platforms' own device
/// backups leave out (add-library design decision 16, task 1.19): imported
/// audio, covers, companion texts, downloads (including partial files),
/// the delete markers and the speech data of follow-the-audio. Each is large or
/// can be obtained again. The words heard while a map is made are left out
/// because they are content of a book (follow-the-audio design D8).
///
/// Derived from the constants the code writes with, so a rename moves the
/// platform rules' test with it. `android/app/src/main/res/xml/backup_rules.xml`
/// and `data_extraction_rules.xml` must list the same names (asserted by
/// `test/platform/backup_exclusion_test.dart`). Not listed on purpose: the
/// database, settings and plugin bundles (small, and the install records are
/// in the database).
const backupExcludedDirectories = <String>[
  ImportLayout.booksDirectory,
  ImportLayout.coversDirectory,
  TextIngestLayout.textsDirectory,
  downloadsDirectoryName,
  LibraryDeleter.pendingDirectory,
  speechDataDirectoryName,
  heardWordsDirectoryName,
];

/// Marks directories as excluded from the platform's backup.
abstract interface class BackupExclusion {
  /// Creates each directory (when missing) and excludes it. Never throws.
  Future<void> exclude(Iterable<String> directories);
}

/// iOS: `isExcludedFromBackup` through `me.nafiulis.golpo/backup_exclusion`.
/// Android needs nothing here: its rules are XML files.
final class ChannelBackupExclusion implements BackupExclusion {
  /// [channel] is a test seam.
  ChannelBackupExclusion({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  /// The platform channel's name.
  static const channelName = 'me.nafiulis.golpo/backup_exclusion';

  final MethodChannel _channel;

  @override
  Future<void> exclude(Iterable<String> directories) async {
    try {
      await _channel.invokeMethod<int>('exclude', {
        'paths': directories.toList(),
      });
    } on Object catch (error) {
      debugPrint('Backup exclusion not applied: $error');
    }
  }
}

/// Applies [backupExcludedDirectories] under [rootPath] with [exclusion].
Future<void> applyBackupExclusion(String rootPath, BackupExclusion exclusion) =>
    exclusion.exclude([
      for (final name in backupExcludedDirectories) p.join(rootPath, name),
    ]);

/// The exclusion of this platform: the channel on iOS, none elsewhere.
BackupExclusion? platformBackupExclusion() =>
    defaultTargetPlatform == TargetPlatform.iOS
    ? ChannelBackupExclusion()
    : null;

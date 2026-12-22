import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// How a share ended.
enum ShareOutcome {
  /// The user picked a target in the share sheet.
  shared,

  /// The user closed the share sheet without picking a target.
  dismissed,

  /// The system gave no answer (many Android targets do not report back) or
  /// no share sheet exists here. The file was offered; nothing is known.
  unavailable,
}

/// Offers one file to the system share sheet (owner decision of 2026-12-22:
/// the `share_plus` package behind this small interface).
abstract interface class ShareService {
  /// Whether sharing can run on this build; false keeps share entries
  /// disabled instead of offering an action that fails.
  bool get available;

  /// Shares the file at [path] with [mimeType] and a [subject]. The file
  /// should live in the app's cache: see [ShareStaging].
  Future<ShareOutcome> shareFile(
    String path, {
    required String mimeType,
    required String subject,
  });
}

/// The share sheet through `share_plus`.
final class SharePlusShareService implements ShareService {
  const SharePlusShareService();

  @override
  bool get available => Platform.isAndroid || Platform.isIOS;

  @override
  Future<ShareOutcome> shareFile(
    String path, {
    required String mimeType,
    required String subject,
  }) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: mimeType)],
        subject: subject,
        title: subject,
      ),
    );
    return switch (result.status) {
      ShareResultStatus.success => ShareOutcome.shared,
      ShareResultStatus.dismissed => ShareOutcome.dismissed,
      ShareResultStatus.unavailable => ShareOutcome.unavailable,
    };
  }
}

/// The share service of the running app. Overridden in tests with a fake.
final shareServiceProvider = Provider<ShareService>(
  (ref) => const SharePlusShareService(),
);

/// Where files are written before they are shared: a folder of the app's
/// cache, never a public folder. Overridden in tests.
final shareStagingDirectoryProvider = Provider<Future<String> Function()>(
  (ref) =>
      () async => p.join((await getTemporaryDirectory()).path, 'golpo-share'),
);

/// Writes files to share and removes them again.
class ShareStaging {
  const ShareStaging(this._directory);

  final Future<String> Function() _directory;

  /// The folder for a new file, created if needed. Older leftovers are
  /// removed first (a crash or a killed process may have left some).
  Future<String> prepare() async {
    await sweep();
    final dir = Directory(await _directory());
    await dir.create(recursive: true);
    return dir.path;
  }

  /// Deletes everything staged. Never throws.
  Future<void> sweep() async {
    try {
      final dir = Directory(await _directory());
      if (await dir.exists()) await dir.delete(recursive: true);
    } on Object {
      // A leftover in the cache is harmless; the system clears it too.
    }
  }
}

/// The staging area of the running app.
final shareStagingProvider = Provider<ShareStaging>(
  (ref) => ShareStaging(ref.watch(shareStagingDirectoryProvider)),
);

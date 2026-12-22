import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/backup/backup_file_picker.dart';
import 'package:golpo/features/settings/backup/backup_gateway.dart';
import 'package:golpo/features/settings/backup/backup_text.dart';
import 'package:golpo/platform/share/share_service.dart';
import 'package:golpo_core/golpo_core.dart';

/// What the Backup section is doing.
enum BackupActivity { idle, exporting, importing }

/// State of the Backup section.
final class BackupState {
  const BackupState({
    this.activity = BackupActivity.idle,
    this.message,
    this.isError = false,
    this.details = const [],
  });

  final BackupActivity activity;

  /// The latest outcome or progress line.
  final String? message;
  final bool isError;

  /// Extra lines of a restore summary (skipped, dropped, notes).
  final List<String> details;

  bool get busy => activity != BackupActivity.idle;
}

/// A backup file read and ready to be confirmed.
final class PendingBackup {
  const PendingBackup(this.picked, this.preview, this.libraryItems);

  final PickedBackup picked;
  final BackupPreviewReady preview;

  /// Items in the library now; zero means no choice is needed.
  final int libraryItems;
}

/// Runs the export and import of the Backup section. A second start while
/// one runs is ignored.
class BackupController extends Notifier<BackupState> {
  @override
  BackupState build() {
    // Files staged by an earlier run are removed at the first use.
    Future.microtask(ref.read(shareStagingProvider).sweep);
    return const BackupState();
  }

  /// Makes a backup and offers it to the share sheet. Returns the line to
  /// announce.
  Future<String> export() async {
    if (state.busy) return state.message ?? backupExportingText;
    final share = ref.read(shareServiceProvider);
    state = const BackupState(
      activity: BackupActivity.exporting,
      message: backupExportingText,
    );
    String line;
    var error = false;
    try {
      if (!share.available) {
        line = backupShareUnavailable;
        error = true;
      } else {
        final dir = await ref.read(shareStagingProvider).prepare();
        final result = await ref.read(backupGatewayProvider).export(dir);
        switch (result) {
          case BackupExported(:final path):
            final outcome = await share.shareFile(
              path,
              mimeType: 'application/zip',
              subject: 'Golpo backup',
            );
            line = switch (outcome) {
              ShareOutcome.dismissed => backupShareDismissed,
              _ => backupShared,
            };
          case BackupInsufficientStorage():
            line = backupNoSpace;
            error = true;
          case BackupFailed():
            line = backupExportFailed;
            error = true;
        }
      }
    } on Object {
      line = backupExportFailed;
      error = true;
    }
    state = BackupState(message: line, isError: error);
    return line;
  }

  /// Opens the picker and reads the chosen file's header. Null when the
  /// user cancelled or the file was refused (then [state] says why).
  Future<PendingBackup?> pickAndInspect() async {
    if (state.busy) return null;
    state = const BackupState(
      activity: BackupActivity.importing,
      message: backupReadingText,
    );
    PickedBackup? picked;
    try {
      picked = await ref.read(backupFilePickerProvider).pick();
      if (picked == null) {
        state = const BackupState();
        return null;
      }
      final gateway = ref.read(backupGatewayProvider);
      final preview = await gateway.inspect(picked.path);
      switch (preview) {
        case BackupPreviewRefused(:final message):
          await picked.release();
          state = BackupState(message: message, isError: true);
          return null;
        case final BackupPreviewReady ready:
          final items = await gateway.libraryItemCount();
          state = const BackupState();
          return PendingBackup(picked, ready, items);
      }
    } on Object {
      await picked?.release();
      state = const BackupState(message: backupPickFailed, isError: true);
      return null;
    }
  }

  /// The user gave up after [pickAndInspect]: removes the staged copy.
  Future<void> discard(PendingBackup pending) => pending.picked.release();

  /// Restores [pending] in [mode]. Returns the line to announce.
  Future<String> restore(PendingBackup pending, BackupImportMode mode) async {
    if (state.busy) return state.message ?? backupImportingText;
    state = const BackupState(
      activity: BackupActivity.importing,
      message: backupImportingText,
    );
    BackupState done;
    try {
      final result = await ref
          .read(backupGatewayProvider)
          .import(pending.picked.path, mode);
      done = switch (result) {
        final BackupImported r => _summary(r),
        BackupImportRefused(:final message) => BackupState(
          message: message,
          isError: true,
        ),
        BackupImportFailed() => const BackupState(
          message: backupImportFailed,
          isError: true,
        ),
      };
    } on Object {
      done = const BackupState(message: backupImportFailed, isError: true);
    } finally {
      await pending.picked.release();
    }
    state = done;
    return [done.message, ...done.details].whereType<String>().join(' ');
  }

  BackupState _summary(BackupImported r) {
    String plural(int n, String one, String many) =>
        '$n ${n == 1 ? one : many}';
    final details = <String>[
      if (r.foldersRestored > 0) 'Folders restored: ${r.foldersRestored}.',
      if (r.booksAlreadyInLibrary > 0)
        '${plural(r.booksAlreadyInLibrary, 'book was', 'books were')} '
            'already in your library and kept as they are.',
      if (r.missingBookIds.isNotEmpty)
        '${plural(r.missingBookIds.length, 'book has', 'books have')} '
            'missing audio. Open it and use Find the file.',
      if (r.progressRestored > 0) 'Positions restored: ${r.progressRestored}.',
      if (r.settingsRestored > 0) 'Settings restored: ${r.settingsRestored}.',
      for (final s in r.skippedSections) 'Skipped "${s.id}": ${s.reason}',
      for (final n in r.notices)
        if (n.kind != BackupImportNoticeKind.filesMissing) n.message,
    ];
    return BackupState(
      message: 'Backup restored: ${plural(r.booksRestored, 'book', 'books')}.',
      details: details,
    );
  }
}

/// The state of the Backup section.
final backupControllerProvider =
    NotifierProvider<BackupController, BackupState>(BackupController.new);

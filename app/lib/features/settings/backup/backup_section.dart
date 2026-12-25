import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/settings/backup/backup_controller.dart';
import 'package:golpo/features/settings/backup/backup_text.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the parts of the section, for tests.
const backupExportKey = ValueKey('backup-export');
const backupImportKey = ValueKey('backup-import');
const backupSeparateDataKey = ValueKey('backup-separate-data');
const backupMessageKey = ValueKey('backup-message');
const backupMergeKey = ValueKey('backup-merge');
const backupReplaceKey = ValueKey('backup-replace');
const backupRestoreKey = ValueKey('backup-restore');
const backupCancelKey = ValueKey('backup-cancel');
const backupReplaceConfirmKey = ValueKey('backup-replace-confirm');

/// Smallest target: 44 pt.
const double _minTarget = 44;

/// The Settings section for backups: export through the share sheet and
/// import with a confirmation (add-library task 1.13). It says that the two
/// editions keep separate data (add-open-distribution task 1.15).
///
/// [flavour] defaults to this build's compile-time flavour; tests pass the
/// other one, as for the About section.
class BackupSettingsSection extends ConsumerWidget {
  const BackupSettingsSection({super.key, this.flavour = golpoFlavour});

  final Flavour flavour;

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final announce = announcerFor(context);
    final controller = ref.read(backupControllerProvider.notifier);
    if (ref.read(backupControllerProvider).busy) return;
    announce(backupExportingText);
    announce(await controller.export());
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final announce = announcerFor(context);
    final controller = ref.read(backupControllerProvider.notifier);
    if (ref.read(backupControllerProvider).busy) return;
    final pending = await controller.pickAndInspect();
    if (pending == null) {
      final state = ref.read(backupControllerProvider);
      if (state.message != null) announce(state.message!);
      return;
    }
    if (!context.mounted) {
      await controller.discard(pending);
      return;
    }
    final mode = await _confirm(context, pending);
    if (mode == null) {
      await controller.discard(pending);
      return;
    }
    announce(backupImportingText);
    announce(await controller.restore(pending, mode));
  }

  /// The merge or replace choice. Null means cancelled.
  Future<BackupImportMode?> _confirm(
    BuildContext context,
    PendingBackup pending,
  ) async {
    final summary = backupPreviewText(
      books: pending.preview.books,
      folders: pending.preview.folders,
      createdAt: pending.preview.createdAt,
    );
    if (pending.libraryItems == 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text(backupRestoreTitle),
          content: SingleChildScrollView(child: Text(summary)),
          actions: [
            _action(backupCancelKey, backupCancel, false, context, true),
            _action(backupRestoreKey, backupRestore, true, context, false),
          ],
        ),
      );
      return ok == true ? BackupImportMode.merge : null;
    }
    final choice = await showDialog<BackupImportMode>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(backupChooseTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(summary),
              const SizedBox(height: 12),
              const Text(backupMergeBody),
              const SizedBox(height: 8),
              const Text(backupReplaceBody),
            ],
          ),
        ),
        actions: [
          _action(backupCancelKey, backupCancel, null, context, true),
          _action(
            backupMergeKey,
            backupMerge,
            BackupImportMode.merge,
            context,
            false,
          ),
          _action(
            backupReplaceKey,
            backupReplace,
            BackupImportMode.replace,
            context,
            false,
          ),
        ],
      ),
    );
    if (choice != BackupImportMode.replace || !context.mounted) return choice;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(backupReplaceTitle),
        content: SingleChildScrollView(
          child: Text(backupReplaceWarning(pending.libraryItems)),
        ),
        actions: [
          _action(backupCancelKey, backupCancel, false, context, true),
          TextButton(
            key: backupReplaceConfirmKey,
            style: TextButton.styleFrom(
              minimumSize: const Size(_minTarget, _minTarget),
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(backupReplaceConfirm),
          ),
        ],
      ),
    );
    return sure == true ? BackupImportMode.replace : null;
  }

  /// A dialog button; the safe one takes the focus first.
  Widget _action<T>(
    Key key,
    String label,
    T value,
    BuildContext context,
    bool autofocus,
  ) => TextButton(
    key: key,
    autofocus: autofocus,
    style: TextButton.styleFrom(
      minimumSize: const Size(_minTarget, _minTarget),
    ),
    onPressed: () => Navigator.of(context).pop(value),
    child: Text(label),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(backupControllerProvider);
    final busy = state.busy;
    Widget action(Key key, String text, String label, VoidCallback run) =>
        Semantics(
          button: true,
          enabled: !busy,
          label: label,
          container: true,
          excludeSemantics: true,
          onTap: busy ? null : run,
          child: InkWell(
            key: key,
            onTap: busy ? null : run,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTarget),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  text,
                  style: busy ? TextStyle(color: theme.disabledColor) : null,
                ),
              ),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text(backupHeading, style: theme.textTheme.titleMedium),
          ),
        ),
        Text(backupExplanation, style: theme.textTheme.bodySmall),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            backupSeparateDataText(flavour),
            key: backupSeparateDataKey,
            style: theme.textTheme.bodySmall,
          ),
        ),
        action(
          backupExportKey,
          backupExportAction,
          backupExportLabel,
          () => unawaited(_export(context, ref)),
        ),
        action(
          backupImportKey,
          backupImportAction,
          backupImportLabel,
          () => unawaited(_import(context, ref)),
        ),
        if (state.message != null)
          Semantics(
            liveRegion: true,
            container: true,
            child: Column(
              key: backupMessageKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (state.busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: LinearProgressIndicator(),
                  ),
                Text(
                  state.message!,
                  style: state.isError
                      ? theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        )
                      : theme.textTheme.bodySmall,
                ),
                for (final line in state.details)
                  Text(line, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
      ],
    );
  }
}

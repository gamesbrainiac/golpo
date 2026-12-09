import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

/// Accessible name of the add button, from the library import spec.
const addBooksLabel = 'Add books';

/// Key of the round "+" button in the Library header.
const importAddButtonKey = ValueKey('import-add-button');

/// Key of the chooser's "files" option.
const importChooseFilesKey = ValueKey('import-choose-files');

/// Key of the chooser's "folder" option.
const importChooseFolderKey = ValueKey('import-choose-folder');

/// Key of the progress strip shown while importing.
const importProgressKey = ValueKey('import-progress');

/// Minimum size of a tap target.
const _target = 44.0;

/// Starts the add-books flow: asks files or folder when both are offered,
/// opens the picker, imports into [parentId] and then puts focus back on
/// [returnFocusTo] (the add button).
Future<void> startImport(
  BuildContext context,
  WidgetRef ref, {
  String? parentId,
  FocusNode? returnFocusTo,
}) async {
  final flow = ref.read(importFlowProvider.notifier);
  if (ref.read(importFlowProvider).busy) return;
  var source = ImportSource.files;
  if (ref.read(filePickerGatewayProvider).canPickFolder) {
    final chosen = await showModalBottomSheet<ImportSource>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _ImportChooser(),
    );
    if (chosen == null) {
      _focusAfterFrame(returnFocusTo);
      return;
    }
    source = chosen;
  }
  await flow.start(source, parentId: parentId);
  _focusAfterFrame(returnFocusTo);
}

/// Focus can only move to the button once it is enabled again, which the next
/// frame does.
void _focusAfterFrame(FocusNode? node) {
  if (node == null) return;
  SchedulerBinding.instance
    ..addPostFrameCallback((_) {
      if (node.context?.mounted == true) node.requestFocus();
    })
    ..ensureVisualUpdate();
}

/// The round amber "+" of the Library header.
class ImportAddButton extends ConsumerWidget {
  const ImportAddButton({super.key, this.parentId, required this.focusNode});

  /// The folder imports go into; the library root when null.
  final String? parentId;

  /// Focus returns here after the picker closes.
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(importFlowProvider.select((s) => s.busy));
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>();
    final fill = palette?.accent ?? theme.colorScheme.primary;
    final onFill = palette?.onAccent ?? theme.colorScheme.onPrimary;
    return IconButton(
      key: importAddButtonKey,
      focusNode: focusNode,
      tooltip: addBooksLabel,
      constraints: const BoxConstraints(minWidth: _target, minHeight: _target),
      style: IconButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: onFill,
        disabledBackgroundColor: fill.withValues(alpha: 0.4),
        disabledForegroundColor: onFill.withValues(alpha: 0.7),
        minimumSize: const Size(_target, _target),
        fixedSize: const Size(_target, _target),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: const CircleBorder(),
      ),
      icon: const Icon(Icons.add, semanticLabel: addBooksLabel),
      onPressed: busy
          ? null
          : () => startImport(
              context,
              ref,
              parentId: parentId,
              returnFocusTo: focusNode,
            ),
    );
  }
}

class _ImportChooser extends StatelessWidget {
  const _ImportChooser();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: importChooseFilesKey,
              minTileHeight: _target,
              leading: const Icon(Icons.audio_file_outlined),
              title: const Text('Choose audio files'),
              subtitle: const Text('Each file becomes its own book.'),
              onTap: () => Navigator.of(context).pop(ImportSource.files),
            ),
            ListTile(
              key: importChooseFolderKey,
              minTileHeight: _target,
              leading: const Icon(Icons.folder_open),
              title: const Text('Choose a folder'),
              subtitle: const Text('A folder of audio files becomes one book.'),
              onTap: () => Navigator.of(context).pop(ImportSource.folder),
            ),
          ],
        ),
      ),
    );
  }
}

/// A non-blocking progress line under the header while an import runs.
///
/// A live region with a constant label: a screen reader says "Importing…"
/// once when it appears, not on every progress tick. Task 2.11 replaces it
/// with the progress sheet.
class ImportProgressStrip extends ConsumerWidget {
  const ImportProgressStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(importFlowProvider);
    if (!state.importing) return const SizedBox.shrink();
    final progress = state.progress;
    final percent = progress == null ? '' : ' ${(progress * 100).round()}%';
    return Semantics(
      key: importProgressKey,
      liveRegion: true,
      label: 'Importing…',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Importing…$percent',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(value: progress),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows each finished import's message as a snackbar (a live region, so a
/// screen reader reads it). Only the screen on top shows it, so a folder
/// opened over the library does not say it twice. Task 2.12 replaces this
/// with the summary dialog.
class ImportFeedbackListener extends ConsumerWidget {
  const ImportFeedbackListener({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(importFlowProvider.select((s) => s.report), (previous, report) {
      if (report == null || report.id == previous?.id) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(report.message),
            duration: const Duration(seconds: 8),
            showCloseIcon: true,
            closeIconColor: Theme.of(context).colorScheme.onInverseSurface,
          ),
        );
    });
    return child;
  }
}

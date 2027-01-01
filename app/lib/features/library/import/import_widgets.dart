import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/import_duplicate_dialog.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';
import 'package:golpo/features/library/import/import_summary_dialog.dart';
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
      // A centred panel on wide windows, not a bar across the tablet.
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => const ImportChooser(),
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

/// The room added under the Library header's title row (48 high, round "+"
/// 44), so that 10 points stay between the "+" and the edge where the books
/// scroll away.
const double libraryAddButtonGap = 8;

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

/// The "Files" or "Folder" choice of "Add books". On an iPhone or iPad it says
/// where the system's picker looks.
class ImportChooser extends StatelessWidget {
  const ImportChooser({super.key});

  @override
  Widget build(BuildContext context) {
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final from = ios ? 'From the Files app or iCloud Drive. ' : '';
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Choice(
              key: importChooseFilesKey,
              icon: Icons.audio_file_outlined,
              title: 'Files',
              subtitle: '${from}Each file becomes its own book.',
              label: 'Add audio files',
              result: ImportSource.files,
            ),
            _Choice(
              key: importChooseFolderKey,
              icon: Icons.folder_open,
              title: 'Folder',
              subtitle: '${from}A folder of audio files becomes one book.',
              label: 'Add a folder as one book',
              result: ImportSource.folder,
            ),
          ],
        ),
      ),
    );
  }
}

/// One row of the chooser: a tile at least [_target] tall, read to a screen
/// reader as [label] (the visible words stay short).
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.label,
    required this.result,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String label;
  final ImportSource result;

  @override
  Widget build(BuildContext context) {
    void choose() => Navigator.of(context).pop(result);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: choose,
      child: ListTile(
        minTileHeight: _target,
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        onTap: choose,
      ),
    );
  }
}

/// A non-blocking progress line under the header while an import runs. It is
/// the way back to the progress sheet: tapping it reopens the sheet.
///
/// The sheet opens by itself when an import starts (on the screen that is on
/// top). Spoken updates come from `ImportAnnouncer`, so this line is a plain
/// button (not a live region).
class ImportProgressStrip extends ConsumerStatefulWidget {
  const ImportProgressStrip({super.key});

  @override
  ConsumerState<ImportProgressStrip> createState() =>
      _ImportProgressStripState();
}

class _ImportProgressStripState extends ConsumerState<ImportProgressStrip> {
  final _focus = FocusNode(debugLabel: 'import progress strip');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _open() => showImportProgress(context, returnFocusTo: _focus);

  void _openOnStart() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Only the screen on top opens it, so a folder over the library does
      // not open a second one.
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (!ref.read(importFlowProvider).importing) return;
      _open();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(importFlowProvider.select((s) => s.importing), (was, now) {
      if (now && was != true) _openOnStart();
    });
    final state = ref.watch(importFlowProvider);
    if (!state.importing) return const SizedBox.shrink();
    final progress = state.progress;
    final percent = progress == null ? null : (progress * 100).round();
    final text = state.gettingReady && percent == null
        ? 'Getting ready…'
        : percent == null
        ? 'Importing…'
        : 'Importing… $percent%';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        key: importProgressKey,
        button: true,
        label: state.cancelling
            ? 'Cancelling import'
            : percent == null
            ? 'Importing'
            : 'Importing, $percent percent complete',
        hint: 'Show import progress',
        excludeSemantics: true,
        onTap: _open,
        child: InkWell(
          focusNode: _focus,
          onTap: _open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _target),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.cancelling ? 'Cancelling…' : text,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(value: progress),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows what an import asks and reports, on the screen that is listening:
/// the duplicate dialog when the import pauses on a duplicate, and when it
/// ends the summary dialog (rejected files, duplicates, replaced or kept
/// books, a cancel) or, for a plain success, a snackbar (a live region, so a
/// screen reader reads it).
///
/// Dialogs open once per question or report whichever Library screens are
/// mounted. The snackbar is shown by the screen on top only, so a folder
/// opened over the library does not say it twice. The summary dialog is
/// spoken by `ImportAnnouncer`, once.
class ImportFeedbackListener extends ConsumerWidget {
  const ImportFeedbackListener({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref
      ..listen(importFlowProvider.select((s) => s.duplicate?.id), (_, id) {
        if (id != null) showDuplicateDialogIfNeeded(context, ref);
      })
      ..listen(importFlowProvider.select((s) => s.report), (previous, report) {
        if (report == null || report.id == previous?.id) return;
        // After the frame, so the progress sheet (closing as the import ends)
        // is gone and "the screen on top" is the right one.
        SchedulerBinding.instance
          ..addPostFrameCallback((_) {
            if (!context.mounted) return;
            if (report.showsDialog) {
              showImportSummaryOnce(context, ref, report);
              return;
            }
            if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
            ScaffoldMessenger.of(context)
              ..removeCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(report.message),
                  duration: const Duration(seconds: 8),
                  showCloseIcon: true,
                  closeIconColor: Theme.of(context)
                      .colorScheme
                      .onInverseSurface,
                ),
              );
          })
          ..ensureVisualUpdate();
      });
    return child;
  }
}

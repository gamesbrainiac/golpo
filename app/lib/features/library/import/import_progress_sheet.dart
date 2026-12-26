import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the progress sheet's content.
const importSheetKey = ValueKey('import-sheet');

/// Key of the sheet's file name line.
const importSheetFileKey = ValueKey('import-sheet-file');

/// Key of the sheet's stage line (linked imports).
const importSheetStageKey = ValueKey('import-sheet-stage');

/// What a linked import is doing to the current file: "Checking", "Reading
/// details" or "Adding" (design L10). Null for the copy stage, which a linked
/// import never has.
String? linkedStageLabel(ImportStage stage) => switch (stage) {
  ImportStage.validating || ImportStage.hashing => 'Checking',
  ImportStage.readingMetadata => 'Reading details',
  ImportStage.persisting => 'Adding',
  ImportStage.copying => null,
};

/// Key of the sheet's determinate progress bar.
const importSheetBarKey = ValueKey('import-sheet-bar');

/// Key of the sheet's Cancel button.
const importSheetCancelKey = ValueKey('import-sheet-cancel');

/// Key of the sheet's Hide button.
const importSheetHideKey = ValueKey('import-sheet-hide');

/// Widest the progress card grows in landscape and on the tablet.
const importSheetMaxWidth = 440.0;

const _target = 44.0;

/// Whether the progress sheet is on screen (so a second tap on the strip does
/// not stack another one).
class ImportSheetOpen extends Notifier<bool> {
  @override
  bool build() => false;

  void opened() => state = true;

  void closed() => state = false;
}

final importSheetOpenProvider = NotifierProvider<ImportSheetOpen, bool>(
  ImportSheetOpen.new,
);

/// Shortens [text] to at most [max] characters by replacing the middle with an
/// ellipsis, so the start and the end (the extension) both stay readable.
String middleEllipsis(String text, {int max = 36}) {
  if (text.length <= max) return text;
  final keep = max - 1;
  final head = (keep * 0.6).ceil();
  final tail = keep - head;
  return '${text.substring(0, head)}…${text.substring(text.length - tail)}';
}

/// "12.3 MB" style size.
String formatBytes(int bytes) {
  const mb = 1024 * 1024;
  const gb = 1024 * mb;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / 1024).ceil()} KB';
}

/// Shows the import progress: a bottom sheet in portrait, a centred card of
/// bounded width where the shell uses the rail (landscape and the tablet).
///
/// Closing it (swipe, tap outside, back or "Hide") never cancels the import.
/// Afterwards focus goes to [returnFocusTo] while the import still runs (the
/// strip, the way back to the sheet).
Future<void> showImportProgress(
  BuildContext context, {
  FocusNode? returnFocusTo,
}) async {
  final container = ProviderScope.containerOf(context);
  final open = container.read(importSheetOpenProvider.notifier);
  if (container.read(importSheetOpenProvider)) return;
  open.opened();
  try {
    if (ShellLayout.useRail(MediaQuery.sizeOf(context))) {
      await showDialog<void>(
        context: context,
        useRootNavigator: false,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: importSheetMaxWidth),
            child: const ImportProgressPanel(),
          ),
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: false,
        isScrollControlled: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (_) => const SafeArea(child: ImportProgressPanel()),
      );
    }
  } finally {
    open.closed();
  }
  if (returnFocusTo == null) return;
  SchedulerBinding.instance
    ..addPostFrameCallback((_) {
      if (returnFocusTo.context?.mounted == true &&
          container.read(importFlowProvider).importing) {
        returnFocusTo.requestFocus();
      }
    })
    ..ensureVisualUpdate();
}

/// The content of the progress sheet.
class ImportProgressPanel extends ConsumerStatefulWidget {
  const ImportProgressPanel({super.key});

  @override
  ConsumerState<ImportProgressPanel> createState() =>
      _ImportProgressPanelState();
}

class _ImportProgressPanelState extends ConsumerState<ImportProgressPanel> {
  final _titleFocus = FocusNode(debugLabel: 'import sheet title');

  @override
  void dispose() {
    _titleFocus.dispose();
    super.dispose();
  }

  /// Closes the sheet the moment the import ends, before the summary message
  /// looks at which screen is on top.
  void _closeWhenDone(bool importing) {
    if (importing) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      importFlowProvider.select((s) => s.importing),
      (_, importing) => _closeWhenDone(importing),
    );
    final state = ref.watch(importFlowProvider);
    final theme = Theme.of(context);
    final total = state.fileTotal;
    final fraction = state.progress;
    final percent = fraction == null ? null : (fraction * 100).round();
    final current = state.batch?.current;
    final name = state.fileName;
    final stage = state.linked && current != null
        ? linkedStageLabel(current.stage)
        : null;
    final bytes = current != null && current.fileBytesTotal > 0
        ? '${formatBytes(current.fileBytesCopied)} of '
              '${formatBytes(current.fileBytesTotal)}'
        : null;
    return Padding(
      key: importSheetKey,
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Focus(
                    focusNode: _titleFocus,
                    autofocus: true,
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Importing books',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    key: importSheetFileKey,
                    name != null
                        ? middleEllipsis(name)
                        : state.gettingReady
                        ? 'Getting ready…'
                        : 'Preparing…',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                  if (total != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${state.completed} of $total '
                      '${total == 1 ? 'file' : 'files'} done',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                  if (stage != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      key: importSheetStageKey,
                      stage,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    key: importSheetBarKey,
                    value: fraction,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                    // The label is what a screen reader says; the bar's own
                    // semantic value stays the number 0 to 100.
                    semanticsLabel: percent == null
                        ? (state.gettingReady
                              ? 'Getting ready'
                              : 'Preparing import')
                        : '$percent percent complete',
                  ),
                  const SizedBox(height: 8),
                  // The bar above says the percent; this line says the bytes.
                  ExcludeSemantics(
                    excluding: bytes == null,
                    child: Text(
                      [
                        ?percent == null ? null : '$percent%',
                        ?bytes,
                      ].join(' · '),
                      semanticsLabel: bytes,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  if (state.duplicate != null && !state.cancelling) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Waiting for your choice on a duplicate',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                  if (state.cancelling) ...[
                    const SizedBox(height: 8),
                    Text('Cancelling…', style: theme.textTheme.bodyMedium),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                key: importSheetHideKey,
                style: TextButton.styleFrom(
                  minimumSize: const Size(_target, _target),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Hide'),
              ),
              FilledButton.tonal(
                key: importSheetCancelKey,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(_target, _target),
                ),
                onPressed: state.cancelling
                    ? null
                    : ref.read(importFlowProvider.notifier).cancel,
                child: Text(state.cancelling ? 'Cancelling…' : 'Cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

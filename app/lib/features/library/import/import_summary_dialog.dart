import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_modal.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the summary dialog's content.
const summaryDialogKey = ValueKey('summary-dialog');

/// Key of the summary's Done button.
const summaryDoneKey = ValueKey('summary-done');

/// Key of the summary's scrollable list.
const summaryListKey = ValueKey('summary-list');

/// Title of the summary dialog.
const summaryDialogTitle = 'Import finished';

/// Which report has been claimed for display, so the summary opens once per
/// import whichever Library screens are listening.
class _ClaimedReport extends Notifier<int> {
  @override
  int build() => 0;

  bool claim(int id) {
    if (id <= state) return false;
    state = id;
    return true;
  }
}

final _claimedReportProvider = NotifierProvider<_ClaimedReport, int>(
  _ClaimedReport.new,
);

/// Opens the summary dialog for [report] once, from the first listening
/// screen. Call it after the frame in which the progress sheet closed.
/// Returns false when [report] is not a dialog report or was shown already.
bool showImportSummaryOnce(
  BuildContext context,
  WidgetRef ref,
  ImportReport report,
) {
  final summary = report.summary;
  if (!report.showsDialog || summary == null) return false;
  if (!ref.read(_claimedReportProvider.notifier).claim(report.id)) {
    return false;
  }
  SchedulerBinding.instance
    ..addPostFrameCallback((_) {
      if (!context.mounted) return;
      showImportModal<void>(
        context,
        builder: (_) => ImportSummaryPanel(report: report, summary: summary),
      );
    })
    ..ensureVisualUpdate();
  return true;
}

sealed class _Row {
  const _Row();
}

class _Heading extends _Row {
  const _Heading(this.text);
  final String text;
}

class _Line extends _Row {
  const _Line(this.text);
  final String text;
}

List<_Row> _rows(ImportSummary s) {
  final kept = s.keptBoth;
  final added = s.imported.length - kept.length;
  return [
    _Line(s.announcement),
    if (added > 0) _Line('Imported: $added'),
    if (kept.isNotEmpty) _Line('Kept both: ${kept.length}'),
    if (s.replaced.isNotEmpty) _Line('Replaced: ${s.replaced.length}'),
    if (s.skipped.isNotEmpty) _Line('Skipped duplicates: ${s.skipped.length}'),
    if (s.rejected.isNotEmpty) _Line('Could not import: ${s.rejected.length}'),
    if (s.notAttempted.isNotEmpty)
      _Line('Not imported (cancelled): ${s.notAttempted.length}'),
    if (s.rejected.isNotEmpty) ...[
      const _Heading('Files that could not be imported'),
      for (final r in s.rejected) _Line(r.description),
    ],
    if (s.skipped.isNotEmpty) ...[
      const _Heading('Skipped duplicates'),
      for (final k in s.skipped)
        _Line(
          k.existingTitle == null
              ? '${k.fileName}: ${k.reason}'
              : '${k.fileName}: already in your library as '
                    '"${k.existingTitle}"',
        ),
    ],
    if (s.notAttempted.isNotEmpty) ...[
      const _Heading('Not imported because the import was cancelled'),
      for (final n in s.notAttempted) _Line(n),
    ],
    if (s.copiedNotes.isNotEmpty) ...[
      const _Heading('Copied into Golpo'),
      for (final n in s.copiedNotes) _Line(n),
    ],
  ];
}

/// The content of the summary dialog: the counts, then scrollable lists of
/// the rejected files with their reasons, the skipped duplicates with the
/// title they match, and the files a cancel left out; one Done button.
class ImportSummaryPanel extends StatefulWidget {
  const ImportSummaryPanel({
    super.key,
    required this.report,
    required this.summary,
  });

  final ImportReport report;
  final ImportSummary summary;

  @override
  State<ImportSummaryPanel> createState() => _ImportSummaryPanelState();
}

class _ImportSummaryPanelState extends State<ImportSummaryPanel> {
  final _titleFocus = FocusNode(debugLabel: 'import summary title');

  @override
  void dispose() {
    _titleFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = _rows(widget.summary);
    return Padding(
      key: summaryDialogKey,
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Focus(
            focusNode: _titleFocus,
            autofocus: true,
            child: Semantics(
              header: true,
              child: Text(
                summaryDialogTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.builder(
              key: summaryListKey,
              shrinkWrap: true,
              itemCount: rows.length,
              itemBuilder: (context, i) {
                final row = rows[i];
                return switch (row) {
                  _Heading(:final text) => Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 4),
                    child: Semantics(
                      header: true,
                      child: Text(text, style: theme.textTheme.titleSmall),
                    ),
                  ),
                  _Line(:final text) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      text,
                      style: i == 0
                          ? theme.textTheme.titleMedium
                          : theme.textTheme.bodyMedium,
                    ),
                  ),
                };
              },
            ),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              key: summaryDoneKey,
              style: FilledButton.styleFrom(
                minimumSize: const Size(importModalTarget, importModalTarget),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
    );
  }
}

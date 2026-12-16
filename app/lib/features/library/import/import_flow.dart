import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as path;

/// What the user chose to add.
enum ImportSource { files, folder }

/// Where the import flow is.
enum ImportPhase {
  /// Nothing is happening.
  idle,

  /// The system picker is open.
  picking,

  /// Chosen items are being imported.
  importing,
}

/// The message shown when an import ends (a seam: the summary dialog of task
/// 2.12 replaces how it is shown, not what it holds).
class ImportReport {
  const ImportReport({
    required this.id,
    required this.announcement,
    required this.problems,
    this.isError = false,
    this.summary,
  });

  /// The batch's result, when the import ran (null for an error report).
  final ImportSummary? summary;

  /// Whether this report is shown as the summary dialog: anything beyond a
  /// plain "N books imported" (rejected files, duplicates, replaced or kept
  /// books, a cancel). A plain success stays a lightweight snackbar.
  bool get showsDialog {
    final s = summary;
    if (s == null || isError) return false;
    return s.hasProblems ||
        s.cancelled ||
        s.skipped.isNotEmpty ||
        s.replaced.isNotEmpty ||
        s.keptBoth.isNotEmpty ||
        s.copiedNotes.isNotEmpty;
  }

  /// Increases with each report, so a listener shows each one once.
  final int id;

  /// The spoken summary (`ImportSummary.announcement`), or the error text.
  final String announcement;

  /// Rejected files as "name: reason", all of them.
  final List<String> problems;

  /// True when the import could not run at all.
  final bool isError;

  /// How many problems [message] names before "and N more".
  static const namedProblems = 3;

  /// The text of the message: the announcement plus the first few problems.
  String get message {
    if (problems.isEmpty) return announcement;
    final shown = problems.take(namedProblems).join('; ');
    final more = problems.length - namedProblems;
    return '$announcement. ${more > 0 ? '$shown; and $more more' : shown}';
  }
}

/// A duplicate the import is waiting on the user to decide.
class DuplicateQuestion {
  const DuplicateQuestion({required this.id, required this.info});

  /// Increases with each question, so a dialog is shown once per question.
  final int id;

  /// The incoming book and the existing one it duplicates.
  final DuplicateInfo info;
}

/// The state of the add-books flow.
class ImportFlowState {
  const ImportFlowState({
    this.phase = ImportPhase.idle,
    this.progress,
    this.batch,
    this.total,
    this.fileName,
    this.cancelling = false,
    this.report,
    this.duplicate,
    this.linked = false,
  });

  /// True while files are linked in place (no copy step to show).
  final bool linked;

  /// The duplicate the import is paused on, until the user decides.
  final DuplicateQuestion? duplicate;

  final ImportPhase phase;

  /// Share of the batch done (0 to 1) while importing; null before the first
  /// progress event.
  final double? progress;

  /// The latest progress event of the running batch.
  final ImportBatchProgress? batch;

  /// How many files the batch holds, when known before the first progress
  /// event (a folder is known only once the pipeline reports).
  final int? total;

  /// Name (never a path) of the file being imported, kept while the pipeline
  /// is between files.
  final String? fileName;

  /// True from the moment the user cancels until the pipeline has stopped.
  final bool cancelling;

  /// The latest finished import; see [ImportReport.id].
  final ImportReport? report;

  bool get busy => phase != ImportPhase.idle;
  bool get importing => phase == ImportPhase.importing;

  /// Files finished so far (imported, rejected or skipped).
  int get completed => batch?.completedBooks ?? 0;

  /// Files in the batch, or null while unknown.
  int? get fileTotal => batch?.requestCount ?? total;
}

/// Opens the picker, imports what was chosen and tracks progress.
///
/// Only one flow runs at a time: [start] while a flow is in progress is
/// ignored (the add buttons are disabled meanwhile). Cancelling the picker
/// returns quietly to idle with no report.
class ImportFlowController extends Notifier<ImportFlowState> {
  int _reports = 0;
  ImportCancelToken? _cancel;
  Completer<DuplicateDecision>? _pendingAnswer;
  int _questions = 0;

  @override
  ImportFlowState build() => const ImportFlowState();

  /// Picks [source] and imports it into [parentId] (the root when null).
  /// Completes when the flow is done; ignored when one is already running.
  Future<void> start(ImportSource source, {String? parentId}) async {
    if (state.busy) return;
    state = ImportFlowState(phase: ImportPhase.picking, report: state.report);
    final gateway = ref.read(filePickerGatewayProvider);
    PickedFiles? files;
    try {
      String? folder;
      if (source == ImportSource.files) {
        files = await gateway.pickFiles();
      } else {
        folder = await gateway.pickFolder();
      }
      if (files == null && folder == null) {
        // Cancelled: back to where the listener was, nothing said.
        state = ImportFlowState(report: state.report);
        return;
      }
      await _run(files: files, folder: folder, parentId: parentId);
    } on Object catch (error) {
      _finish(
        ImportReport(
          id: ++_reports,
          announcement: source == ImportSource.files
              ? 'Could not import the chosen files'
              : 'Could not import the chosen folder',
          problems: [_describe(error)],
          isError: true,
        ),
      );
    } finally {
      // Staged picker copies are deleted whatever happened.
      try {
        await files?.release();
      } on Object {
        // Leftover cache files are swept by the next pick.
      }
    }
  }

  Future<void> _run({
    PickedFiles? files,
    String? folder,
    String? parentId,
  }) async {
    // The token exists from the start, so a cancel while the importer is
    // still being prepared is not lost.
    final token = _cancel = ImportCancelToken();
    state = ImportFlowState(
      phase: ImportPhase.importing,
      total: files == null ? null : files.paths.length + files.linked.length,
      linked: files != null && files.linked.isNotEmpty,
      report: state.report,
    );
    await ref.read(staleImportCleanupProvider.future);
    final importer = await ref.read(libraryImporterProvider.future);
    void onProgress(ImportBatchProgress p) {
      if (!ref.mounted) return;
      final name = p.current?.fileName;
      state = ImportFlowState(
        phase: ImportPhase.importing,
        progress: p.fraction,
        batch: p,
        total: state.total,
        fileName: name == null ? state.fileName : path.basename(name),
        cancelling: state.cancelling,
        report: state.report,
        duplicate: state.duplicate,
        linked: state.linked,
      );
    }

    var summary = files != null && files.linked.isNotEmpty
        ? await importer.importLinked(
            files.linked,
            parentId: parentId,
            cancelToken: token,
            onProgress: onProgress,
          )
        : files != null
        ? await importer.importFiles(
            files.paths,
            parentId: parentId,
            cancelToken: token,
            onProgress: onProgress,
          )
        : await importer.importFolder(
            folder!,
            parentId: parentId,
            cancelToken: token,
            onProgress: onProgress,
          );
    _cancel = null;
    if (files != null && files.lostAccess.isNotEmpty) {
      summary = _withLostAccess(summary, files.lostAccess);
    }
    _finish(
      ImportReport(
        id: ++_reports,
        announcement: summary.announcement,
        problems: [for (final r in summary.rejected) r.description],
        summary: summary,
      ),
    );
  }

  /// [summary] plus the picked files whose read permission could not be kept
  /// (they never reached the importer).
  ImportSummary _withLostAccess(ImportSummary summary, List<String> names) {
    final first = summary.imported.length + summary.rejected.length;
    return ImportSummary(
      imported: summary.imported,
      replaced: summary.replaced,
      rejected: [
        ...summary.rejected,
        for (final (i, name) in names.indexed)
          RejectedFile(
            fileName: name,
            reason: RejectionReason.accessLost,
            requestIndex: first + i,
          ),
      ],
      skipped: summary.skipped,
      notAttempted: summary.notAttempted,
      cancelled: summary.cancelled,
    );
  }

  void _finish(ImportReport report) {
    _cancel = null;
    _pendingAnswer = null;
    if (!ref.mounted) return;
    state = ImportFlowState(report: report);
  }

  /// Cancels the running import: the pipeline stops at the next chunk
  /// boundary and the batch's summary lists what was imported and what was
  /// not attempted. Idempotent; does nothing when no import is running.
  void cancel() {
    final token = _cancel;
    if (token == null || !state.importing || state.cancelling) return;
    token.cancel();
    // A question still open is answered with "cancel", so nothing waits.
    final pending = _pendingAnswer;
    _pendingAnswer = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(const DuplicateDecision(DuplicateChoice.cancel));
    }
    state = ImportFlowState(
      phase: ImportPhase.importing,
      progress: state.progress,
      batch: state.batch,
      total: state.total,
      fileName: state.fileName,
      cancelling: true,
      report: state.report,
      linked: state.linked,
    );
  }

  /// Pauses the import on [info] until [answerDuplicate] (or [cancel]) ends
  /// the wait. This is what the pipeline's [DuplicateResolver] calls.
  Future<DuplicateDecision> askDuplicate(DuplicateInfo info) {
    final answer = Completer<DuplicateDecision>();
    _pendingAnswer = answer;
    state = ImportFlowState(
      phase: state.phase,
      progress: state.progress,
      batch: state.batch,
      total: state.total,
      fileName: state.fileName,
      cancelling: state.cancelling,
      report: state.report,
      duplicate: DuplicateQuestion(id: ++_questions, info: info),
      linked: state.linked,
    );
    return answer.future;
  }

  /// The user's answer to question [id]. Ignored when that question is no
  /// longer open (a late second tap). A "cancel" answer cancels the batch.
  void answerDuplicate(int id, DuplicateDecision decision) {
    final open = state.duplicate;
    final answer = _pendingAnswer;
    if (open == null || open.id != id || answer == null) return;
    if (decision.choice == DuplicateChoice.cancel) {
      cancel();
      return;
    }
    _pendingAnswer = null;
    state = ImportFlowState(
      phase: state.phase,
      progress: state.progress,
      batch: state.batch,
      total: state.total,
      fileName: state.fileName,
      cancelling: state.cancelling,
      report: state.report,
      linked: state.linked,
    );
    answer.complete(decision);
  }

  String _describe(Object error) {
    final text = error.toString();
    return text.length > 120 ? '${text.substring(0, 120)}...' : text;
  }
}

/// The duplicate resolver the importer asks: pauses the flow on a dialog.
final duplicateResolverProvider = Provider<DuplicateResolver>(
  (ref) => _FlowDuplicateResolver(ref.read(importFlowProvider.notifier)),
);

class _FlowDuplicateResolver implements DuplicateResolver {
  _FlowDuplicateResolver(this._flow);

  final ImportFlowController _flow;

  @override
  Future<DuplicateDecision> resolve(DuplicateInfo info) =>
      _flow.askDuplicate(info);
}

/// The add-books flow.
final importFlowProvider =
    NotifierProvider<ImportFlowController, ImportFlowState>(
      ImportFlowController.new,
    );

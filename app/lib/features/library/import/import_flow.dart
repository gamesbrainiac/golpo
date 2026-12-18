import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo/platform/incoming_files/incoming_files.dart';
import 'package:golpo/platform/incoming_files/incoming_files_resolver.dart';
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
    this.gettingReady = false,
  });

  /// True from the moment the picker closes until the first file starts: the
  /// grants are being checked and the importer prepared. The sheet shows
  /// "Getting ready" meanwhile, and Cancel works.
  final bool gettingReady;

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
  final List<IncomingFile> _incomingQueue = [];

  @override
  ImportFlowState build() => const ImportFlowState();

  /// Picks [source] and imports it into [parentId] (the root when null).
  /// Completes when the flow is done; ignored when one is already running.
  Future<void> start(ImportSource source, {String? parentId}) async {
    if (state.busy) return;
    state = ImportFlowState(phase: ImportPhase.picking, report: state.report);
    final gateway = ref.read(filePickerGatewayProvider);
    PickedFiles? files;
    String? folder;
    try {
      // The sheet opens the moment the system picker closes with a choice,
      // before the grants are checked and the importer is prepared. When the
      // user backed out, nothing was shown.
      if (source == ImportSource.files) {
        files = await gateway.pickFiles(onPicked: _gettingReady);
      } else {
        folder = await gateway.pickFolder(onPicked: _gettingReady);
      }
      if (files == null && folder == null) {
        // Cancelled: back to where the listener was, nothing said.
        _cancel = null;
        state = ImportFlowState(report: state.report);
        return;
      }
      if (_cancel?.isCancelled ?? false) {
        // Cancelled while getting ready: nothing is imported, and the grants
        // the pick took are given back.
        await _giveBack(files, folder);
        _finishQuietly();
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
    await _drainIncoming();
  }

  /// The text shown when everything another app shared is not audio.
  static const unsupportedMessage = 'This format is not supported';

  /// Imports [files] that other apps shared or opened with Golpo (task 2.13,
  /// design L9): each supported audio file becomes its own book, copied once
  /// straight from the sender's temporary permission into Golpo's storage
  /// (never linked); anything else is reported as not supported. Files that
  /// arrive while another flow runs wait and are imported right after it.
  /// The current screen and tab are left alone.
  Future<void> startIncoming(
    List<IncomingFile> files, {
    String? parentId,
  }) async {
    if (files.isEmpty) return;
    if (state.busy) {
      _incomingQueue.addAll(files);
      return;
    }
    _gettingReady();
    try {
      final batch = await resolveIncoming(
        files,
        ref.read(documentAccessProvider),
      );
      if (batch.sources.isEmpty && batch.paths.isEmpty) {
        _finish(
          ImportReport(
            id: ++_reports,
            announcement: unsupportedMessage,
            problems: const [],
          ),
        );
      } else if (batch.sources.isNotEmpty) {
        // Android: copied once from the shared document. Files that came as
        // plain paths (not on the same platform in practice) follow.
        _incomingQueue.addAll([
          for (final p in batch.paths)
            IncomingFile(uri: Uri.file(p).toString()),
        ]);
        await _run(
          files: PickedFiles.linked(batch.sources),
          parentId: parentId,
          unsupported: batch.unsupported,
        );
      } else {
        // iOS: the system's copy in the Inbox; deleted once imported.
        final copies = PickedFiles(
          batch.paths,
          onRelease: () async {
            for (final path in batch.paths) {
              final f = File(path);
              if (f.existsSync()) await f.delete();
            }
          },
        );
        try {
          await _run(
            files: copies,
            parentId: parentId,
            unsupported: batch.unsupported,
          );
        } finally {
          await copies.release();
        }
      }
    } on Object catch (error) {
      _finish(
        ImportReport(
          id: ++_reports,
          announcement: 'Could not import the shared files',
          problems: [_describe(error)],
          isError: true,
        ),
      );
    }
    await _drainIncoming();
  }

  Future<void> _drainIncoming() async {
    if (_incomingQueue.isEmpty || state.busy || !ref.mounted) return;
    final next = List<IncomingFile>.of(_incomingQueue);
    _incomingQueue.clear();
    await startIncoming(next);
  }

  /// The picker closed with a choice: show progress now.
  void _gettingReady() {
    _cancel = ImportCancelToken();
    state = ImportFlowState(
      phase: ImportPhase.importing,
      gettingReady: true,
      report: state.report,
    );
  }

  /// Releases the grants a cancelled pick took that no book uses.
  Future<void> _giveBack(PickedFiles? files, String? folder) async {
    final uris = [
      ?folder,
      if (files != null)
        for (final s in files.linked) s.grantUri,
    ];
    if (uris.isEmpty) return;
    try {
      final repository = await ref.read(libraryRepositoryProvider.future);
      await GrantReleaser(
        repository,
        ref.read(documentAccessProvider),
      ).releaseUnused(uris);
    } on Object {
      // The start-up sweep releases what is left.
    }
  }

  /// Ends a cancelled getting-ready state: no report, the add buttons are
  /// enabled again.
  void _finishQuietly() {
    _cancel = null;
    if (!ref.mounted) return;
    state = ImportFlowState(report: state.report);
  }

  Future<void> _run({
    PickedFiles? files,
    String? folder,
    String? parentId,
    List<String> unsupported = const [],
  }) async {
    // The token exists from the start, so a cancel while the importer is
    // still being prepared is not lost.
    final token = _cancel ??= ImportCancelToken();
    state = ImportFlowState(
      phase: ImportPhase.importing,
      total: files == null ? null : files.paths.length + files.linked.length,
      linked: files != null && files.linked.any((s) => !s.copyOnce),
      gettingReady: true,
      cancelling: state.cancelling,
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
        // The first file has started.
        gettingReady:
            state.gettingReady && p.current == null && p.fraction <= 0,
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
      summary = _withRejected(
        summary,
        files.lostAccess,
        RejectionReason.accessLost,
      );
    }
    if (unsupported.isNotEmpty) {
      summary = _withRejected(
        summary,
        unsupported,
        RejectionReason.unsupportedFormat,
      );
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

  /// [summary] plus files that never reached the importer, each named in
  /// [names] and rejected for [reason] (a read permission that could not be
  /// kept, a shared file that is not audio).
  ImportSummary _withRejected(
    ImportSummary summary,
    List<String> names,
    RejectionReason reason,
  ) {
    final first = summary.imported.length + summary.rejected.length;
    return ImportSummary(
      imported: summary.imported,
      replaced: summary.replaced,
      rejected: [
        ...summary.rejected,
        for (final (i, name) in names.indexed)
          RejectedFile(fileName: name, reason: reason, requestIndex: first + i),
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
      gettingReady: state.gettingReady,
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
      gettingReady: state.gettingReady,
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
      gettingReady: state.gettingReady,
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

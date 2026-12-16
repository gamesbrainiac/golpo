import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_lifecycle.dart';

/// Decides what a screen reader is told while an import runs.
///
/// Policy (kept small so a listener is never flooded):
/// - once when the picker closes ("Getting ready to import"), then once
///   when the first file starts ("Importing 5 files");
/// - once per quarter of the batch (25, 50 and 75 percent), never per chunk;
/// - once when cancelling starts;
/// - while the app is in the background nothing is said; when it returns,
///   one line states the true current progress.
/// The final summary dialog's sentence (`ImportSummary.announcement`) is
/// spoken here, once. A plain-success snackbar is a live region and speaks
/// for itself.
class ImportAnnouncementPolicy {
  bool _started = false;
  bool _ready = false;
  bool _cancelling = false;
  bool _wasAway = false;
  int _quarter = 0;
  int _reportSeen = 0;
  String? _summary;

  /// What to say for [state] now; call on every flow or lifecycle change.
  List<String> update(ImportFlowState state, {required bool away}) {
    // The summary dialog's sentence is spoken once, when the app is in the
    // foreground (held until it returns otherwise). A plain success is a
    // snackbar, a live region that speaks for itself.
    final report = state.report;
    if (report != null && report.id != _reportSeen) {
      _reportSeen = report.id;
      if (report.showsDialog) _summary = report.announcement;
    }
    final summary = _summary;
    if (!state.importing) {
      _started = false;
      _ready = false;
      _cancelling = false;
      _wasAway = false;
      _quarter = 0;
      if (summary == null || away) return const [];
      _summary = null;
      return [summary];
    }
    final said = <String>[];
    final percent = ((state.progress ?? 0) * 100).round();
    final files = state.fileTotal;
    final quarter = ((state.progress ?? 0) * 4).floor().clamp(0, 3);
    final returned = _wasAway && !away;
    _wasAway = away;
    if (!_started) {
      _started = true;
      _ready = state.gettingReady;
      if (!away) {
        said.add(
          state.gettingReady
              ? 'Getting ready to import'
              : files == null
              ? 'Importing'
              : 'Importing $files ${files == 1 ? 'file' : 'files'}',
        );
      }
    } else if (state.cancelling && !_cancelling) {
      _ready = false;
      if (!away) said.add('Cancelling import');
    } else if (_ready && !state.gettingReady) {
      // The first file started: say what the import is now.
      _ready = false;
      if (!away) {
        said.add(
          files == null
              ? 'Importing'
              : 'Importing $files ${files == 1 ? 'file' : 'files'}',
        );
      }
    } else if (returned) {
      // While a duplicate waits, its dialog is what the listener needs.
      if (state.duplicate == null) {
        said.add(
          state.cancelling
              ? 'Cancelling import'
              : 'Importing, $percent percent complete',
        );
      }
    } else if (quarter > _quarter && !away && !state.cancelling) {
      said.add('$percent percent complete');
    }
    _cancelling = state.cancelling;
    if (quarter > _quarter) _quarter = quarter;
    return said;
  }
}

/// Speaks the import's progress to a screen reader per
/// [ImportAnnouncementPolicy]. One instance for the whole app (above the
/// navigator), so a folder screen over the library does not say it twice.
class ImportAnnouncer extends ConsumerStatefulWidget {
  const ImportAnnouncer({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ImportAnnouncer> createState() => _ImportAnnouncerState();
}

class _ImportAnnouncerState extends ConsumerState<ImportAnnouncer> {
  final _policy = ImportAnnouncementPolicy();

  void _speak() {
    final away = isAway(ref.read(appLifecycleProvider));
    final lines = _policy.update(ref.read(importFlowProvider), away: away);
    if (lines.isEmpty) return;
    final view = View.of(context);
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    for (final line in lines) {
      SemanticsService.sendAnnouncement(view, line, direction);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(importFlowProvider, (_, _) => _speak())
      ..listen(appLifecycleProvider, (_, _) => _speak());
    return widget.child;
  }
}

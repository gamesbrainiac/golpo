import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo_core/golpo_core.dart';

/// Decides what the Downloads tab says to a screen reader, and when (spec
/// "Downloads accessibility and layout"): a state change of a title once and
/// politely (started, paused, waiting with its reason, finished, needs
/// attention), and progress only when it passes a step of
/// [DownloadsPolicy.announceStepPercent] (never for a text, which is quiet).
/// The first snapshot is taken in silently, so opening the tab never reads
/// out the queue; nothing is repeated when the same snapshot arrives again.
final class DownloadAnnouncementPolicy {
  bool _seeded = false;
  final _said = <String, String>{};
  final _step = <String, int>{};

  /// The lines [items] add to those already spoken, in order.
  List<String> update(List<DownloadItem> items) {
    final lines = <String>[];
    final seen = <String>{};
    for (final item in items) {
      seen.add(item.id);
      final pending = item.pending;
      final key =
          '${item.entry.state.name}|${item.entry.stateReason}|'
          '${item.errorCode}';
      final step = _stepOf(item);
      final before = _said[item.id];
      final stepBefore = _step[item.id];
      _said[item.id] = key;
      _step[item.id] = step;
      if (!_seeded) continue;
      final title = DownloadsText.clip(item.entry.title);
      if (pending != null) {
        // Once per change of what the title waits for; never progress.
        if (before != key) {
          lines.add(
            '$title, ${DownloadsText.pendingHeading.toLowerCase()}. '
            '${DownloadsText.pendingStatus(pending.status, item.sourceName ?? item.entry.pluginId)}',
          );
        }
      } else if (before != key) {
        final line = _stateLine(item, title);
        if (line != null) lines.add(line);
      } else if (item.entry.state == DownloadEntryState.active &&
          item.entry.kind.postsSurfaces &&
          stepBefore != null &&
          step > stepBefore) {
        lines.add('$title, $step percent');
      }
    }
    _said.removeWhere((id, _) => !seen.contains(id));
    _step.removeWhere((id, _) => !seen.contains(id));
    _seeded = true;
    return lines;
  }

  /// [lines] as one announcement, so several titles that change in the same
  /// update are read in one go, in list order, instead of as a burst that
  /// cuts each other off. Null when there is nothing to say.
  static String? coalesce(List<String> lines) {
    if (lines.isEmpty) return null;
    return DownloadsText.sentences(lines);
  }

  int _stepOf(DownloadItem item) {
    const n = DownloadsPolicy.announceStepPercent;
    return item.percent ~/ n * n;
  }

  String? _stateLine(DownloadItem item, String title) {
    final entry = item.entry;
    return switch (entry.state) {
      // Once, when the entry appears; polls do not change the key.
      DownloadEntryState.preparing =>
        '$title, ${_lower(PreparingStrings.status)}',
      DownloadEntryState.active => '$title, downloading',
      DownloadEntryState.paused => '$title, paused',
      DownloadEntryState.queued || DownloadEntryState.waiting =>
        '$title, ${_lower(DownloadsText.waiting(entry))}',
      DownloadEntryState.needsAttention =>
        '$title needs attention. ${DownloadsText.attention(item)}',
      // Text entries are quiet: the card announces its own "linked".
      DownloadEntryState.finished when !entry.kind.postsSurfaces => null,
      DownloadEntryState.finished =>
        '$title, ${_lower(DownloadsText.addedToLibrary)}',
    };
  }

  String _lower(String s) =>
      s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);
}

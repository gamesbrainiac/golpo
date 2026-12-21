import 'package:golpo/features/search/search_filters.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';

/// Decides what the Search tab says to a screen reader, and when (spec
/// "Search screen accessibility and states" and "Incremental arrival per
/// source"). Exactly four things are spoken, each politely and once:
///
/// * a plugin section arrived with results: "Mock Store, 20 results";
/// * a plugin section failed (a problem the section explains, not the
///   sign-in prompt, which is a control the reader finds by itself);
/// * the query ran offline;
/// * a rate-limit wait is over (announced by the control that waited; see
///   [rateLimitLifted]).
///
/// The library's own section is never announced: it answers within a
/// keystroke, so it would speak on every query. Nothing is repeated when the
/// state is rebuilt or re-emitted with the same statuses, and a new query (a
/// new generation) starts again from nothing said.
class SearchAnnouncementPolicy {
  int? _generation;
  bool _offlineSaid = false;
  final _said = <String, SourceStatus>{};

  /// The announcements [state] adds to those already made, in order.
  List<String> update(SearchState state) {
    if (state.generation != _generation) {
      _generation = state.generation;
      _offlineSaid = false;
      _said.clear();
    }
    final lines = <String>[];
    if (state.offline && !_offlineSaid) {
      _offlineSaid = true;
      lines.add(SearchStrings.offlineBanner);
    }
    for (final section in state.sections) {
      final source = section.source;
      if (source.kind == SearchSourceKind.library) continue;
      final status = section.state.status;
      final line = _lineFor(section);
      if (line == null) {
        // Back to loading (a retry): the next answer is news again.
        if (status == SourceStatus.searching || status == SourceStatus.idle) {
          _said.remove(source.id);
        }
        continue;
      }
      if (_said[source.id] == status) continue;
      _said[source.id] = status;
      lines.add(line);
    }
    return lines;
  }

  String? _lineFor(SearchSection section) {
    final name = section.source.displayName;
    final s = section.state;
    if (s.status == SourceStatus.results) {
      return SearchScreenText.sectionNote(name, s.results.length);
    }
    if (s.status == SourceStatus.needsSignIn || !isSourceProblem(s.status)) {
      return null;
    }
    final message = sectionMessage(s, sourceName: name);
    if (message == null) return null;
    return message.contains(name) ? message : '$name: $message';
  }

  /// What the control of [sourceName] says when its wait is over.
  static String rateLimitLifted(String sourceName) =>
      SearchScreenText.rateLimitLifted(sourceName);
}

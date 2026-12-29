import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/search/search_announcements.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_result_row.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of a section's header; the value is the source id.
ValueKey<String> searchSectionHeaderKey(String sourceId) =>
    ValueKey('search-section:$sourceId');

/// Key of a section's retry control.
ValueKey<String> searchRetryKey(String sourceId) =>
    ValueKey('search-retry:$sourceId');

/// Key of a section's sign-in control.
ValueKey<String> searchSignInKey(String sourceId) =>
    ValueKey('search-sign-in:$sourceId');

/// Key of a section's footer control ("Show more" or its retry).
ValueKey<String> searchFooterActionKey(String sourceId) =>
    ValueKey('search-footer:$sourceId');

/// Key of the note that points to the plugin list.
const searchAddPluginNoteKey = ValueKey('search-add-plugin-note');

/// Key of the line that says plugins have not been asked yet.
const searchWaitingLineKey = ValueKey('search-waiting-line');

/// Key of the control that asks the plugins at once.
const searchNowKey = ValueKey('search-now');

/// Key of a result row; the value is source id and item id.
ValueKey<String> searchResultKey(String sourceId, String itemId) =>
    ValueKey('search-result:$sourceId:$itemId');

/// The grouped results of one search: one section per source in the
/// coordinator's fixed order, each answering on its own (loading, rows, empty
/// or a problem with its action). The rows are built lazily; sections that
/// arrive later only change what is below the ones already shown.
class SearchResultsList extends StatelessWidget {
  const SearchResultsList({
    required this.state,
    required this.onRetry,
    required this.onLoadMore,
    required this.onOpen,
    required this.onAddPlugin,
    required this.onSearchNow,
    this.onSignIn,
    this.onlySourceId,
    super.key,
  });

  final SearchState state;
  final void Function(String sourceId) onRetry;
  final void Function(String sourceId) onLoadMore;
  final void Function(SearchResultVm result) onOpen;
  final VoidCallback onAddPlugin;

  /// Asks the plugins at once, as Search on the keyboard does.
  final VoidCallback onSearchNow;

  /// Starts the sign-in of a plugin whose section needs it.
  final void Function(String sourceId)? onSignIn;

  /// When set, only the section of this source is shown (a filter chip).
  final String? onlySourceId;

  @override
  Widget build(BuildContext context) {
    final entries = <Widget>[];
    // While no plugin has anything to show, one line stands where their
    // sections will come; it replaces nothing above it.
    final oneLine = onlySourceId == null && _allPluginsWait(state);
    var waiting = false;
    for (final section in state.sections) {
      if (section.state.status == SourceStatus.idle && oneLine) {
        if (!waiting) {
          entries.add(
            SearchWaitingNote(query: state.query, onSearchNow: onSearchNow),
          );
        }
        waiting = true;
        continue;
      }
      if (onlySourceId != null && section.source.id != onlySourceId) continue;
      final source = section.source;
      final s = section.state;
      entries.add(SearchSectionHeader(source: source, state: s));
      switch (s.status) {
        case SourceStatus.idle:
          entries.add(
            waiting
                ? SearchSectionMessage(
                    SearchScreenText.waitingLine(state.query),
                  )
                : SearchWaitingNote(
                    query: state.query,
                    onSearchNow: onSearchNow,
                  ),
          );
          waiting = true;
        case SourceStatus.searching:
          entries.add(const SearchSectionMessage(SearchScreenText.searching));
        case SourceStatus.empty:
          entries.add(const SearchSectionMessage(SearchScreenText.noMatches));
        case SourceStatus.results:
          for (final result in s.results) {
            entries.add(
              SearchResultRow(
                result: result,
                onTap: () => onOpen(result),
                inkKey: searchResultKey(result.source.id, result.itemId),
              ),
            );
          }
          entries.addAll(
            searchSectionFooter(context, source, s, onLoadMore: onLoadMore),
          );
        case _:
          entries.add(
            s.status == SourceStatus.needsSignIn
                ? SearchSectionSignIn(source: source, onSignIn: onSignIn)
                : SearchSectionProblem(
                    source: source,
                    state: s,
                    onRetry: onRetry,
                  ),
          );
      }
    }
    final libraryOnly = state.sections.every(
      (s) => s.source.kind == SearchSourceKind.library,
    );
    if (libraryOnly) {
      entries.add(_AddPluginNote(onTap: onAddPlugin));
    }
    return CoveredListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, i) => entries[i],
    );
  }

  static bool _allPluginsWait(SearchState state) => state.sections.every(
    (s) =>
        s.source.kind == SearchSourceKind.library ||
        s.state.status == SourceStatus.idle,
  );
}

/// Says that the plugins have not been asked for [query] yet and why, with a
/// control that asks them now (the keyboard may be closed). It is not
/// announced: it stands after the library's results, and it goes by itself.
class SearchWaitingNote extends StatelessWidget {
  const SearchWaitingNote({
    required this.query,
    required this.onSearchNow,
    super.key,
  });

  final String query;
  final VoidCallback onSearchNow;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(SearchScreenText.waitingLine(query), key: searchWaitingLineKey),
        TextButton(
          key: searchNowKey,
          style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
          onPressed: onSearchNow,
          child: const Text(
            SearchScreenText.searchNow,
            semanticsLabel: SearchScreenText.searchNowLabel,
          ),
        ),
      ],
    ),
  );
}

/// The footer of a section with results: its note and its "Show more" (or
/// retry) control, shared with the Link a text screen.
List<Widget> searchSectionFooter(
  BuildContext context,
  SearchSource source,
  SourceState s, {
  required void Function(String sourceId) onLoadMore,
}) {
  final message = sectionFooterMessage(s);
  final action = sectionFooterAction(s);
  return [
    if (message != null) SearchSectionMessage(message),
    if (action != null)
      _Cooldown(
        // A page load that was rate limited waits like a section does.
        wait: s.pagingFailure == SourceStatus.rateLimited
            ? s.retryAfterSeconds
            : null,
        blocked: !sectionFooterActionEnabled(s),
        onElapsed: () => announceToScreenReader(
          context,
          SearchAnnouncementPolicy.rateLimitLifted(source.displayName),
        ),
        builder: (context, enabled) => Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            button: true,
            enabled: enabled,
            label: action == SearchStrings.showMore
                ? SearchScreenText.showMoreFrom(source.displayName)
                : action,
            excludeSemantics: true,
            onTap: enabled ? () => onLoadMore(source.id) : null,
            child: TextButton(
              key: searchFooterActionKey(source.id),
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              onPressed: enabled ? () => onLoadMore(source.id) : null,
              child: Text(action),
            ),
          ),
        ),
      ),
  ];
}

/// A section's heading with its result count, as the Search tab shows it.
class SearchSectionHeader extends StatelessWidget {
  const SearchSectionHeader({
    required this.source,
    required this.state,
    this.count,
    super.key,
  });

  final SearchSource source;
  final SourceState state;

  /// The number of rows shown when it differs from the section's results
  /// (a filter hides some).
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = state.status == SourceStatus.results
        ? SearchScreenText.sectionNote(
            source.displayName,
            count ?? state.results.length,
          )
        : null;
    return Semantics(
      header: true,
      label: note ?? source.displayName,
      excludeSemantics: true,
      child: Padding(
        key: searchSectionHeaderKey(source.id),
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(source.displayName, style: theme.textTheme.titleMedium),
            if (note != null) Text(note, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// A plain line inside a section (searching, no matches, a problem).
class SearchSectionMessage extends StatelessWidget {
  const SearchSectionMessage(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(text),
  );
}

/// A section that needs an account: its one control is the sign-in action,
/// worded "Sign in to search" plus the name.
/// The sign-in control of a section that needs an account.
class SearchSectionSignIn extends StatelessWidget {
  const SearchSectionSignIn({
    required this.source,
    required this.onSignIn,
    super.key,
  });

  final SearchSource source;
  final void Function(String sourceId)? onSignIn;

  @override
  Widget build(BuildContext context) {
    final label = SearchStrings.signInTo(source.displayName);
    return Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.tonal(
        key: searchSignInKey(source.id),
        style: FilledButton.styleFrom(minimumSize: const Size(44, 44)),
        onPressed: onSignIn == null ? null : () => onSignIn!(source.id),
        child: Text(label),
      ),
    );
  }
}

/// A section's problem line and its retry control.
class SearchSectionProblem extends ConsumerWidget {
  const SearchSectionProblem({
    required this.source,
    required this.state,
    required this.onRetry,
    super.key,
  });

  final SearchSource source;
  final SourceState state;
  final void Function(String sourceId) onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = sectionMessage(state, sourceName: source.displayName);
    final action = sectionAction(state);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (message != null) SearchSectionMessage(message),
        if (action != null)
          _Cooldown(
            wait: state.status == SourceStatus.rateLimited
                ? state.retryAfterSeconds
                : null,
            blocked: !sectionActionEnabled(state),
            onElapsed: () => announceToScreenReader(
              context,
              SearchAnnouncementPolicy.rateLimitLifted(source.displayName),
            ),
            builder: (context, enabled) => Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonal(
                key: searchRetryKey(source.id),
                style: FilledButton.styleFrom(minimumSize: const Size(44, 44)),
                onPressed: enabled ? () => onRetry(source.id) : null,
                child: Text(action),
              ),
            ),
          ),
      ],
    );
  }
}

/// Builds a control that is disabled while [blocked] and turns enabled once
/// the rate-limit wait has passed. The core leaves the re-enabling to the
/// screen: this is a single one-shot timer on the app clock, cancelled when
/// the control goes away or is rebuilt for another state, so it never keeps
/// `pumpAndSettle` waiting.
class _Cooldown extends ConsumerStatefulWidget {
  const _Cooldown({
    required this.wait,
    required this.blocked,
    required this.builder,
    this.onElapsed,
  });

  /// Called once when the wait is over (it announces that the control works).
  final VoidCallback? onElapsed;

  /// The plugin's retry hint, in seconds (a minute when it gave none).
  final int? wait;
  final bool blocked;
  final Widget Function(BuildContext context, bool enabled) builder;

  @override
  ConsumerState<_Cooldown> createState() => _CooldownState();
}

class _CooldownState extends ConsumerState<_Cooldown> {
  Timer? _timer;
  var _elapsed = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(_Cooldown old) {
    super.didUpdateWidget(old);
    if (old.blocked != widget.blocked || old.wait != widget.wait) {
      _timer?.cancel();
      _elapsed = false;
      _arm();
    }
  }

  void _arm() {
    if (!widget.blocked) return;
    final seconds = widget.wait ?? searchDefaultBackoffSeconds;
    _timer = ref.read(searchClockProvider).schedule(
      Duration(seconds: seconds < 1 ? 1 : seconds),
      () {
        if (!mounted) return;
        setState(() => _elapsed = true);
        widget.onElapsed?.call();
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, !widget.blocked || _elapsed);
}

class _AddPluginNote extends StatelessWidget {
  const _AddPluginNote({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      key: searchAddPluginNoteKey,
      style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
      onPressed: onTap,
      child: const Text(SearchScreenText.addPluginNote),
    ),
  );
}

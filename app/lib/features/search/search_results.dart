import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of a section's header; the value is the source id.
ValueKey<String> searchSectionHeaderKey(String sourceId) =>
    ValueKey('search-section:$sourceId');

/// Key of a section's retry control.
ValueKey<String> searchRetryKey(String sourceId) =>
    ValueKey('search-retry:$sourceId');

/// Key of a section's footer control ("Show more" or its retry).
ValueKey<String> searchFooterActionKey(String sourceId) =>
    ValueKey('search-footer:$sourceId');

/// Key of the note that points to the plugin list.
const searchAddPluginNoteKey = ValueKey('search-add-plugin-note');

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
    super.key,
  });

  final SearchState state;
  final void Function(String sourceId) onRetry;
  final void Function(String sourceId) onLoadMore;
  final void Function(SearchResultVm result) onOpen;
  final VoidCallback onAddPlugin;

  @override
  Widget build(BuildContext context) {
    final entries = <Widget>[];
    for (final section in state.sections) {
      final source = section.source;
      final s = section.state;
      entries.add(_SectionHeader(source: source, state: s));
      switch (s.status) {
        case SourceStatus.idle || SourceStatus.searching:
          entries.add(const _Message(SearchScreenText.searching));
        case SourceStatus.empty:
          entries.add(const _Message(SearchScreenText.noMatches));
        case SourceStatus.results:
          for (final result in s.results) {
            entries.add(
              _ResultRow(result: result, onTap: () => onOpen(result)),
            );
          }
          entries.addAll(_footer(source, s));
        case _:
          entries.add(_Problem(source: source, state: s, onRetry: onRetry));
      }
    }
    final libraryOnly = state.sections.every(
      (s) => s.source.kind == SearchSourceKind.library,
    );
    if (libraryOnly) {
      entries.add(_AddPluginNote(onTap: onAddPlugin));
    }
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, i) => entries[i],
    );
  }

  List<Widget> _footer(SearchSource source, SourceState s) {
    final message = sectionFooterMessage(s);
    final action = sectionFooterAction(s);
    return [
      if (message != null) _Message(message),
      if (action != null)
        _Cooldown(
          // A page load that was rate limited waits like a section does.
          wait: s.pagingFailure == SourceStatus.rateLimited
              ? s.retryAfterSeconds
              : null,
          blocked: !sectionFooterActionEnabled(s),
          builder: (context, enabled) => Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: true,
              enabled: enabled,
              label: action == SearchStrings.showMore
                  ? SearchScreenText.showMoreFrom(source.displayName)
                  : action,
              excludeSemantics: true,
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
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.source, required this.state});

  final SearchSource source;
  final SourceState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = state.status == SourceStatus.results
        ? SearchScreenText.sectionNote(source.displayName, state.results.length)
        : null;
    return MergeSemantics(
      child: Semantics(
        header: true,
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
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(text),
  );
}

class _Problem extends ConsumerWidget {
  const _Problem({
    required this.source,
    required this.state,
    required this.onRetry,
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
        if (message != null)
          Semantics(liveRegion: true, child: _Message(message)),
        if (action != null)
          _Cooldown(
            wait: state.status == SourceStatus.rateLimited
                ? state.retryAfterSeconds
                : null,
            blocked: !sectionActionEnabled(state),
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
  });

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
        if (mounted) setState(() => _elapsed = true);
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

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.result, required this.onTap});

  final SearchResultVm result;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final second = [
      if (result.authors.isNotEmpty) SearchStrings.people(result.authors),
      result.source.displayName,
    ].join(SearchScreenText.lineSeparator);
    // Plugin text is plain Text and nothing else: never parsed or linked.
    return Semantics(
      button: true,
      label: result.spokenLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: searchResultKey(result.source.id, result.itemId),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge,
                ),
                Text(
                  second,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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

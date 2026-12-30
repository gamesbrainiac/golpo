/// The sheet and the library line of "Find missing details"
/// (complete-book-details task 3.2).
///
/// The sheet first says what is sent to which plugin (design D5); nothing is
/// sent before Start. Then it shows how far the search is and what it found.
/// Closing it never stops the search; the line in the library opens it again.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/import/import_modal.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:golpo/features/plugins/enrichment/details_search.dart';
import 'package:golpo/features/plugins/enrichment/details_search_text.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart'
    show pluginDetailLocation, pluginsLocation;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show BookLookupOutcome;
import 'package:material_ui/material_ui.dart';

const detailsSearchSheetKey = ValueKey('details-search-sheet');
const detailsSearchStripKey = ValueKey('details-search-strip');
const detailsSearchStartKey = ValueKey('details-search-start');
const detailsSearchStopKey = ValueKey('details-search-stop');
const detailsSearchGoOnKey = ValueKey('details-search-go-on');
const detailsSearchCloseKey = ValueKey('details-search-close');
const detailsSearchDoneKey = ValueKey('details-search-done');
const detailsSearchTryAgainKey = ValueKey('details-search-try-again');
const detailsSearchPluginsKey = ValueKey('details-search-plugins');

/// Key of the row of book [id] in a list of the result.
ValueKey<String> detailsSearchBookKey(String id) =>
    ValueKey('details-search-book-$id');

/// Key of the button that opens the page of plugin [id] to sign in.
ValueKey<String> detailsSearchSignInKey(String id) =>
    ValueKey('details-search-sign-in-$id');

const _target = Size(48, 48);

/// Offers to look for the missing details of the books [bookIds] gives.
/// [onStart] is called when the user starts it.
Future<void> findMissingDetails(
  BuildContext context,
  Future<List<String>> bookIds, {
  VoidCallback? onStart,
}) async {
  final List<String> ids;
  try {
    ids = await bookIds;
  } on Object {
    return;
  }
  if (!context.mounted) return;
  await _show(context, ids, onStart);
}

/// Offers it for every book in the folder [parentId], or in the whole library
/// when that is null.
Future<void> findMissingDetailsIn(
  BuildContext context,
  WidgetRef ref,
  String? parentId,
) => findMissingDetails(context, () async {
  final library = await ref.read(libraryRepositoryProvider.future);
  return booksAmong(library, await library.listChildren(parentId));
}());

Future<void> _show(
  BuildContext context, [
  List<String>? bookIds,
  VoidCallback? onStart,
]) => showImportModal<void>(
  context,
  builder: (_) => DetailsSearchSheet(bookIds: bookIds, onStart: onStart),
);

/// A line under the library's header while there is a search or a result that
/// was not closed; it opens the sheet.
class DetailsSearchStrip extends ConsumerWidget {
  const DetailsSearchStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(detailsSearchProvider);
    if (state.phase == DetailsSearchPhase.none) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: detailsSearchStripKey,
          style: TextButton.styleFrom(minimumSize: _target),
          onPressed: () => unawaited(_show(context)),
          icon: const Icon(Icons.manage_search),
          label: Text(DetailsSearchText.strip(state)),
        ),
      ),
    );
  }
}

/// The sheet's content: the question for [bookIds], or the search there is.
class DetailsSearchSheet extends ConsumerStatefulWidget {
  const DetailsSearchSheet({super.key, this.bookIds, this.onStart});

  final List<String>? bookIds;
  final VoidCallback? onStart;

  @override
  ConsumerState<DetailsSearchSheet> createState() => _DetailsSearchSheetState();
}

class _DetailsSearchSheetState extends ConsumerState<DetailsSearchSheet> {
  /// The books the user is still asked about.
  late List<String>? _asking = widget.bookIds;

  DetailsSearch get _search => ref.read(detailsSearchProvider.notifier);

  void _pop() => Navigator.of(context).pop();

  void _start(List<String> ids, List<DetailSourcePlugin> sources) {
    unawaited(_search.start(ids, sources));
    setState(() => _asking = null);
    widget.onStart?.call();
  }

  void _openPlugins() {
    final router = GoRouter.of(context);
    _pop();
    router.go(pluginsLocation);
  }

  void _openPlugin(String id) {
    final router = GoRouter.of(context);
    _pop();
    unawaited(router.push(pluginDetailLocation(id)));
  }

  @override
  Widget build(BuildContext context) {
    final asking = _asking;
    final (title, body, buttons) = asking == null
        ? _result(ref.watch(detailsSearchProvider))
        : _question(asking);
    return Padding(
      key: detailsSearchSheetKey,
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: CustomScrollView(
              shrinkWrap: true,
              slivers: [
                SliverToBoxAdapter(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
                ...body,
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: buttons,
          ),
        ],
      ),
    );
  }

  Widget _quiet(Key key, String label, VoidCallback onPressed) => TextButton(
    key: key,
    style: TextButton.styleFrom(minimumSize: _target),
    onPressed: onPressed,
    child: Text(label),
  );

  Widget _filled(Key key, String label, VoidCallback onPressed) => FilledButton(
    key: key,
    style: FilledButton.styleFrom(minimumSize: _target),
    onPressed: onPressed,
    child: Text(label),
  );

  Widget _line(String text, {bool heading = false, bool live = false}) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(top: heading ? 8 : 0, bottom: 8),
      child: Semantics(
        header: heading,
        liveRegion: live,
        child: Text(text, style: heading ? theme.titleMedium : theme.bodyLarge),
      ),
    );
  }

  (String, List<Widget>, List<Widget>) _question(List<String> ids) {
    final cancel = _quiet(
      detailsSearchCloseKey,
      DetailsSearchText.cancel,
      _pop,
    );
    final (List<Widget> lines, List<Widget> buttons) = switch (ref.watch(
      detailSourcesProvider,
    )) {
      _ when ids.isEmpty => ([_line(DetailsSearchText.noBooks)], [cancel]),
      AsyncData(:final value) when value.isNotEmpty => (
        [
          _line(DetailsSearchText.what(ids.length)),
          _line(DetailsSearchText.sent(ids.length)),
          _line(DetailsSearchText.sentTo, heading: true),
          for (final source in value) _line(source.name),
        ],
        [
          cancel,
          _filled(
            detailsSearchStartKey,
            DetailsSearchText.start,
            () => _start(ids, value),
          ),
        ],
      ),
      AsyncLoading() => (
        const [Center(child: CircularProgressIndicator())],
        [cancel],
      ),
      _ => (
        [_line(DetailsSearchText.noSource)],
        [
          cancel,
          _filled(
            detailsSearchPluginsKey,
            DetailsSearchText.openPlugins,
            _openPlugins,
          ),
        ],
      ),
    };
    return (
      DetailsSearchText.action,
      [SliverList.list(children: lines)],
      buttons,
    );
  }

  (String, List<Widget>, List<Widget>) _result(DetailsSearchState s) {
    List<String> of(BookLookupOutcome o) => s.withOutcome(o);
    final filled = of(BookLookupOutcome.filled).length;
    final complete = of(BookLookupOutcome.nothingMissing).length;
    final failed = of(BookLookupOutcome.failed);
    final waiting = s.waiting;
    final stop = s.stop;
    final body = <Widget>[
      SliverList.list(
        children: [
          if (s.phase != DetailsSearchPhase.finished) ...[
            LinearProgressIndicator(
              value: s.books.isEmpty ? null : s.done.length / s.books.length,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              semanticsLabel: DetailsSearchText.runningTitle,
            ),
            const SizedBox(height: 8),
            _line(DetailsSearchText.progress(s.done.length, s.books.length)),
          ],
          if (waiting != null)
            _line(
              DetailsSearchText.waiting(
                s.nameOf(waiting.pluginId),
                TimeOfDay.fromDateTime(waiting.until).format(context),
              ),
              live: true,
            ),
          if (stop != null) _line(DetailsSearchText.stopped(stop), live: true),
          for (final id in s.signIn) ...[
            _line(DetailsSearchText.signIn(s.nameOf(id)), live: true),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: detailsSearchSignInKey(id),
                style: OutlinedButton.styleFrom(minimumSize: _target),
                onPressed: () => _openPlugin(id),
                child: Text(DetailsSearchText.openPlugin(s.nameOf(id))),
              ),
            ),
            const SizedBox(height: 8),
          ],
          for (final id in s.leftOut)
            _line(DetailsSearchText.leftOut(s.nameOf(id))),
          if (filled > 0) _line(DetailsSearchText.filled(filled)),
          if (complete > 0) _line(DetailsSearchText.nothingMissing(complete)),
        ],
      ),
      ..._books(
        of(BookLookupOutcome.needsChoice),
        DetailsSearchText.choose,
        note: DetailsSearchText.chooseLater,
        onTap: _choose,
      ),
      ..._books(
        of(BookLookupOutcome.nothingFound),
        DetailsSearchText.nothingFound,
      ),
      ..._books(failed, DetailsSearchText.failed),
    ];
    final done = _filled(detailsSearchDoneKey, DetailsSearchText.done, () {
      unawaited(_search.close());
      _pop();
    });
    return switch (s.phase) {
      DetailsSearchPhase.running => (
        DetailsSearchText.runningTitle,
        body,
        [
          _quiet(detailsSearchCloseKey, DetailsSearchText.hide, _pop),
          _filled(
            detailsSearchStopKey,
            DetailsSearchText.stop,
            () => unawaited(_search.stop()),
          ),
        ],
      ),
      DetailsSearchPhase.stopped => (
        DetailsSearchText.stoppedTitle,
        body,
        [
          _quiet(
            detailsSearchGoOnKey,
            DetailsSearchText.goOn,
            () => unawaited(_search.goOn()),
          ),
          done,
        ],
      ),
      _ => (
        DetailsSearchText.finishedTitle,
        body,
        [
          if (failed.isNotEmpty)
            _quiet(
              detailsSearchTryAgainKey,
              DetailsSearchText.tryAgain,
              () => unawaited(_search.tryFailedAgain()),
            ),
          done,
        ],
      ),
    };
  }

  List<Widget> _books(
    List<String> ids,
    String Function(int) heading, {
    String? note,
    void Function(String id)? onTap,
  }) => [
    if (ids.isNotEmpty) ...[
      SliverList.list(
        children: [
          _line(heading(ids.length), heading: true),
          if (note != null) _line(note),
        ],
      ),
      SliverList.builder(
        itemCount: ids.length,
        itemBuilder: (_, i) => _BookLine(
          key: detailsSearchBookKey(ids[i]),
          id: ids[i],
          onTap: onTap == null ? null : () => onTap(ids[i]),
        ),
      ),
    ],
  ];

  Future<void> _choose(String bookId) async {
    final search = _search;
    final applied = await showCandidateSheet(
      context,
      bookId: bookId,
      mode: CandidateSheetMode.review,
    );
    if (applied) await search.chosen(bookId);
  }
}

/// The title of a book of the search, for its row in the result.
final _titleProvider = FutureProvider.autoDispose.family<String, String>((
  ref,
  id,
) async {
  final library = await ref.watch(libraryRepositoryProvider.future);
  final item = await library.getItem(id);
  return item is LibraryBook ? item.title : 'No longer in your library';
});

class _BookLine extends ConsumerWidget {
  const _BookLine({super.key, required this.id, this.onTap});

  final String id;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    contentPadding: EdgeInsets.zero,
    minTileHeight: 48,
    title: Text(
      ref.watch(_titleProvider(id)).value ?? '',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: onTap == null ? null : const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}

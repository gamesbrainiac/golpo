/// The Link a text screen (add-companion-texts task 1.17; spec
/// "Link a text screen", "Unlinked texts on this device", "Offline
/// behaviour"): the search over the enabled texts plugins with the book's
/// title and author, a format filter, results grouped by plugin, the texts
/// already on this device, "Choose a file", and the states of no plugin and
/// no network.
///
/// Plugin text is shown as plain, bounded text. Choosing a result asks for
/// the replace confirmation when the book has a text, then starts ONE
/// download through the download manager (or links a stored text at once),
/// says what happened and returns to the book.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/features/companion_text/link/link_text_providers.dart';
import 'package:golpo/features/companion_text/link/link_text_row.dart';
import 'package:golpo/features/companion_text/link/link_text_strings.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_refresh.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show PluginAccountState;
import 'package:material_ui/material_ui.dart';

/// Keys for tests.
const linkTextBackKey = ValueKey('link-text-back');
const linkTextFieldKey = ValueKey('link-text-field');
const linkTextClearKey = ValueKey('link-text-clear');
const linkTextChooseFileKey = ValueKey('link-text-choose-file');
const linkTextFilterKey = ValueKey('link-text-filter');
const linkTextOpenPluginsKey = ValueKey('link-text-open-plugins');
const linkTextNoPluginKey = ValueKey('link-text-no-plugin');
const linkTextOfflineKey = ValueKey('link-text-offline');
const linkTextOnDeviceKey = ValueKey('link-text-on-device');
const linkTextMessageKey = ValueKey('link-text-message');

/// Key of a filter chip.
ValueKey<String> linkTextFilterChipKey(TextFormatFilter filter) =>
    ValueKey('link-text-filter:${filter.name}');

String _filterName(TextFormatFilter f) => f.format == null
    ? LinkTextStrings.filterAll
    : SearchStrings.formatName(f.format!);

class LinkTextScreen extends ConsumerStatefulWidget {
  const LinkTextScreen({required this.bookId, super.key});

  final String bookId;

  @override
  ConsumerState<LinkTextScreen> createState() => _LinkTextScreenState();
}

class _LinkTextScreenState extends ConsumerState<LinkTextScreen> {
  final _text = TextEditingController();
  final _fieldFocus = FocusNode(debugLabel: 'link-text-field');
  final _fileFocus = FocusNode(debugLabel: 'link-text-choose-file');
  var _filter = TextFormatFilter.all;
  var _started = false;
  var _busy = false;
  String? _message;
  int? _announcedGeneration;

  @override
  void initState() {
    super.initState();
    // The search starts once the book (for the prefill) and the plugin list
    // are both known.
    ref
      ..listenManual(
        linkTextBookProvider(widget.bookId),
        (_, _) => _maybeStart(),
        fireImmediately: true,
      )
      ..listenManual(installedPluginsProvider, (previous, next) {
        _maybeStart();
        _pluginsChanged(previous?.value, next.value);
      }, fireImmediately: true);
  }

  @override
  void dispose() {
    _text.dispose();
    _fieldFocus.dispose();
    _fileFocus.dispose();
    super.dispose();
  }

  static List<InstalledPluginView>? _enabledTexts(
    List<InstalledPluginView>? all,
  ) => all
      ?.where(
        (p) =>
            p.capabilities.contains(PluginCapability.texts) &&
            p.state.isEnabled &&
            p.suspension == null,
      )
      .toList();

  List<InstalledPluginView>? get _textPlugins =>
      _enabledTexts(ref.read(installedPluginsProvider).value);

  /// The search field is there only while an enabled plugin offers texts
  /// (and not before the plugin list is known, so it never flashes).
  bool get _fieldShown => _textPlugins?.isNotEmpty ?? false;

  /// A plugin was switched on or off while the screen is open. Switched off
  /// last: the field goes, and focus (with the keyboard) moves to "Choose a
  /// file". Switched on first: the search starts for what the field holds.
  void _pluginsChanged(
    List<InstalledPluginView>? before,
    List<InstalledPluginView>? after,
  ) {
    final had = _enabledTexts(before)?.isNotEmpty ?? false;
    final has = _enabledTexts(after)?.isNotEmpty ?? false;
    if (had && !has && _fieldFocus.hasFocus) _fileFocus.requestFocus();
    if (!had && has && _started && before != null) {
      ref.read(linkTextQueryControllerProvider).submit(_text.text);
    }
  }

  void _maybeStart() {
    if (_started) return;
    final book = ref.read(linkTextBookProvider(widget.bookId)).value;
    final plugins = _textPlugins;
    if (book == null || plugins == null) return;
    _started = true;
    final query = linkTextQuery(book.title, book.author);
    _text.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    if (plugins.isNotEmpty) {
      ref.read(linkTextQueryControllerProvider).submit(query);
    }
    if (mounted) setState(() {});
  }

  void _changed(String text) {
    ref.read(linkTextQueryControllerProvider).onChanged(text);
    setState(() {});
  }

  void _submit(String text) {
    ref.read(linkTextQueryControllerProvider).submit(text);
    setState(() {});
  }

  /// Asks every source again for the text of the field.
  void _refresh() =>
      ref.read(linkTextQueryControllerProvider).refresh(_text.text);

  void _back() => context.canPop()
      ? context.pop()
      : context.go(libraryBookLocation(widget.bookId));

  Future<void> _chooseFile() async {
    if (_busy) return;
    _busy = true;
    try {
      final result = await ref
          .read(linkTextPortProvider)
          .chooseFile(widget.bookId);
      if (!mounted) return;
      switch (result) {
        case CardActionResult.done:
          _announceFileOutcome();
          _back();
        case CardActionResult.cancelled:
          break;
        case CardActionResult.notAvailable:
          _fail(CompanionCardText.notAvailable);
        case CardActionResult.sourceGone:
          _fail(CompanionCardText.sourceGone);
        case CardActionResult.failed:
          _fail(CompanionCardText.actionFailed);
      }
    } finally {
      _busy = false;
    }
  }

  void _say(String message) {
    setState(() => _message = message);
    announceToScreenReader(context, message);
  }

  /// A failure: "Could not link: ..." on the screen and to a screen reader.
  void _fail(String reason) => _say(CompanionCardText.couldNotLink(reason));

  /// The card under this screen is covered, so it stays quiet: what the
  /// picked file ended in is said here, once.
  void _announceFileOutcome() {
    final state = ref.read(companionCardStateProvider(widget.bookId)).value;
    final book = ref.read(linkTextBookProvider(widget.bookId)).value;
    final text = switch (state) {
      CardLinked() => LinkTextStrings.linked(book?.title ?? ''),
      CardError(:final failure) => CompanionCardText.couldNotLink(
        failure.message,
      ),
      CardConverting() => CompanionCardText.converting,
      _ => null,
    };
    if (text != null) announceToScreenReader(context, text);
  }

  /// Asks the replace question when the book has a text; false when the user
  /// said no.
  Future<bool> _confirmReplace(String name, int size) async {
    final current = ref
        .read(linkTextDeviceProvider(widget.bookId))
        .value
        ?.current;
    if (current == null) return true;
    return ref
        .read(companionTextConfirmationsProvider)
        .replace(
          current,
          PickedTextFile(name: name, sizeBytes: size, path: ''),
        );
  }

  /// Runs [start] once: a second tap while it runs does nothing.
  Future<void> _once(
    String name,
    int size,
    Future<LinkTextResult> Function(bool replace) start,
  ) async {
    if (_busy) return;
    _busy = true;
    try {
      final replace =
          ref.read(linkTextDeviceProvider(widget.bookId)).value?.current !=
          null;
      if (!await _confirmReplace(name, size)) return;
      final result = await start(replace);
      if (!mounted) return;
      switch (result) {
        case LinkTextDone(:final message):
          announceToScreenReader(context, message);
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(message)));
          _back();
        case LinkTextFailed(:final message):
          _fail(message);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _chooseResult(TextResultRow row, LinkTextBook book) => _once(
    row.result.title,
    row.offer.sizeBytes ?? 0,
    (_) => ref
        .read(linkTextPortProvider)
        .download(
          TextDownloadChoice(
            pluginId: row.result.source.pluginId,
            itemId: row.result.itemId,
            format: row.offer.format,
            offeredSizeBytes: row.offer.sizeBytes,
            bookId: widget.bookId,
            bookTitle: book.title,
          ),
        ),
  );

  Future<void> _linkStored(CompanionTextLink text) => _once(
    text.title,
    text.size,
    (replace) => ref
        .read(linkTextPortProvider)
        .linkStored(text.id, widget.bookId, replace: replace),
  );

  /// Starts the plugin's sign-in (the launcher the plugin screens use); when
  /// it signed in, the section asks again.
  Future<void> _signIn(String sourceId, int generation) async {
    final state = ref.read(linkTextStateProvider);
    final pluginId = state.sections
        .firstWhere((s) => s.source.id == sourceId)
        .source
        .pluginId;
    final launcher = ref.read(pluginAccountLauncherProvider);
    if (launcher == null) return;
    final port = ref.read(pluginHostPortProvider);
    final before = await port.account(pluginId);
    await launcher.signIn(pluginId);
    final after = await port.account(pluginId);
    final signedIn =
        after.state == PluginAccountState.signedIn ||
        (after != before && after.state == PluginAccountState.unknown);
    if (!signedIn || !mounted) return;
    ref
        .read(linkTextCoordinatorProvider)
        .retry(sourceId, generation: generation);
  }

  void _openPlugins() => context.go('${AppRoutes.settings}/$pluginsRoutePath');

  @override
  Widget build(BuildContext context) {
    final book = ref.watch(linkTextBookProvider(widget.bookId));
    // Kept alive with the screen: a new controller would restart the query
    // generations the coordinator has already seen.
    ref.watch(linkTextQueryControllerProvider);
    final plugins = ref.watch(installedPluginsProvider).value;
    final state = ref.watch(linkTextStateProvider);
    final device =
        ref.watch(linkTextDeviceProvider(widget.bookId)).value ??
        const LinkTextDevice();
    final names = {
      for (final p in plugins ?? const <InstalledPluginView>[])
        p.pluginId: p.name,
    };
    final view = TextSearchView.of(
      state,
      filter: _filter,
      device: TextOnDeviceIndex.of([...device.unlinked, ?device.current]),
    );
    ref.listen(linkTextStateProvider, (previous, next) {
      if (next.offline && !(previous?.offline ?? false)) {
        announceToScreenReader(context, LinkTextStrings.offlineNote);
        return;
      }
      if (next.offline) return;
      // Sources asked again (a refresh, "Try again"): their answer is news.
      if (!next.isComplete) _announcedGeneration = null;
      if (next.isComplete &&
          next.sections.isNotEmpty &&
          _announcedGeneration != next.generation) {
        _announcedGeneration = next.generation;
        final shown = TextSearchView.of(next, filter: _filter);
        final count =
            shown.sections.fold<int>(0, (n, s) => n + s.rows.length) +
            shown.alreadyOnDevice.length;
        announceToScreenReader(context, LinkTextStrings.resultsFound(count));
      }
    });
    final loaded = book.value;
    final textPlugins = _textPlugins;
    final noPlugin = textPlugins != null && textPlugins.isEmpty;
    final entries = <Widget>[
      if (_fieldShown) _field(),
      _chooseFileButton(),
      _filterGroup(),
      if (_message != null) _messageBanner(_message!),
      if (state.offline) _offlineNote(),
      ..._onDevice(device, view, names),
      if (noPlugin) _noPlugin(),
      if (!noPlugin && loaded != null) ..._sections(state, view, loaded),
    ];
    final canRefresh = !noPlugin && canRefreshSearch(state);
    return SearchRefreshShortcuts(
      onRefresh: canRefresh ? _refresh : null,
      child: _screen(book, entries, canRefresh: canRefresh),
    );
  }

  Widget _screen(
    AsyncValue<LinkTextBook?> book,
    List<Widget> entries, {
    required bool canRefresh,
  }) {
    return PlaceholderScreen(
      title: LinkTextStrings.title,
      trailing: SearchRefreshButton(visible: canRefresh, onRefresh: _refresh),
      leading: IconButton(
        key: linkTextBackKey,
        tooltip: LinkTextStrings.back,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(Icons.arrow_back),
        onPressed: _back,
      ),
      children: [
        if (book.hasValue && book.value == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(LinkTextStrings.noBook),
          )
        else
          Expanded(
            child: SearchPullToRefresh(
              onRefresh: canRefresh ? _refresh : null,
              child: CoveredListView.builder(
                itemCount: entries.length,
                itemBuilder: (context, i) => entries[i],
              ),
            ),
          ),
      ],
    );
  }

  Widget _field() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: TextField(
        key: linkTextFieldKey,
        controller: _text,
        focusNode: _fieldFocus,
        textInputAction: TextInputAction.search,
        onChanged: _changed,
        onSubmitted: _submit,
        decoration: InputDecoration(
          labelText: LinkTextStrings.fieldLabel,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _text.text.isEmpty
              ? null
              : IconButton(
                  key: linkTextClearKey,
                  tooltip: LinkTextStrings.clear,
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _text.clear();
                    ref.read(linkTextQueryControllerProvider).submit('');
                    setState(() {});
                  },
                ),
          border: const OutlineInputBorder(),
        ),
      ),
    ),
  );

  Widget _chooseFileButton() => Align(
    alignment: Alignment.centerLeft,
    child: OutlinedButton.icon(
      key: linkTextChooseFileKey,
      focusNode: _fileFocus,
      style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
      onPressed: () => unawaited(_chooseFile()),
      icon: const Icon(Icons.folder_open),
      label: const Text(LinkTextStrings.chooseFile),
    ),
  );

  Widget _filterGroup() => Semantics(
    container: true,
    label: LinkTextStrings.filterLabel,
    value: LinkTextStrings.filterValue(_filterName(_filter)),
    child: Padding(
      key: linkTextFilterKey,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [for (final f in TextFormatFilter.values) _chip(f)],
      ),
    ),
  );

  Widget _chip(TextFormatFilter f) {
    final selected = _filter == f;
    final scheme = Theme.of(context).colorScheme;
    final name = _filterName(f);
    return Semantics(
      key: linkTextFilterChipKey(f),
      button: true,
      selected: selected,
      label: LinkTextStrings.filterSpoken(name, selected: selected),
      excludeSemantics: true,
      onTap: () => setState(() => _filter = f),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        child: ChoiceChip(
          selected: selected,
          showCheckmark: false,
          selectedColor: scheme.primary,
          labelStyle: selected
              ? Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: scheme.onPrimary)
              : null,
          label: Text(name),
          onSelected: (_) => setState(() => _filter = f),
        ),
      ),
    );
  }

  // The outcome is announced once through the screen reader (`_say`), not
  // through a live region.
  Widget _messageBanner(String text) => Semantics(
    container: true,
    child: Container(
      key: linkTextMessageKey,
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
      ),
    ),
  );

  Widget _offlineNote() {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Container(
        key: linkTextOfflineKey,
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off, color: scheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                LinkTextStrings.offlineNote,
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heading(String text) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );

  List<Widget> _onDevice(
    LinkTextDevice device,
    TextSearchView view,
    Map<String, String> names,
  ) {
    bool keeps(CompanionTextLink t) =>
        _filter.format == null || t.format == _filter.format;
    final unlinked = device.unlinked.where(keeps).toList();
    // A search result whose copy is the text this book already has.
    final linkedHere = [
      for (final r in view.alreadyOnDevice)
        if (r.onDevice?.isLinked ?? false) r,
    ];
    if (unlinked.isEmpty && linkedHere.isEmpty) return const [];
    return [
      KeyedSubtree(
        key: linkTextOnDeviceKey,
        child: _heading(LinkTextStrings.onDeviceHeading),
      ),
      for (final t in unlinked)
        LinkTextRow(
          inkKey: linkTextDeviceKey(t.id),
          title: t.title,
          author: t.authors,
          format: SearchStrings.formatName(t.format),
          sizeBytes: t.size,
          source: t.sourceKind == TextSourceKind.plugin
              ? (names[t.pluginId] ?? 'A plugin')
              : LinkTextStrings.addedFromDevice,
          disabledReason: t.size > CompanionTextLimits.maxFileBytes
              ? LinkTextStrings.tooLarge
              : null,
          onTap: () => unawaited(_linkStored(t)),
        ),
      for (final r in linkedHere)
        LinkTextRow(
          inkKey: linkTextResultKey(r.result.source.id, r.result.itemId),
          title: r.result.title,
          author: SearchStrings.people(r.result.authors),
          format: SearchStrings.formatName(r.offer.format),
          sizeBytes: r.offer.sizeBytes,
          source: r.result.source.displayName,
          disabledReason: LinkTextStrings.linkedHere,
          onTap: () {},
        ),
    ];
  }

  Widget _noPlugin() => Padding(
    key: linkTextNoPluginKey,
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            LinkTextStrings.noTextSource,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 8),
        const Text(LinkTextStrings.noTextSourceBody),
        const SizedBox(height: 8),
        FilledButton.tonal(
          key: linkTextOpenPluginsKey,
          style: FilledButton.styleFrom(minimumSize: const Size(44, 44)),
          onPressed: _openPlugins,
          child: const Text(LinkTextStrings.openPlugins),
        ),
      ],
    ),
  );

  List<Widget> _sections(
    SearchState state,
    TextSearchView view,
    LinkTextBook book,
  ) {
    final entries = <Widget>[];
    // One line stands for all sections while no plugin was asked.
    final oneLine = view.sections.every(
      (s) => s.state.status == SourceStatus.idle,
    );
    var waiting = false;
    void searchNow() => _submit(_text.text);
    for (final section in view.sections) {
      final source = section.source;
      final s = section.state;
      if (oneLine) {
        return [SearchWaitingNote(query: state.query, onSearchNow: searchNow)];
      }
      entries.add(
        SearchSectionHeader(
          source: source,
          state: s,
          count: s.status == SourceStatus.results ? section.rows.length : null,
        ),
      );
      switch (s.status) {
        case SourceStatus.idle:
          entries.add(
            waiting
                ? SearchSectionMessage(
                    SearchScreenText.waitingLine(state.query),
                  )
                : SearchWaitingNote(query: state.query, onSearchNow: searchNow),
          );
          waiting = true;
        case SourceStatus.searching:
          entries.add(const SearchSectionMessage(SearchScreenText.searching));
        case SourceStatus.empty:
          entries.add(const SearchSectionMessage(SearchScreenText.noMatches));
        case SourceStatus.results:
          if (section.rows.isEmpty) {
            entries.add(const SearchSectionMessage(SearchScreenText.noMatches));
          }
          for (final row in section.rows) {
            final size = row.offer.sizeBytes;
            entries.add(
              LinkTextRow(
                inkKey: linkTextResultKey(source.id, row.result.itemId),
                title: row.result.title,
                author: SearchStrings.people(row.result.authors),
                format: SearchStrings.formatName(row.offer.format),
                sizeBytes: size,
                source: source.displayName,
                offers: [
                  for (final o in row.result.formatOffers)
                    if (_filter.format == null || o.format == _filter.format)
                      [
                        SearchStrings.formatName(o.format),
                        if (o.sizeBytes != null)
                          formatStorageSize(o.sizeBytes!),
                      ].join(' '),
                ],
                language: SearchStrings.languageName(row.result.language),
                badge: LinkTextStrings.freeText,
                disabledReason:
                    size != null && size > CompanionTextLimits.maxFileBytes
                    ? LinkTextStrings.tooLarge
                    : null,
                onTap: () => unawaited(_chooseResult(row, book)),
              ),
            );
          }
          entries.addAll(
            searchSectionFooter(
              context,
              source,
              s,
              onLoadMore: (id) => ref
                  .read(linkTextCoordinatorProvider)
                  .loadMore(id, generation: state.generation),
            ),
          );
        case _:
          entries.add(
            s.status == SourceStatus.needsSignIn
                ? SearchSectionSignIn(
                    source: source,
                    onSignIn: (id) => unawaited(_signIn(id, state.generation)),
                  )
                : SearchSectionProblem(
                    source: source,
                    state: s,
                    onRetry: (id) => ref
                        .read(linkTextCoordinatorProvider)
                        .retry(id, generation: state.generation),
                  ),
          );
      }
    }
    return entries;
  }
}

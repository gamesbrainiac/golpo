/// Step definitions for the `unified-search` domain features. Every step throws
/// until the task named by its scenario's `@wip` tag (SRD-102 to SRD-109 and
/// SRD-115) implements it.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

const _worldKey = 'unified-search.query-world';
const _pastedKey = 'unified-search.pasted';
const _typedKey = 'unified-search.typed';

/// The query controller under test, its fake clock and what it emitted. The
/// fan-out engine is task 1.4, so "sources are queried" is observed as the
/// queries the controller emits.
final class _QueryWorld {
  _QueryWorld() {
    controller = QueryController(clock: clock, listener: events.add);
  }

  final FakeClock clock = FakeClock();
  final List<QueryEvent> events = [];
  final List<String> plugins = [];
  late final QueryController controller;

  List<QueryIssued> get issued => events.whereType<QueryIssued>().toList();

  void advance(int ms) => clock.advance(Duration(milliseconds: ms));
}

_QueryWorld _world(ScenarioContext ctx) =>
    (ctx[_worldKey] as _QueryWorld?) ?? (ctx[_worldKey] = _QueryWorld());

/// One item a fake plugin offers: the availability is the scenario's wording,
/// `owned`, `free`, `credits N` or `price`.
final class _Offer {
  const _Offer(this.title, this.author, this.availability);
  final String title;
  final String author;
  final String availability;
}

const _rowsKey = 'unified-search.rows';
const _offeredKey = 'unified-search.offered';

List<SearchResultVm> _rows(ScenarioContext ctx) =>
    (ctx[_rowsKey] as List<SearchResultVm>?) ?? const [];

List<String> _offeredTitles(ScenarioContext ctx) =>
    (ctx[_offeredKey] as List<String>?) ?? const [];

Object _availabilityJson(String wording) {
  if (wording == 'owned' || wording == 'free') return wording;
  if (wording == 'price') {
    return {
      'price': {'amount': 9.99, 'currency': 'USD'},
    };
  }
  final credits = RegExp(r'^credits (\d+)$').firstMatch(wording);
  if (credits != null) return {'credits': int.parse(credits.group(1)!)};
  throw ArgumentError('Unknown availability wording: $wording');
}

/// Runs the plugin's items through the host's real result validator (which
/// drops price availabilities) and builds the rows the screen would show.
void _offerItems(ScenarioContext ctx, String plugin, List<_Offer> offers) {
  final page = validateSearchResult({
    'items': [
      for (var i = 0; i < offers.length; i++)
        {
          'id': 'item-$i',
          'title': offers[i].title,
          'authors': [offers[i].author],
          'availability': _availabilityJson(offers[i].availability),
        },
    ],
  }, ContractContext(allowlist: DomainAllowlist.none));
  final accepted = page as ContractAccepted<PluginSearchPage>;
  final source = SearchSource.plugin(
    id: plugin.toLowerCase().replaceAll(' ', '-'),
    displayName: plugin,
  );
  ctx[_offeredKey] = [..._offeredTitles(ctx), for (final o in offers) o.title];
  ctx[_rowsKey] = [
    ..._rows(ctx),
    for (final item in accepted.value.items)
      SearchResultVm.fromPluginItem(source, item),
  ];
}

/// Registers the steps of `features/unified-search` tagged `@domain`.
void registerUnifiedSearchSteps(StepRegistry registry) {
  registry
    ..define(
      'a disabled search plugin {string}',
      (ctx, args) => _pending('a disabled search plugin {string}'),
    )
    ..define(
      'a fresh install with the search plugin {string} and the texts plugin {string}',
      (ctx, args) => _pending(
        'a fresh install with the search plugin {string} and the texts plugin {string}',
      ),
    )
    ..define(
      'all three calls start before any of them finishes',
      (ctx, args) =>
          _pending('all three calls start before any of them finishes'),
    )
    ..define(
      'an enabled plugin {string} that declares only the account capability',
      (ctx, args) => _pending(
        'an enabled plugin {string} that declares only the account capability',
      ),
    )
    ..define(
      'connectivity returns',
      (ctx, args) => _pending('connectivity returns'),
    )
    ..define(
      'each source is queried once for {string} {int} ms after the last keystroke',
      (ctx, args) {
        final w = _world(ctx);
        final text = args[0]! as String;
        final wait = args[1]! as int;
        w.advance(wait - 1);
        expect(w.issued, isEmpty, reason: 'not before $wait ms');
        w.advance(1);
        expect(w.issued.map((e) => e.text), [text]);
      },
    )
    ..define('every source is queried immediately', (ctx, args) {
      expect(_world(ctx).issued, hasLength(1));
    })
    ..define('every source receives the text {string}', (ctx, args) {
      expect(_world(ctx).issued.map((e) => e.text), [args[0]]);
    })
    ..define(
      'its footer shows {string} with the action {string}',
      (ctx, args) =>
          _pending('its footer shows {string} with the action {string}'),
    )
    ..define(
      'its section comes after the section of {string}',
      (ctx, args) =>
          _pending('its section comes after the section of {string}'),
    )
    ..define(
      'its section holds results with the badge {string}',
      (ctx, args) =>
          _pending('its section holds results with the badge {string}'),
    )
    ..define(
      'no plugin receives a search call',
      (ctx, args) => _pending('no plugin receives a search call'),
    )
    ..define('no price text appears in any row', (ctx, args) {
      final currency = RegExp(
        r'[\$€£¥]|\d\s?(usd|eur|gbp|dollars?|euros?|pounds?)|price',
        caseSensitive: false,
      );
      for (final r in _rows(ctx)) {
        final text = [
          r.title,
          ...r.authors,
          ...r.narrators,
          r.source.displayName,
          r.badge?.label ?? '',
          r.spokenLabel,
        ].join(' ');
        expect(text, isNot(matches(currency)));
      }
    })
    ..define(
      'no result of the query {string} is shown',
      (ctx, args) => _pending('no result of the query {string} is shown'),
    )
    ..define('no second query is issued when {int} ms have passed', (
      ctx,
      args,
    ) {
      final w = _world(ctx)..advance(args[0]! as int);
      expect(w.issued, hasLength(1));
    })
    ..define('no source is queried', (ctx, args) {
      expect(_world(ctx).issued, isEmpty);
    })
    ..define(
      'only library results are shown',
      (ctx, args) => _pending('only library results are shown'),
    )
    ..define(
      'only the plugin {string} is queried again',
      (ctx, args) => _pending('only the plugin {string} is queried again'),
    )
    ..define(
      'plugin results with the availabilities {string}, {string}, {string} and {string}',
      (ctx, args) => _offerItems(ctx, 'Mock Store', [
        for (final a in args) _Offer('Dracula', 'Bram Stoker', a! as String),
      ]),
    )
    ..define(
      'tapping the row of {string} opens the library book {string}',
      (ctx, args) => _pending(
        'tapping the row of {string} opens the library book {string}',
      ),
    )
    ..define(
      'tapping the row of {string} opens the plugin detail of {string}',
      (ctx, args) => _pending(
        'tapping the row of {string} opens the plugin detail of {string}',
      ),
    )
    ..define(
      'the app restarts for search',
      (ctx, args) => _pending('the app restarts for search'),
    )
    ..define(
      'the badge of {string} in {string} reads {string}',
      (ctx, args) =>
          _pending('the badge of {string} in {string} reads {string}'),
    )
    ..define(
      'the badges read {string}, {string}, {string} and {string}',
      (ctx, args) => expect(
        [for (final r in _rows(ctx)) r.badge?.label],
        [for (final a in args) a! as String],
      ),
    )
    ..define('the enabled search plugin {string}', (ctx, args) {
      _world(ctx).plugins.add(args[0]! as String);
    })
    ..define(
      'the enabled search plugin {string} that answers after {int} ms',
      (ctx, args) => _pending(
        'the enabled search plugin {string} that answers after {int} ms',
      ),
    )
    ..define(
      'the enabled search plugin {string} that answers after {int} seconds',
      (ctx, args) => _pending(
        'the enabled search plugin {string} that answers after {int} seconds',
      ),
    )
    ..define(
      'the enabled search plugin {string} that is rate limited for {int} seconds',
      (ctx, args) => _pending(
        'the enabled search plugin {string} that is rate limited for {int} seconds',
      ),
    )
    ..define(
      'the enabled search plugin {string} that never answers',
      (ctx, args) =>
          _pending('the enabled search plugin {string} that never answers'),
    )
    ..define(
      'the enabled search plugin {string} that rejects with {string}',
      (ctx, args) => _pending(
        'the enabled search plugin {string} that rejects with {string}',
      ),
    )
    ..define(
      'the enabled search plugin {string} that rejects with {string} and the reason {string}',
      (ctx, args) => _pending(
        'the enabled search plugin {string} that rejects with {string} and the reason {string}',
      ),
    )
    ..define(
      'the enabled search plugin {string} that returns two items with the id {string}',
      (ctx, args) => _pending(
        'the enabled search plugin {string} that returns two items with the id {string}',
      ),
    )
    ..define(
      'the enabled search plugin {string} that returns {int} items in one page',
      (ctx, args) => _pending(
        'the enabled search plugin {string} that returns {int} items in one page',
      ),
    )
    ..define(
      'the enabled search plugin {string} whose every item fails validation',
      (ctx, args) => _pending(
        'the enabled search plugin {string} whose every item fails validation',
      ),
    )
    ..define(
      'the enabled search plugin {string} whose page {int} rejects with {string}',
      (ctx, args) => _pending(
        'the enabled search plugin {string} whose page {int} rejects with {string}',
      ),
    )
    ..define(
      'the enabled search plugin {string} with {int} pages of {int} items',
      (ctx, args) => _pending(
        'the enabled search plugin {string} with {int} pages of {int} items',
      ),
    )
    ..define(
      'the enabled search plugins {string} and {string}',
      (ctx, args) =>
          _pending('the enabled search plugins {string} and {string}'),
    )
    ..define(
      'the enabled texts plugin {string}',
      (ctx, args) => _pending('the enabled texts plugin {string}'),
    )
    ..define('the item {string} is dropped', (ctx, args) {
      final title = args[0]! as String;
      expect(_offeredTitles(ctx), contains(title));
      expect(_rows(ctx).map((r) => r.title), isNot(contains(title)));
    })
    ..define(
      'the library and the plugins {string} and {string} each receive {string} once',
      (ctx, args) => _pending(
        'the library and the plugins {string} and {string} each receive {string} once',
      ),
    )
    ..define(
      'the library answers after {int} ms',
      (ctx, args) => _pending('the library answers after {int} ms'),
    )
    ..define(
      'the library contains the book {string}',
      (ctx, args) => _pending('the library contains the book {string}'),
    )
    ..define(
      'the library contains the book {string} by {string} with no recorded source',
      (ctx, args) => _pending(
        'the library contains the book {string} by {string} with no recorded source',
      ),
    )
    ..define(
      'the library contains the book {string} recorded with the source plugin {string} and item id {string}',
      (ctx, args) => ctx['book-acquisition.library'] = {
        ...((ctx['book-acquisition.library'] as Set<String>?) ?? const {}),
        '${args[1]}|${args[0]}',
      },
    )
    ..define(
      'the library section holds results',
      (ctx, args) => _pending('the library section holds results'),
    )
    ..define(
      'the new items append after the {int} existing items',
      (ctx, args) =>
          _pending('the new items append after the {int} existing items'),
    )
    ..define(
      'the offline banner reads {string}',
      (ctx, args) => _pending('the offline banner reads {string}'),
    )
    ..define(
      'the pending call of {string} for {string} is cancelled',
      (ctx, args) =>
          _pending('the pending call of {string} for {string} is cancelled'),
    )
    ..define(
      'the pending host operations of {string} are aborted',
      (ctx, args) =>
          _pending('the pending host operations of {string} are aborted'),
    )
    ..define(
      'the pending page call of {string} is cancelled',
      (ctx, args) => _pending('the pending page call of {string} is cancelled'),
    )
    ..define(
      'the plugin {string} is called with the query {string} and a null page token',
      (ctx, args) => _pending(
        'the plugin {string} is called with the query {string} and a null page token',
      ),
    )
    ..define(
      'the plugin {string} is called with the query {string} and the page token {string}',
      (ctx, args) => _pending(
        'the plugin {string} is called with the query {string} and the page token {string}',
      ),
    )
    ..define(
      'the plugin {string} is excluded from the next search',
      (ctx, args) =>
          _pending('the plugin {string} is excluded from the next search'),
    )
    ..define(
      'the plugin {string} is queried for {string} without user action',
      (ctx, args) => _pending(
        'the plugin {string} is queried for {string} without user action',
      ),
    )
    ..define(
      'the plugin {string} receives no search call',
      (ctx, args) => _pending('the plugin {string} receives no search call'),
    )
    ..define(
      'the plugin {string} receives no second search call within {int} seconds',
      (ctx, args) => _pending(
        'the plugin {string} receives no second search call within {int} seconds',
      ),
    )
    ..define(
      'the plugin {string} receives the query {string}',
      (ctx, args) =>
          _pending('the plugin {string} receives the query {string}'),
    )
    ..define(
      'the plugin {string} returns the item {string} by {string} with the availability {string}',
      (ctx, args) => _offerItems(ctx, args[0]! as String, [
        _Offer(args[1]! as String, args[2]! as String, args[3]! as String),
      ]),
    )
    ..define(
      'the plugin {string} returns the item {string} titled {string} by {string}',
      (ctx, args) => _pending(
        'the plugin {string} returns the item {string} titled {string} by {string}',
      ),
    )
    ..define(
      'the plugin {string} returns the item {string} with a price availability',
      (ctx, args) => _offerItems(ctx, args[0]! as String, [
        _Offer(args[1]! as String, 'Bram Stoker', 'price'),
      ]),
    )
    ..define(
      'the plugins {string} and {string} receive no search call',
      (ctx, args) =>
          _pending('the plugins {string} and {string} receive no search call'),
    )
    ..define(
      'the recent searches are empty',
      (ctx, args) => _pending('the recent searches are empty'),
    )
    ..define('the recent searches list is offered', (ctx, args) {
      // Below the floor the controller issues nothing, which is what makes the
      // screen show its recent searches.
      final w = _world(ctx);
      expect(isQueryable(normalizeQuery(ctx[_typedKey]! as String)), isFalse);
      expect(w.issued, isEmpty);
    })
    ..define(
      'the recent searches read, most recent first, {string}, {string} and {string}',
      (ctx, args) => _pending(
        'the recent searches read, most recent first, {string}, {string} and {string}',
      ),
    )
    ..define(
      'the recent searches were recorded in this order: {string}, {string} and {string}',
      (ctx, args) => _pending(
        'the recent searches were recorded in this order: {string}, {string} and {string}',
      ),
    )
    ..define(
      'the retry action of {string} is disabled',
      (ctx, args) => _pending('the retry action of {string} is disabled'),
    )
    ..define(
      'the row of {string} is marked {string}',
      (ctx, args) => _pending('the row of {string} is marked {string}'),
    )
    ..define(
      'the row of {string} remains in the section of {string}',
      (ctx, args) =>
          _pending('the row of {string} remains in the section of {string}'),
    )
    ..define(
      'the search state has no section and no filter chip for {string} or {string}',
      (ctx, args) => _pending(
        'the search state has no section and no filter chip for {string} or {string}',
      ),
    )
    ..define(
      'the search state has no section for {string}',
      (ctx, args) => _pending('the search state has no section for {string}'),
    )
    ..define(
      'the search state holds only results for {string}',
      (ctx, args) =>
          _pending('the search state holds only results for {string}'),
    )
    ..define(
      'the section of {string} has no {string} action',
      (ctx, args) => _pending('the section of {string} has no {string} action'),
    )
    ..define(
      'the section of {string} holds results',
      (ctx, args) => _pending('the section of {string} holds results'),
    )
    ..define(
      'the section of {string} holds {int} items',
      (ctx, args) => _pending('the section of {string} holds {int} items'),
    )
    ..define(
      'the section of {string} is an error naming {string} with the action {string}',
      (ctx, args) => _pending(
        'the section of {string} is an error naming {string} with the action {string}',
      ),
    )
    ..define(
      'the section of {string} is loading',
      (ctx, args) => _pending('the section of {string} is loading'),
    )
    ..define(
      'the section of {string} shows only the first item with the id {string}',
      (ctx, args) => _pending(
        'the section of {string} shows only the first item with the id {string}',
      ),
    )
    ..define(
      'the section of {string} shows {string}',
      (ctx, args) => _pending('the section of {string} shows {string}'),
    )
    ..define(
      'the section of {string} shows {string} with the action {string}',
      (ctx, args) => _pending(
        'the section of {string} shows {string} with the action {string}',
      ),
    )
    ..define(
      'the section of {string} still holds {int} items',
      (ctx, args) =>
          _pending('the section of {string} still holds {int} items'),
    )
    ..define(
      'the sections are ordered {string} then {string}',
      (ctx, args) =>
          _pending('the sections are ordered {string} then {string}'),
    )
    ..define('the sources receive only the first {int} characters', (
      ctx,
      args,
    ) {
      final w = _world(ctx);
      final limit = args[0]! as int;
      expect(w.issued.map((e) => e.text), [
        (ctx[_pastedKey]! as String).substring(0, limit),
      ]);
    })
    ..define(
      'the spoken label of the row of {string} includes {string}',
      (ctx, args) =>
          _pending('the spoken label of the row of {string} includes {string}'),
    )
    ..define('the spoken label of {string} is {string}', (ctx, args) {
      final row = _rows(ctx).singleWhere((r) => r.title == args[0]);
      expect(row.spokenLabel, args[1]);
    })
    ..define(
      'the truncation is logged to the log of {string}',
      (ctx, args) =>
          _pending('the truncation is logged to the log of {string}'),
    )
    ..define(
      'the user changes the query to {string} before the page arrives',
      (ctx, args) => _pending(
        'the user changes the query to {string} before the page arrives',
      ),
    )
    ..define(
      'the user changes the query to {string} before {string} answers',
      (ctx, args) => _pending(
        'the user changes the query to {string} before {string} answers',
      ),
    )
    ..define(
      'the user clears all recent searches and confirms',
      (ctx, args) =>
          _pending('the user clears all recent searches and confirms'),
    )
    ..define('the user pastes {int} characters into the query field', (
      ctx,
      args,
    ) {
      final pasted = List.generate(
        args[0]! as int,
        (i) => 'abcdefghij'[i % 10],
      ).join();
      ctx[_pastedKey] = pasted;
      _world(ctx)
        ..controller.onChanged(pasted)
        ..advance(300);
    })
    ..define(
      'the user searched {string}',
      (ctx, args) => _pending('the user searched {string}'),
    )
    ..define(
      'the user searches {string}',
      (ctx, args) => _pending('the user searches {string}'),
    )
    ..define(
      'the user submits the query {string}',
      (ctx, args) => _pending('the user submits the query {string}'),
    )
    ..define(
      'the user taps {string} in the section of {string}',
      (ctx, args) =>
          _pending('the user taps {string} in the section of {string}'),
    )
    ..define(
      'the user turns off {string}',
      (ctx, args) => _pending('the user turns off {string}'),
    )
    ..define('the user types the query {string}', (ctx, args) {
      ctx[_typedKey] = args[0]! as String;
      _world(ctx)
        ..controller.onChanged(args[0]! as String)
        ..advance(300);
    })
    ..define(
      'the user types {string} and presses the search action after {int} ms',
      (ctx, args) {
        final text = args[0]! as String;
        _world(ctx)
          ..controller.onChanged(text)
          ..advance(args[1]! as int)
          ..controller.submit(text);
      },
    )
    ..define(
      'the user types {string} one character at a time with {int} ms between keystrokes',
      (ctx, args) {
        final text = args[0]! as String;
        final gap = args[1]! as int;
        final w = _world(ctx);
        final chars = text.runes.map(String.fromCharCode).toList();
        for (var i = 1; i <= chars.length; i++) {
          w.controller.onChanged(chars.take(i).join());
          if (i < chars.length) w.advance(gap);
        }
      },
    )
    ..define('{int} ms pass on the search clock', (ctx, args) {
      _world(ctx).advance(args[0]! as int);
    })
    ..define(
      '{int} seconds pass on the search clock',
      (ctx, args) => _pending('{int} seconds pass on the search clock'),
    )
    ..define(
      '{string} appears once in the recent searches',
      (ctx, args) => _pending('{string} appears once in the recent searches'),
    )
    ..define(
      '{string} for {string} is off',
      (ctx, args) => _pending('{string} for {string} is off'),
    )
    ..define(
      '{string} is switched off for {string}',
      (ctx, args) => _pending('{string} is switched off for {string}'),
    );
}

/// Fake search sources for the coordinator tests and the unified-search steps.
///
/// A [FakeSearcher] answers on an injected fake clock, records every call and
/// what happened to it, and can be built from the declarative fixtures in
/// `test/fixtures/fake_plugins/` (see that README).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';

import '../bdd/runner.dart' show findRepoRoot;

/// How a fake source behaves when searched.
enum FakeBehaviour {
  /// Answers with results after the latency, even when cancelled (a plugin
  /// that ignores the cancellation), so stale answers really arrive.
  results,

  /// Rejects with the configured failure after the latency.
  reject,

  /// Never answers; the call stays pending until cancelled, then fails.
  never,

  /// Throws synchronously from `search`.
  throwSync,
}

/// A monotonically increasing counter shared by fakes, to order events.
final class FakeSequence {
  int _next = 0;

  /// The next number.
  int next() => _next++;
}

/// One call a fake received.
final class FakeCall {
  FakeCall(this.query, this.cancel, this.startSeq, {this.page});

  final String query;

  /// The page token the call carried; null for a first page.
  final String? page;
  final CancelToken cancel;
  final int startSeq;

  /// Sequence number when the call answered or failed (null while pending).
  int? finishSeq;

  /// Whether the call produced an answer (results or rejection).
  bool get finished => finishSeq != null;

  /// Whether the token was cancelled while the call was still pending.
  bool cancelledWhilePending = false;

  /// Whether the fake's simulated pending host operations were aborted (as a
  /// sandbox does when the gateway maps the token's cancellation).
  bool hostOperationsAborted = false;
}

/// The query whose call produced a result row.
final Expando<String> queryOfResult = Expando('query');

/// A scripted [SourceSearcher] driven by a fake clock.
class FakeSearcher implements SourceSearcher {
  FakeSearcher(
    this.source, {
    required this.clock,
    FakeSequence? sequence,
    this.latency = Duration.zero,
    this.behaviour = FakeBehaviour.results,
    this.failure = const SearchSourceFailure(SourceStatus.failed),
    List<SearchResultVm> Function(FakeSearcher, String)? items,
  }) : sequence = sequence ?? FakeSequence(),
       _items = items ?? _defaultItems;

  /// Builds a fake from a fixture's JSON; [name] overrides the display name
  /// (and then the id, so two fakes from one fixture stay distinct).
  factory FakeSearcher.fromFixture(
    Map<String, Object?> json, {
    required Clock clock,
    FakeSequence? sequence,
    String? name,
    Duration? latency,
    FakeBehaviour? behaviour,
    SearchSourceFailure? failure,
  }) {
    final fixtureName = json['name']! as String;
    final displayName = name ?? fixtureName;
    final id = displayName == fixtureName
        ? json['id']! as String
        : 'test.fake.${displayName.toLowerCase().replaceAll(' ', '-')}';
    final capabilities = (json['capabilities']! as List).cast<String>();
    final source =
        capabilities.contains('search') || !capabilities.contains('texts')
        ? SearchSource.plugin(id: id, displayName: displayName)
        : SearchSource.text(id: id, displayName: displayName);
    final fake =
        ((json['fake'] as Map?)?['search'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    final outcome = fake['outcome'] as String? ?? 'results';
    final pages = (fake['pages'] as List?) ?? const [];
    final firstItems = pages.isEmpty
        ? const <Map<String, Object?>>[]
        : [
            for (final i
                in ((pages.first as Map)['items'] as List? ?? const []))
              (i as Map).cast<String, Object?>(),
          ];
    return FakeSearcher(
      source,
      clock: clock,
      sequence: sequence,
      latency:
          latency ?? Duration(milliseconds: fake['latencyMs'] as int? ?? 0),
      behaviour:
          behaviour ??
          switch (outcome) {
            'reject' => FakeBehaviour.reject,
            'never' => FakeBehaviour.never,
            _ => FakeBehaviour.results,
          },
      failure: failure ?? failureForError(fake['error'] as Map?),
      items: (self, query) => [
        for (final i in firstItems)
          SearchResultVm(
            source: self.source,
            itemId: i['id']! as String,
            title: i['title']! as String,
            authors: List.unmodifiable(
              (i['authors'] as List? ?? const []).cast<String>(),
            ),
          ),
      ],
    );
  }

  @override
  final SearchSource source;
  final Clock clock;
  final FakeSequence sequence;
  Duration latency;
  FakeBehaviour behaviour;
  SearchSourceFailure failure;
  final List<SearchResultVm> Function(FakeSearcher, String) _items;

  /// Every call, oldest first.
  final List<FakeCall> calls = [];

  /// The calls for [query].
  List<FakeCall> callsFor(String query) =>
      calls.where((c) => c.query == query).toList();

  static List<SearchResultVm> _defaultItems(FakeSearcher self, String query) =>
      [
        SearchResultVm(
          source: self.source,
          itemId: '${self.source.id}-1',
          title: 'Dracula',
        ),
      ];

  @override
  Future<SourceResults> search(String query, CancelToken cancel) {
    final call = FakeCall(query, cancel, sequence.next());
    calls.add(call);
    cancel.onCancel(() {
      if (call.finished) return;
      call
        ..cancelledWhilePending = true
        ..hostOperationsAborted = true;
    });
    final completer = Completer<SourceResults>();
    switch (behaviour) {
      case FakeBehaviour.throwSync:
        call.finishSeq = sequence.next();
        throw StateError('fake source ${source.id} threw');
      case FakeBehaviour.never:
        cancel.onCancel(() {
          if (!completer.isCompleted) {
            completer.completeError(StateError('cancelled'));
          }
        });
      case FakeBehaviour.results:
        clock.schedule(latency, () {
          call.finishSeq = sequence.next();
          final rows = _items(this, query);
          for (final r in rows) {
            queryOfResult[r] = query;
          }
          completer.complete(SourceResults(rows));
        });
      case FakeBehaviour.reject:
        final error = failure;
        clock.schedule(latency, () {
          call.finishSeq = sequence.next();
          completer.completeError(error);
        });
    }
    return completer.future;
  }
}

/// A fake plugin whose answers go through the real [PluginSearchSource] over
/// a scripted port, as the plugin host adapter does for a real plugin. [calls]
/// records what reached the port (what the "plugin" received), so a call the
/// source refused during a back-off is not counted.
final class PluginBackedSearcher extends FakeSearcher
    implements PagedSourceSearcher {
  PluginBackedSearcher(
    super.source, {
    required super.clock,
    required this._answer,
    PluginSearchLog? log,
    super.sequence,
    super.latency,
    this._answerPage,
  }) {
    _inner = PluginSearchSource(
      source: source,
      port: _Port(this),
      clock: clock,
      log: log,
    );
  }

  final PluginSearchAnswer Function(String query) _answer;

  /// Answers with the page token known (null for a first page); used instead
  /// of the plain answer when given.
  final PluginSearchAnswer Function(String query, String? page)? _answerPage;
  late final PluginSearchSource _inner;

  @override
  Future<SourceResults> search(String query, CancelToken cancel) =>
      _inner.search(query, cancel);

  /// Later pages (the real [PluginSearchSource] over the scripted port).
  @override
  Future<SourceResults> searchPage(
    String query,
    String page,
    CancelToken cancel,
  ) => _inner.searchPage(query, page, cancel);
}

final class _Port implements PagedPluginSearchPort {
  _Port(this.owner);
  final PluginBackedSearcher owner;

  @override
  Future<PluginSearchAnswer> search(
    String pluginId,
    String query,
    CancelToken cancel,
  ) => _call(query, null, cancel);

  @override
  Future<PluginSearchAnswer> searchPage(
    String pluginId,
    String query,
    String page,
    CancelToken cancel,
  ) => _call(query, page, cancel);

  Future<PluginSearchAnswer> _call(
    String query,
    String? page,
    CancelToken cancel,
  ) {
    final call = FakeCall(query, cancel, owner.sequence.next(), page: page);
    owner.calls.add(call);
    cancel.onCancel(() {
      if (!call.finished) {
        call
          ..cancelledWhilePending = true
          ..hostOperationsAborted = true;
      }
    });
    final done = Completer<PluginSearchAnswer>();
    owner.clock.schedule(owner.latency, () {
      call.finishSeq = owner.sequence.next();
      done.complete(
        owner._answerPage?.call(query, page) ?? owner._answer(query),
      );
    });
    return done.future;
  }
}

/// A fake texts plugin whose answers go through the real [TextSearchSource]
/// over a scripted [TextSearchPort], as the plugin host adapter does for a
/// real plugin. [calls] records what reached the port.
final class TextBackedSearcher extends FakeSearcher
    implements PagedSourceSearcher {
  TextBackedSearcher(
    super.source, {
    required super.clock,
    required this._answer,
    PluginSearchLog? log,
    super.sequence,
    super.latency,
  }) {
    _inner = TextSearchSource(
      source: source,
      port: _TextPort(this),
      clock: clock,
      log: log,
    );
  }

  final TextSearchAnswer Function(String query, String? page) _answer;
  late final TextSearchSource _inner;

  /// The plugin id each call reached the port with.
  final List<String> pluginIds = [];

  @override
  Future<SourceResults> search(String query, CancelToken cancel) =>
      _inner.search(query, cancel);

  @override
  Future<SourceResults> searchPage(
    String query,
    String page,
    CancelToken cancel,
  ) => _inner.searchPage(query, page, cancel);
}

final class _TextPort implements TextSearchPort {
  _TextPort(this.owner);
  final TextBackedSearcher owner;

  @override
  Future<TextSearchAnswer> searchTexts(
    String pluginId,
    String query,
    String? page,
    CancelToken cancel,
  ) {
    owner.pluginIds.add(pluginId);
    final call = FakeCall(query, cancel, owner.sequence.next(), page: page);
    owner.calls.add(call);
    cancel.onCancel(() {
      if (!call.finished) {
        call
          ..cancelledWhilePending = true
          ..hostOperationsAborted = true;
      }
    });
    final done = Completer<TextSearchAnswer>();
    owner.clock.schedule(owner.latency, () {
      call.finishSeq = owner.sequence.next();
      done.complete(owner._answer(query, page));
    });
    return done.future;
  }
}

/// A valid text item offered in [formats].
TextItem testTextItem(
  String id, {
  String? title,
  List<TextFormat> formats = const [TextFormat.epub],
}) => TextItem(
  id: id,
  title: title ?? 'Text $id',
  authors: const ['Author'],
  formats: [for (final f in formats) TextFormatOffer(format: f)],
);

/// A text page answer of [items].
TextSearchPageAnswer textPageOf(List<TextItem> items, {String? nextPage}) =>
    TextSearchPageAnswer(TextSearchPage(items: items, nextPage: nextPage));

/// The refusal a plugin's `error` object (the plugin API's codes) becomes at
/// the port; the real table is the plugin host's `searchStatusForGatewayError`.
PluginSearchRefusal refusalForError(Map<dynamic, dynamic>? error) {
  final failure = failureForError(error);
  return PluginSearchRefusal(
    failure.status,
    retryAfterSeconds: failure.retryAfterSeconds,
    reason: error?['reason'] as String?,
  );
}

/// The fake's mapping of a fixture `error` object (the plugin API's codes) to
/// a source failure. The real mapping belongs to the plugin source adapter.
SearchSourceFailure failureForError(Map<dynamic, dynamic>? error) {
  final code = error?['code'] as String?;
  return switch (code) {
    'auth-required' => const SearchSourceFailure(SourceStatus.needsSignIn),
    'rate-limited' => SearchSourceFailure(
      SourceStatus.rateLimited,
      retryAfterSeconds: error?['retryAfterSeconds'] as int?,
    ),
    'network' when error?['reason'] == 'offline' => const SearchSourceFailure(
      SourceStatus.offline,
    ),
    _ => const SearchSourceFailure(SourceStatus.failed),
  };
}

/// Every fake plugin fixture, keyed by its plugin name.
Map<String, Map<String, Object?>> loadFakePluginFixtures() {
  final dir = Directory(
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/fake_plugins',
  );
  final out = <String, Map<String, Object?>>{};
  for (final f in dir.listSync().whereType<File>()) {
    if (!f.path.endsWith('.json')) continue;
    final json = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    out[json['name']! as String] = json;
  }
  return out;
}

/// Advances [clock] by [by] in [step]s, letting futures and stream events
/// settle between steps, so an answer that falls due is delivered before a
/// later deadline fires.
Future<void> advanceGradually(
  FakeClock clock,
  Duration by, {
  Duration step = const Duration(milliseconds: 10),
}) async {
  var left = by;
  await settle();
  while (left > Duration.zero) {
    final d = left < step ? left : step;
    clock.advance(d);
    left -= d;
    await settle();
  }
}

/// Lets every pending microtask and stream event run.
Future<void> settle() => Future<void>.delayed(Duration.zero);

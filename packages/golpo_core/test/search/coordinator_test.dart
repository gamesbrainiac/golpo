import 'dart:async';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/search_fakes.dart';

void main() {
  late FakeClock clock;
  late FakeSequence seq;
  late List<SearchCandidate> candidates;
  late SearchCoordinator coordinator;
  late List<SearchState> emitted;
  late StreamSubscription<SearchState> sub;
  var generation = 0;

  setUp(() {
    clock = FakeClock();
    seq = FakeSequence();
    candidates = [];
    generation = 0;
    coordinator = SearchCoordinator(clock: clock, candidates: () => candidates);
    emitted = [];
    sub = coordinator.states.listen(emitted.add);
  });

  tearDown(() async {
    coordinator.dispose();
    await sub.cancel();
  });

  FakeSearcher fake(
    String name, {
    int ms = 0,
    FakeBehaviour behaviour = FakeBehaviour.results,
    SearchSourceFailure failure = const SearchSourceFailure(
      SourceStatus.failed,
    ),
    SearchSourceKind kind = SearchSourceKind.plugin,
  }) {
    final id = name.toLowerCase().replaceAll(' ', '-');
    final source = switch (kind) {
      SearchSourceKind.library => SearchSource.library,
      SearchSourceKind.plugin => SearchSource.plugin(id: id, displayName: name),
      SearchSourceKind.text => SearchSource.text(id: id, displayName: name),
    };
    return FakeSearcher(
      source,
      clock: clock,
      sequence: seq,
      latency: Duration(milliseconds: ms),
      behaviour: behaviour,
      failure: failure,
    );
  }

  FakeSearcher library({int ms = 0}) {
    final f = fake('library', ms: ms, kind: SearchSourceKind.library);
    candidates.add(SearchCandidate.library(f));
    return f;
  }

  FakeSearcher plugin(
    String name, {
    int ms = 0,
    FakeBehaviour behaviour = FakeBehaviour.results,
    SearchSourceFailure failure = const SearchSourceFailure(
      SourceStatus.failed,
    ),
    bool enabled = true,
    bool included = true,
    Set<PluginCapability> capabilities = const {PluginCapability.search},
  }) {
    final f = fake(
      name,
      ms: ms,
      behaviour: behaviour,
      failure: failure,
      kind: capabilities.contains(PluginCapability.search)
          ? SearchSourceKind.plugin
          : SearchSourceKind.text,
    );
    candidates.add(
      SearchCandidate.plugin(
        f,
        enabled: enabled,
        capabilities: capabilities,
        includedInSearch: included,
      ),
    );
    return f;
  }

  QueryIssued issue(String text) {
    final q = QueryIssued(text, ++generation, CancelToken());
    coordinator.search(q);
    return q;
  }

  Future<void> ms(int n) => advanceGradually(clock, Duration(milliseconds: n));

  List<String> order(SearchState s) => [
    for (final x in s.sections) x.source.id,
  ];

  SourceStatus? status(String id) => coordinator.state.stateOf(id)?.status;

  group('eligibility and fan-out', () {
    test(
      'queries the library and every eligible plugin once, concurrently',
      () async {
        final lib = library(ms: 40);
        final a = plugin('Fast Store', ms: 40);
        final b = plugin('Slow Store', ms: 2000);
        issue('dracula');
        for (final f in [lib, a, b]) {
          expect(f.calls.map((c) => c.query), ['dracula']);
        }
        expect([lib, a, b].every((f) => !f.calls.single.finished), isTrue);
        await ms(3000);
        final starts = [
          for (final f in [lib, a, b]) f.calls.single.startSeq,
        ];
        final finishes = [
          for (final f in [lib, a, b]) f.calls.single.finishSeq!,
        ];
        expect(starts.reduce(max), lessThan(finishes.reduce(min)));
      },
    );

    test('skips disabled, capability-less and excluded plugins', () async {
      library();
      final on = plugin('Fast Store');
      final off = plugin('Dormant Store', enabled: false);
      final ledger = plugin(
        'Ledger Store',
        capabilities: const {PluginCapability.account},
      );
      final excluded = plugin('Shy Store', included: false);
      issue('dracula');
      expect(on.calls, hasLength(1));
      for (final f in [off, ledger, excluded]) {
        expect(f.calls, isEmpty);
      }
      expect(order(coordinator.state), ['library', 'fast-store']);
    });

    test('a texts-only plugin is eligible', () {
      final t = plugin(
        'Project Gutenberg',
        capabilities: const {PluginCapability.texts},
      );
      issue('dracula');
      expect(t.calls, hasLength(1));
    });

    test('a duplicate source id keeps only the first candidate', () {
      final first = plugin('Fast Store');
      final second = plugin('Fast Store');
      issue('dracula');
      expect(first.calls, hasLength(1));
      expect(second.calls, isEmpty);
      expect(order(coordinator.state), ['fast-store']);
    });

    test('a throwing candidate list leaves the coordinator usable', () async {
      final c = SearchCoordinator(
        clock: clock,
        candidates: () => throw StateError('plugin list broke'),
      );
      addTearDown(c.dispose);
      c.search(QueryIssued('dracula', 1, CancelToken()));
      expect(c.state.generation, 1);
      expect(c.state.sections, isEmpty);
    });
  });

  group('section order', () {
    test(
      'library first, then plugins in list order, then text sources',
      () async {
        final t = plugin(
          'Project Gutenberg',
          ms: 10,
          capabilities: const {PluginCapability.texts},
        );
        plugin('Zed Store', ms: 20);
        plugin('Alpha Store', ms: 30);
        library(ms: 500);
        issue('dracula');
        await ms(1000);
        expect(t.calls, hasLength(1));
        const expected = [
          'library',
          'zed-store',
          'alpha-store',
          'project-gutenberg',
        ];
        expect(emitted, isNotEmpty);
        for (final s in emitted) {
          expect(order(s), expected, reason: 'arrival never reorders');
        }
      },
    );
  });

  group('incremental emission', () {
    test(
      'each arrival emits at once without waiting for slower sources',
      () async {
        library(ms: 40);
        plugin('Slow Store', ms: 2000);
        issue('dracula');
        await settle();
        expect(emitted.last.stateOf('library')!.status, SourceStatus.searching);
        expect(
          emitted.last.stateOf('slow-store')!.status,
          SourceStatus.searching,
        );
        await ms(40);
        expect(emitted.last.stateOf('library')!.status, SourceStatus.results);
        expect(
          emitted.last.stateOf('slow-store')!.status,
          SourceStatus.searching,
        );
        final countAfterLibrary = emitted.length;
        await ms(2000);
        expect(emitted.length, countAfterLibrary + 1);
        expect(
          emitted.last.stateOf('slow-store')!.status,
          SourceStatus.results,
        );
        expect(emitted.last.isComplete, isTrue);
      },
    );

    test('an empty answer is empty, not hidden', () async {
      final f = FakeSearcher(
        const SearchSource.plugin(id: 'none', displayName: 'None'),
        clock: clock,
        items: (_, _) => const [],
      );
      candidates.add(
        SearchCandidate.plugin(
          f,
          enabled: true,
          capabilities: const {PluginCapability.search},
        ),
      );
      issue('dracula');
      await ms(10);
      expect(status('none'), SourceStatus.empty);
    });

    test('states are immutable snapshots', () async {
      library(ms: 40);
      issue('dracula');
      await settle();
      final first = emitted.last;
      await ms(40);
      expect(first.stateOf('library')!.status, SourceStatus.searching);
      expect(
        () => first.sections.add(first.sections.first),
        throwsUnsupportedError,
      );
    });
  });

  group('deadline', () {
    test('a hanging source times out at 15 s, its call is cancelled, others unaffected', () async {
      final hanging = plugin('Hanging Store', behaviour: FakeBehaviour.never);
      plugin('Fast Store', ms: 40);
      issue('dracula');
      await ms(14990);
      expect(status('hanging-store'), SourceStatus.searching);
      expect(hanging.calls.single.cancel.isCancelled, isFalse);
      await ms(10);
      expect(status('hanging-store'), SourceStatus.timedOut);
      expect(hanging.calls.single.cancel.isCancelled, isTrue);
      expect(hanging.calls.single.hostOperationsAborted, isTrue);
      expect(status('fast-store'), SourceStatus.results);
    });

    test('a late answer after the deadline is discarded', () async {
      final slow = plugin('Slow Store', ms: 20000);
      issue('dracula');
      await ms(15000);
      expect(status('slow-store'), SourceStatus.timedOut);
      final count = emitted.length;
      await ms(6000);
      expect(slow.calls.single.finished, isTrue, reason: 'it did answer');
      expect(status('slow-store'), SourceStatus.timedOut);
      expect(emitted.length, count);
    });

    test(
      'the deadline is configurable and runs on the injected clock',
      () async {
        final c = SearchCoordinator(
          clock: clock,
          candidates: () => candidates,
          sourceDeadline: const Duration(seconds: 1),
        );
        addTearDown(c.dispose);
        plugin('Hanging Store', behaviour: FakeBehaviour.never);
        c.search(QueryIssued('dracula', 1, CancelToken()));
        await ms(1000);
        expect(c.state.stateOf('hanging-store')!.status, SourceStatus.timedOut);
      },
    );
  });

  group('stale discard and cancellation', () {
    test('an old answer arriving after the new query is dropped', () async {
      final slow = plugin('Slow Store', ms: 2000);
      issue('drac');
      await ms(300);
      issue('dracula');
      await ms(3000);
      expect(slow.callsFor('drac').single.finished, isTrue);
      for (final s in emitted.where((s) => s.generation == 2)) {
        for (final r in s.sections.expand((x) => x.state.results)) {
          expect(queryOfResult[r], 'dracula');
        }
      }
      expect(coordinator.state.query, 'dracula');
      expect(status('slow-store'), SourceStatus.results);
    });

    test(
      'an old answer arriving before the new results is dropped too',
      () async {
        // The new query's source is slower than the old one's remaining time.
        final s = plugin('Slow Store', ms: 2000);
        issue('drac');
        await ms(1500);
        s.latency = const Duration(seconds: 5);
        issue('dracula');
        await ms(1000); // the "drac" answer lands now
        expect(s.callsFor('drac').single.finished, isTrue);
        expect(status('slow-store'), SourceStatus.searching);
        expect(coordinator.state.generation, 2);
        await ms(5000);
        expect(status('slow-store'), SourceStatus.results);
        expect(
          queryOfResult[coordinator.state
              .stateOf('slow-store')!
              .results
              .single],
          'dracula',
        );
      },
    );

    test(
      'a new query cancels every running call of the old one exactly once',
      () async {
        final a = plugin('Slow Store', ms: 2000);
        final b = plugin('Hanging Store', behaviour: FakeBehaviour.never);
        final cancels = <String>[];
        issue('drac');
        for (final f in [a, b]) {
          f.calls.single.cancel.onCancel(() => cancels.add(f.source.id));
        }
        issue('dracula');
        issue('dracula!');
        coordinator.dispose();
        await settle();
        expect(cancels..sort(), ['hanging-store', 'slow-store']);
        expect(a.callsFor('drac').single.cancelledWhilePending, isTrue);
        expect(b.callsFor('drac').single.hostOperationsAborted, isTrue);
      },
    );

    test('a finished call is not cancelled by the next query', () async {
      final f = plugin('Fast Store', ms: 40);
      issue('drac');
      await ms(40);
      issue('dracula');
      expect(f.callsFor('drac').single.cancel.isCancelled, isFalse);
    });

    test('a clear cancels running calls and empties the sections', () async {
      final a = plugin('Slow Store', ms: 2000);
      issue('drac');
      coordinator.onQueryEvent(QueryCleared(++generation));
      await settle();
      expect(a.calls.single.cancel.isCancelled, isTrue);
      expect(coordinator.state.sections, isEmpty);
      expect(coordinator.state.generation, 2);
      await ms(3000);
      expect(coordinator.state.sections, isEmpty);
    });

    test('an older or repeated generation is ignored', () {
      final f = plugin('Fast Store');
      issue('dracula');
      coordinator.search(QueryIssued('old', 1, CancelToken()));
      coordinator.onQueryEvent(const QueryCleared(1));
      expect(f.calls, hasLength(1));
      expect(coordinator.state.query, 'dracula');
    });

    test('works as the QueryController listener end to end', () async {
      final slow = plugin('Slow Store', ms: 2000);
      final controller = QueryController(
        clock: clock,
        listener: coordinator.onQueryEvent,
      );
      addTearDown(controller.dispose);
      controller.submit('drac');
      await ms(100);
      controller.onChanged('dracula');
      await ms(300);
      expect(slow.callsFor('dracula'), isEmpty);
      await ms(1700);
      expect(slow.callsFor('drac').single.cancel.isCancelled, isTrue);
      expect(slow.callsFor('dracula'), hasLength(1));
      await ms(3000);
      expect(coordinator.state.query, 'dracula');
      expect(status('slow-store'), SourceStatus.results);
    });
  });

  group('retry', () {
    test(
      'only the retried source is queried again; others keep results',
      () async {
        library(ms: 10);
        final failing = plugin(
          'Failing Store',
          ms: 40,
          behaviour: FakeBehaviour.reject,
        );
        final fast = plugin('Fast Store', ms: 40);
        issue('dracula');
        await ms(100);
        expect(status('failing-store'), SourceStatus.failed);
        final fastBefore = coordinator.state.stateOf('fast-store');
        failing.behaviour = FakeBehaviour.results;
        expect(
          coordinator.retry('failing-store', generation: generation),
          isTrue,
        );
        expect(failing.calls, hasLength(2));
        expect(fast.calls, hasLength(1));
        expect(status('failing-store'), SourceStatus.searching);
        expect(coordinator.state.stateOf('fast-store'), fastBefore);
        expect(status('library'), SourceStatus.results);
        await ms(40);
        expect(status('failing-store'), SourceStatus.results);
      },
    );

    test('a retried source gets a fresh deadline', () async {
      final hanging = plugin('Hanging Store', behaviour: FakeBehaviour.never);
      issue('dracula');
      await ms(15000);
      expect(
        coordinator.retry('hanging-store', generation: generation),
        isTrue,
      );
      await ms(14990);
      expect(status('hanging-store'), SourceStatus.searching);
      await ms(10);
      expect(status('hanging-store'), SourceStatus.timedOut);
      expect(hanging.calls.map((c) => c.cancel.isCancelled), [true, true]);
    });

    test(
      'retry of a stale generation, an unknown or a running source is ignored',
      () async {
        final f = plugin('Slow Store', ms: 2000);
        issue('drac');
        issue('dracula');
        expect(coordinator.retry('slow-store', generation: 1), isFalse);
        expect(coordinator.retry('slow-store', generation: 2), isFalse);
        expect(coordinator.retry('nobody', generation: 2), isFalse);
        expect(f.calls, hasLength(2));
      },
    );
  });

  group('misbehaving sources', () {
    test('sync throw, error future and foreign errors map to failed or the named state', () async {
      plugin('Thrower', behaviour: FakeBehaviour.throwSync);
      plugin('Rejecter', ms: 10, behaviour: FakeBehaviour.reject);
      plugin(
        'Members',
        ms: 10,
        behaviour: FakeBehaviour.reject,
        failure: const SearchSourceFailure(SourceStatus.needsSignIn),
      );
      plugin(
        'Limited',
        ms: 10,
        behaviour: FakeBehaviour.reject,
        failure: const SearchSourceFailure(
          SourceStatus.rateLimited,
          retryAfterSeconds: 60,
        ),
      );
      plugin(
        'Offline',
        ms: 10,
        behaviour: FakeBehaviour.reject,
        failure: const SearchSourceFailure(SourceStatus.offline),
      );
      plugin('Fine', ms: 20);
      issue('dracula');
      await ms(50);
      expect(status('thrower'), SourceStatus.failed);
      expect(status('rejecter'), SourceStatus.failed);
      expect(status('members'), SourceStatus.needsSignIn);
      expect(
        coordinator.state.stateOf('limited'),
        const SourceState.rateLimited(retryAfterSeconds: 60),
      );
      expect(status('offline'), SourceStatus.offline);
      expect(status('fine'), SourceStatus.results);
    });

    test('a non-failure status in SearchSourceFailure is asserted', () {
      expect(
        () => SearchSourceFailure(SourceStatus.values.byName('results')),
        throwsA(isA<AssertionError>()),
      );
    });

    test(
      'a future that completes twice, or a then that throws, is contained',
      () async {
        final twice = _TwiceSearcher(
          const SearchSource.plugin(id: 'twice', displayName: 'Twice'),
        );
        final broken = _ThrowingThenSearcher(
          const SearchSource.plugin(id: 'broken', displayName: 'Broken'),
        );
        for (final s in [twice, broken]) {
          candidates.add(
            SearchCandidate.plugin(
              s,
              enabled: true,
              capabilities: const {PluginCapability.search},
            ),
          );
        }
        plugin('Fine', ms: 20);
        issue('dracula');
        await ms(30);
        expect(status('twice'), SourceStatus.results);
        expect(
          coordinator.state.stateOf('twice')!.results.single.itemId,
          'first',
        );
        expect(status('broken'), SourceStatus.failed);
        expect(status('fine'), SourceStatus.results);
      },
    );

    test('an answer after cancellation is dropped', () async {
      final f = plugin('Slow Store', ms: 2000);
      issue('drac');
      coordinator.onQueryEvent(QueryCleared(++generation));
      await ms(3000);
      expect(f.calls.single.finished, isTrue);
      expect(coordinator.state.sections, isEmpty);
    });
  });

  group('dispose', () {
    test(
      'cancels everything, closes the stream and emits nothing afterwards',
      () async {
        final a = plugin('Slow Store', ms: 2000);
        final b = plugin('Hanging Store', behaviour: FakeBehaviour.never);
        issue('dracula');
        await settle();
        var done = false;
        final count = emitted.length;
        final sub2 = coordinator.states.listen(
          (_) {},
          onDone: () => done = true,
        );
        addTearDown(sub2.cancel);
        coordinator.dispose();
        expect(a.calls.single.cancel.isCancelled, isTrue);
        expect(b.calls.single.cancel.isCancelled, isTrue);
        await ms(20000);
        expect(done, isTrue);
        expect(emitted.length, count);
        issue('again');
        expect(coordinator.retry('slow-store', generation: 1), isFalse);
        coordinator.dispose();
        await settle();
        expect(a.calls, hasLength(1));
        expect(emitted.length, count);
      },
    );
  });

  test('randomised interleaving keeps the invariants (seeded)', () async {
    final rng = Random(104);
    final fakes = [
      for (var i = 0; i < 5; i++)
        plugin(
          'Store $i',
          ms: rng.nextInt(3000),
          behaviour: FakeBehaviour.values[rng.nextInt(3)],
        ),
    ];
    library(ms: 40);
    for (var round = 0; round < 40; round++) {
      final action = rng.nextInt(4);
      if (action == 0) {
        issue('query $round');
      } else if (action == 1) {
        coordinator.onQueryEvent(QueryCleared(++generation));
      } else if (action == 2 && coordinator.state.sections.isNotEmpty) {
        final s = coordinator
            .state
            .sections[rng.nextInt(coordinator.state.sections.length)];
        coordinator.retry(s.source.id, generation: generation);
      } else {
        for (final f in fakes) {
          f.latency = Duration(milliseconds: rng.nextInt(20000));
          f.behaviour = FakeBehaviour.values[rng.nextInt(3)];
        }
      }
      await ms(rng.nextInt(4000));
    }
    await ms(20000);
    for (final s in emitted) {
      final ids = order(s);
      if (ids.isNotEmpty) expect(ids.first, 'library');
      for (final x in s.sections) {
        for (final r in x.state.results) {
          if (queryOfResult[r] != null) expect(queryOfResult[r], s.query);
        }
      }
    }
    expect(coordinator.state.isComplete, isTrue);
    for (final f in fakes) {
      for (final c in f.calls) {
        // Every call either answered or was told to stop.
        expect(c.finished || c.cancel.isCancelled, isTrue);
      }
    }
    final generations = emitted.map((s) => s.generation).toList();
    for (var i = 1; i < generations.length; i++) {
      expect(generations[i], greaterThanOrEqualTo(generations[i - 1]));
    }
  });
}

/// A misbehaving future that delivers its value twice.
final class _TwiceFuture implements Future<SourceResults> {
  _TwiceFuture(this.first, this.second);
  final SourceResults first;
  final SourceResults second;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(SourceResults value) onValue, {
    Function? onError,
  }) {
    scheduleMicrotask(() {
      onValue(first);
      onValue(second);
    });
    return Completer<R>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _TwiceSearcher implements SourceSearcher {
  _TwiceSearcher(this.source);
  @override
  final SearchSource source;

  @override
  Future<SourceResults> search(String query, CancelToken cancel) =>
      _TwiceFuture(
        SourceResults([
          SearchResultVm(source: source, itemId: 'first', title: 'A'),
        ]),
        SourceResults([
          SearchResultVm(source: source, itemId: 'second', title: 'B'),
        ]),
      );
}

final class _ThrowingThenFuture implements Future<SourceResults> {
  @override
  Future<R> then<R>(
    FutureOr<R> Function(SourceResults value) onValue, {
    Function? onError,
  }) => throw StateError('then broke');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _ThrowingThenSearcher implements SourceSearcher {
  _ThrowingThenSearcher(this.source);
  @override
  final SearchSource source;

  @override
  Future<SourceResults> search(String query, CancelToken cancel) =>
      _ThrowingThenFuture();
}

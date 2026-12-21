import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_core/search/testing.dart';
import 'package:test/test.dart';

import '../support/search_fakes.dart';

void main() {
  late FakeClock clock;
  late FakeSearchConnectivity net;
  late FakeSearcher lib;
  late FakeSearcher store;
  late SearchCoordinator coordinator;
  var generation = 0;

  QueryIssued issue(String text) =>
      QueryIssued(text, ++generation, CancelToken());

  setUp(() {
    generation = 0;
    clock = FakeClock();
    net = FakeSearchConnectivity();
    lib = FakeSearcher(SearchSource.library, clock: clock);
    store = FakeSearcher(
      const SearchSource.plugin(id: 'store', displayName: 'Store'),
      clock: clock,
    );
    coordinator = SearchCoordinator(
      clock: clock,
      connectivity: net,
      candidates: () => [
        SearchCandidate.library(lib),
        SearchCandidate.plugin(
          store,
          enabled: true,
          capabilities: const {PluginCapability.search},
        ),
      ],
    );
  });

  tearDown(() async {
    coordinator.dispose();
    await net.dispose();
  });

  SourceStatus? status(String id) => coordinator.state.stateOf(id)?.status;

  test('offline: only the library is queried, plugin is offline', () async {
    net.isOnline = false;
    coordinator.search(issue('dracula'));
    await advanceGradually(clock, const Duration(seconds: 1));
    expect(lib.calls, hasLength(1));
    expect(store.calls, isEmpty);
    expect(status('store'), SourceStatus.offline);
    expect(status(SearchSource.library.id), SourceStatus.results);
    expect(coordinator.state.offline, isTrue);
    expect(
      coordinator.state.banner,
      'You are offline. Showing your library only.',
    );
  });

  test('online: no banner, plugin queried', () async {
    coordinator.search(issue('dracula'));
    await advanceGradually(clock, const Duration(seconds: 1));
    expect(coordinator.state.offline, isFalse);
    expect(coordinator.state.banner, isNull);
    expect(store.calls, hasLength(1));
  });

  test('reconnect re-queries plugins only, without user action', () async {
    net.isOnline = false;
    coordinator.search(issue('dracula'));
    await advanceGradually(clock, const Duration(seconds: 1));
    net.isOnline = true;
    await advanceGradually(clock, const Duration(seconds: 1));
    expect(store.callsFor('dracula'), hasLength(1));
    expect(lib.calls, hasLength(1));
    expect(status('store'), SourceStatus.results);
    expect(coordinator.state.offline, isFalse);
  });

  test('losing connectivity mid-query changes nothing', () async {
    coordinator.search(issue('dracula'));
    net.isOnline = false;
    net.isOnline = true;
    await advanceGradually(clock, const Duration(seconds: 1));
    expect(store.calls, hasLength(1));
  });

  test('retry is refused while offline', () async {
    net.isOnline = false;
    coordinator.search(issue('dracula'));
    await advanceGradually(clock, const Duration(seconds: 1));
    expect(coordinator.retry('store', generation: generation), isFalse);
    expect(store.calls, isEmpty);
    net.isOnline = true;
    await advanceGradually(clock, const Duration(seconds: 1));
    expect(store.calls, hasLength(1));
  });

  test('a stale reconnect does not re-query a cleared search', () async {
    net.isOnline = false;
    coordinator.search(issue('dracula'));
    coordinator.clear(QueryCleared(++generation));
    net.isOnline = true;
    await advanceGradually(clock, const Duration(seconds: 1));
    expect(store.calls, isEmpty);
  });

  test('retry re-checks connectivity when no change event arrived', () async {
    final silent = _SilentConnectivity()..online = false;
    final c = SearchCoordinator(
      clock: clock,
      connectivity: silent,
      candidates: () => [
        SearchCandidate.library(lib),
        SearchCandidate.plugin(
          store,
          enabled: true,
          capabilities: const {PluginCapability.search},
        ),
      ],
    )..search(QueryIssued('dracula', 1, CancelToken()));
    expect(c.retry('store', generation: 1), isFalse);
    silent.online = true;
    expect(c.retry('store', generation: 1), isTrue);
    await advanceGradually(clock, const Duration(seconds: 1));
    expect(store.calls, hasLength(1));
    expect(c.state.offline, isFalse);
    c.dispose();
  });

  test('the offline section offers Try again', () {
    expect(sectionAction(const SourceState.offline()), 'Try again');
  });

  test('no connectivity source means online', () async {
    final plain = SearchCoordinator(
      clock: clock,
      candidates: () => [SearchCandidate.library(lib)],
    );
    plain.search(QueryIssued('x', 1, CancelToken()));
    expect(plain.state.offline, isFalse);
    plain.dispose();
  });
}

/// A connectivity source whose changes are never announced.
final class _SilentConnectivity implements SearchConnectivity {
  bool online = true;

  @override
  bool get isOnline => online;

  @override
  Stream<bool> get changes => const Stream.empty();
}

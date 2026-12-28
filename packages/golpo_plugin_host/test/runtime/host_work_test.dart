// Where the work of a plugin's host calls runs (task 2.20 of
// add-plugin-runtime): never for long on the isolate that draws the picture.
//
// Found on the tablet: a plugin hashing without pause made 96 % of the
// frames drop, because the hashes were computed on the UI isolate. The main
// isolate of these tests stands for the UI isolate.
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/runtime/host_work.dart';
import 'package:golpo_plugin_host/src/services/plugin_fetch_service.dart'
    show EncodedBody;
import 'package:golpo_plugin_host/src/services/plugin_storage_service.dart'
    show EncodedStorageValue;
import 'package:test/test.dart';

late Directory _dir;
var _n = 0;

/// Holds every request until the test answers it.
final class _Held implements HostDispatcher {
  final requests = <HostRequest>[];
  final answers = <Completer<Object?>>[];
  final _arrived = StreamController<void>.broadcast();

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    answers.add(Completer<Object?>());
    _arrived.add(null);
    return answers.last.future;
  }

  Future<void> waitFor(int count) async {
    while (requests.length < count) {
      await _arrived.stream.first;
    }
  }
}

/// Deadlines move only when the test says so.
final class _Clock implements WatchdogClock {
  Duration _now = Duration.zero;
  final _timers = <_FakeTimer>[];

  @override
  Duration get now => _now;

  @override
  Timer timer(Duration duration, void Function() callback) {
    final t = _FakeTimer(_now + duration, callback);
    _timers.add(t);
    return t;
  }

  void advance(Duration by) {
    _now += by;
    for (final t in [..._timers]) {
      if (t.isActive && t.due <= _now) {
        t.cancel();
        t.callback();
      }
    }
  }
}

final class _FakeTimer implements Timer {
  _FakeTimer(this.due, this.callback);

  final Duration due;
  final void Function() callback;

  @override
  bool isActive = true;

  @override
  int get tick => 0;

  @override
  void cancel() => isActive = false;
}

final class _BusySink implements PluginLogSink {
  _BusySink(this.each);

  final Duration each;
  final messages = <String>[];

  @override
  void add(PluginLogEntry entry) {
    messages.add(entry.message);
    _busy(each);
  }
}

/// Counts the garbage collections that stop this isolate: each one clears a
/// weak reference to an object nothing else holds.
final class _Collections {
  WeakReference<Object> _sentinel = WeakReference(Object());
  int _count = 0;
  Timer? _timer;

  void start() {
    _sentinel = WeakReference(Object());
    _timer = Timer.periodic(const Duration(milliseconds: 1), (_) => _look());
  }

  void _look() {
    if (_sentinel.target != null) return;
    _count++;
    _sentinel = WeakReference(Object());
  }

  int stop() {
    _timer!.cancel();
    _look();
    return _count;
  }
}

void _busy(Duration d) {
  final watch = Stopwatch()..start();
  while (watch.elapsed < d) {}
}

String _digest(List<int> bytes) =>
    base64.encode(const DartSha256().hashSync(bytes).bytes);

Future<PluginRuntime> _runtime(
  String source, {
  HostDispatcher? dispatcher,
  PluginLogSink? sink,
  WatchdogClock? clock,
}) async {
  final file = File('${_dir.path}/plugin-${_n++}.js')
    ..writeAsStringSync(source);
  final rt = PluginRuntime(
    PluginBundle(
      pluginId: 'org.example.work$_n',
      capabilities: const {PluginCapability.search},
      bundlePath: file.path,
      sha256: hexOf(const DartSha256().hashSync(file.readAsBytesSync()).bytes),
      networkDomains: const ['example.org'],
    ),
    hostDispatcher: dispatcher,
    logSink: sink,
    clock: clock,
    signInFlavour: SignInFlavour.open,
  );
  addTearDown(rt.dispose);
  await rt.load();
  return rt;
}

const _hashes = '''
async function search(mode, arg) {
  if (mode === 'one') return host.crypto.sha256(arg);
  if (mode === 'timed') {
    const big = 'h'.repeat(60000);
    let last = '';
    for (let i = 0; i < arg; i++) last = await host.crypto.sha256(big);
    return { last, end: Date.now() };
  }
  if (mode === 'text') {
    const big = 'h'.repeat(60000);
    let left = arg;
    const again = () => left-- > 0 ? host.crypto.sha256(big).then(again) : null;
    await Promise.all(Array.from({ length: 60 }, again));
    return null;
  }
  if (mode === 'bytes') {
    const chunk = { base64: 'aGFz'.repeat(16384) };
    for (let i = 0; i < arg; i++) await host.crypto.sha256(chunk);
    return null;
  }
  if (mode === 'many') {
    return Promise.all(arg.map((a) => host.crypto.sha256(a).catch((e) => e.reason)));
  }
  if (mode === 'sheet') host.fetch('https://example.org/');
  const big = 'h'.repeat(60000);
  if (mode === 'sheet-only') return host.fetch('https://example.org/');
  for (;;) await Promise.all(Array.from({ length: 60 }, () => host.crypto.sha256(big)));
}
function getDetails(id) { return { id }; }
''';

void main() {
  setUpAll(() => _dir = Directory.systemTemp.createTempSync('golpo-work-'));
  tearDownAll(() => _dir.deleteSync(recursive: true));
  tearDown(() => onOffUiWorkForTesting = null);

  group('host.crypto.sha256 is computed in the plugin worker', () {
    test('it finishes while the main isolate is blocked, and the main isolate '
        'never sees the request', () async {
      final held = _Held();
      final rt = await _runtime(_hashes, dispatcher: held);
      // A busy machine may need the longer blocks.
      for (var seconds = 1; ; seconds *= 3) {
        final call = rt.call('search', ['timed', 10]);
        await Future<void>.delayed(Duration.zero); // the call is on its way
        _busy(Duration(seconds: seconds));
        final unblocked = DateTime.now().millisecondsSinceEpoch;
        final r = (await call)! as Map<String, Object?>;
        expect(r['last'], _digest(utf8.encode('h' * 60000)));
        if ((r['end']! as num) < unblocked) break;
        expect(seconds, lessThan(9), reason: 'the hashes waited for main');
      }
      expect(held.requests, isEmpty);
    });

    // All isolates of the app share one heap: a collection stops the UI
    // isolate, whichever isolate made the garbage (task 2.22). Copying each
    // input into Dart strings and lists made 88 collections in 300 MB.
    for (final mode in ['text', 'bytes']) {
      test('hashing $mode leaves the shared heap alone', () async {
        final rt = await _runtime(_hashes);
        await rt.call('search', [mode, 100]); // compiled, buffer allocated
        final collections = _Collections()..start();
        await rt.call('search', [mode, 1000]);
        expect(collections.stop(), lessThanOrEqualTo(3));
      });
    }

    test('digests and refusals are the same as before', () async {
      final rt = await _runtime(_hashes);
      expect(
        await rt.call('search', [
          'many',
          [
            'abc',
            '',
            'é漢😀',
            {'base64': 'AAEC'},
            {'base64': 'AAEC='},
            {'base64': 'AAEC', 'more': 1},
            'x' * maxCryptoHashInputBytes,
            'x' * (maxCryptoHashInputBytes + 1),
            7,
          ],
        ]),
        [
          _digest(utf8.encode('abc')),
          _digest(const []),
          _digest(utf8.encode('é漢😀')),
          _digest(const [0, 1, 2]),
          'invalid-argument',
          'invalid-argument',
          _digest(utf8.encode('x' * maxCryptoHashInputBytes)),
          'invalid-argument',
          'invalid-argument',
        ],
      );
    });

    test('hashing without pause: a second plugin answers meanwhile, the '
        'deadline ends it, and the plugin works again', () async {
      final clock = _Clock();
      final rt = await _runtime(_hashes, clock: clock);
      final other = await _runtime(_hashes);
      final flood = rt
          .call('search', ['flood'])
          .then<Object?>((v) => v, onError: (Object e) => e);
      for (var i = 0; i < 20; i++) {
        expect(await other.call('search', ['one', '$i']), isA<String>());
      }
      expect(rt.state, PluginRuntimeState.busy);
      clock.advance(pluginCallDeadline);
      expect(
        await flood,
        isA<PluginFault>().having(
          (f) => f.reason,
          'reason',
          PluginFaultReason.timeout,
        ),
      );
      expect(await rt.run('getDetails', ['a']), {'id': 'a'});
    });

    test('dispose in the middle of the hashing frees the runtime', () async {
      final rt = await _runtime(_hashes);
      unawaited(
        rt.call('search', ['flood']).then((_) {}, onError: (Object _) {}),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await rt.dispose(), isTrue);
    });

    test('its time counts while a sheet waits for the user', () async {
      Future<(PluginRuntime, _Clock, Future<Object?>)> open(String mode) async {
        final clock = _Clock();
        final held = _Held();
        final rt = await _runtime(_hashes, dispatcher: held, clock: clock);
        final call = rt
            .call('search', [mode])
            .then<Object?>((v) => v, onError: (Object e) => e);
        await held.waitFor(1);
        held.requests.single.pauseForUser();
        // Let the worker's own messages arrive.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        clock.advance(pluginCallDeadline);
        return (rt, clock, call);
      }

      final (_, _, hashing) = await open('sheet');
      expect(
        await hashing,
        isA<PluginFault>().having(
          (f) => f.reason,
          'reason',
          PluginFaultReason.timeout,
        ),
      );
      final (waiting, _, _) = await open('sheet-only');
      expect(waiting.state, PluginRuntimeState.busy, reason: 'paused');
    });
  });

  group('large values are handled in another isolate', () {
    final names = <String>[];
    setUp(() {
      names.clear();
      onOffUiWorkForTesting = names.add;
    });

    test('arguments, in the order of the calls', () async {
      final held = _Held();
      final rt = await _runtime('''
        async function search() {
          const a = host.storage.set('big', 'x'.repeat(200000));
          const b = host.storage.set('small', 1);
          const c = host.fetch('https://example.org/',
              { method: 'POST', body: 'é'.repeat(50000) });
          const d = host.storage.get('big');
          return Promise.all([a, b, c, d]);
        }
        function getDetails(id) { return { id }; }
      ''', dispatcher: held);
      final call = rt.call('search');
      await held.waitFor(4);
      expect(
        [for (final r in held.requests) '${r.member} ${r.args.first}'],
        [
          'storage.set big',
          'storage.set small',
          'fetch https://example.org/',
          'storage.get big',
        ],
      );
      final stored = held.requests[0].args[1]! as EncodedStorageValue;
      expect(stored.json, '"${'x' * 200000}"');
      expect(stored.bytes, 200002);
      expect(held.requests[1].args[1], 1);
      final body = (held.requests[2].args[1]! as Map)['body']! as EncodedBody;
      expect(body.bytes, utf8.encode('é' * 50000));
      expect(names, hasLength(2));
      expect(names, everyElement(endsWith('(host work)')));
      for (final a in held.answers) {
        a.complete(null);
      }
      expect(await call, [null, null, null, null]);
    });

    test(
      'the result of a call, and an encoded result for the plugin',
      () async {
        final held = _Held();
        final rt = await _runtime('''
        async function search() {
          const v = await host.storage.get('k');
          return { size: v.a.length, copy: v };
        }
        function getDetails(id) { return { id }; }
      ''', dispatcher: held);
        final value = {
          'a': 'y' * 100000,
          'b': [1, null, true],
        };
        final call = rt.call('search');
        await held.waitFor(1);
        held.answers.single.complete(EncodedHostResult(value));
        expect(await call, {'size': 100000, 'copy': value});
        expect(names, hasLength(1));
      },
    );

    test(
      'one piece at a time per plugin; a cancelled one is skipped',
      () async {
        final cancelled = HostCallCancellation()..cancel();
        final first = runOffUi('p', _identity(1));
        final skipped = runOffUi('p', _identity(2), cancellation: cancelled);
        final last = runOffUi('p', _identity(3));
        await expectLater(skipped, throwsA(isA<HostCallError>()));
        expect(await first, 1);
        expect(await last, 3);
        expect(names, hasLength(2));
      },
    );
  });

  group('small work takes a bounded share', () {
    test('UiShare rests three times as long as it works, in order', () async {
      final share = UiShare();
      final order = <int>[];
      final watch = Stopwatch()..start();
      for (var i = 0; i < 30; i++) {
        share.run(() {
          order.add(i);
          _busy(const Duration(milliseconds: 2));
        });
      }
      expect(order.length, lessThan(30), reason: 'it stops to rest');
      await share.idle;
      expect(order, List.generate(30, (i) => i));
      // 60 ms of work; the rest after the last slice is not waited for.
      expect(watch.elapsedMilliseconds, greaterThan(150));
      expect(share.isIdle, isTrue);
    });

    test('work that goes on elsewhere holds the next piece', () async {
      final share = UiShare();
      final gate = Completer<void>();
      final order = <String>[];
      share
        ..run(() => gate.future.then((_) => order.add('first')))
        ..run(() => order.add('second'));
      await Future<void>.delayed(Duration.zero);
      expect(order, isEmpty);
      gate.complete();
      await share.idle;
      expect(order, ['first', 'second']);
    });

    test('a call that logs a lot waits for its entries', () async {
      final sink = _BusySink(const Duration(milliseconds: 1));
      final rt = await _runtime('''
        function search() {
          for (let i = 0; i < 150; i++) host.log.info('line ' + i);
          return 'done';
        }
        function getDetails(id) { return { id }; }
      ''', sink: sink);
      final watch = Stopwatch()..start();
      expect(await rt.call('search'), 'done');
      expect(sink.messages, [for (var i = 0; i < 150; i++) 'line $i']);
      expect(watch.elapsedMilliseconds, greaterThan(400));
    });
  });
}

int Function() _identity(int n) =>
    () => n;

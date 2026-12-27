// `PluginAccountService` (task 4.7 of add-plugin-runtime): sign-in, sign-out
// with the wipe, the cached account summary and the `auth-required` rule,
// over the real gateway and real QuickJS plugins. Each test installs its own
// plugin with a scripted account (one entry per call).
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

late Directory _dir;
late PluginScheduler _scheduler;
late GatewayPluginTable _table;
late PluginGateway _gateway;
var _n = 0;
var _clock = DateTime.utc(2026, 12, 10, 12);

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

const _signedInAnn =
    "{ok: {signedIn: true, displayName: 'Ann', creditBalance: 3, ownedCount: 7}}";

/// A plugin whose entry points follow scripts: `ga`, `si`, `so` are lists with
/// one step per call (the last repeats). A step is `{ok: value}`,
/// `{err: code, reason: r}`, `'hang'` or `'throw'`. `so: null` leaves out
/// `signOut`.
String _bundle({
  String ga = '[$_signedInAnn]',
  String si = '[{ok: undefined}]',
  String? so = "[{ok: 'ignored'}]",
}) =>
    '''
function run(script, state) {
  var step = script[Math.min(state.n++, script.length - 1)];
  if (step === 'hang') return new Promise(function () {});
  if (step === 'throw') throw 'oops';
  if (step.err) throw host.PluginError(step.err, 'said no', { reason: step.reason });
  return Promise.resolve(step.ok);
}
var gaState = { n: 0 }, siState = { n: 0 }, soState = { n: 0 };
async function getAccount() { return run($ga, gaState); }
async function signIn() { return run($si, siState); }
${so == null ? '' : 'async function signOut() { return run($so, soState); }'}
async function acquire() { return { status: 'owned' }; }
''';

Future<String> _install({String? source}) async {
  final id = 'test.account.p${_n++}';
  final file = File('${_dir.path}/$id.js')
    ..writeAsStringSync(source ?? _bundle());
  await _scheduler.register(
    PluginBundle(
      pluginId: id,
      capabilities: const {PluginCapability.account},
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: const ['example.org'],
    ),
  );
  _table.put(
    GatewayPlugin(
      pluginId: id,
      capabilities: const {PluginCapability.account},
      allowlist: DomainAllowlist.parse(const ['example.org']),
    ),
  );
  return id;
}

final class _Wipes {
  final calls = <String>[];
  final failing = <String>{};

  PluginSessionWiper wiper(String name) => PluginSessionWiper(name, (id) async {
    calls.add('$name:$id');
    if (failing.contains(name)) throw StateError('disk');
  });
}

late _Wipes _wipes;
late PluginAccountService _service;
late List<PluginAccountChange> _changes;

PluginAccountService _newService({PluginAccountCache? cache}) {
  final s = PluginAccountService(
    gateway: _gateway,
    wipers: [_wipes.wiper('secure-storage'), _wipes.wiper('cookies')],
    cache: cache,
    now: () => _clock,
  );
  s.changes.listen(_changes.add);
  return s;
}

GatewayError _error<T>(GatewayResult<T> r) {
  expect(r, isA<GatewayFailure<T>>(), reason: '$r');
  return r.errorOrNull!;
}

T _value<T>(GatewayResult<T> r) {
  expect(r, isA<GatewaySuccess<T>>(), reason: '$r');
  return (r as GatewaySuccess<T>).value;
}

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-account-test');
    _table = GatewayPluginTable();
    _scheduler = PluginScheduler(signInFlavour: SignInFlavour.open);
    _gateway = PluginGateway(
      scheduler: _scheduler,
      plugins: _table,
      now: () => _clock,
    );
  });

  tearDownAll(() async {
    await _scheduler.dispose();
    _dir.deleteSync(recursive: true);
  });

  setUp(() {
    _clock = DateTime.utc(2026, 12, 10, 12);
    _wipes = _Wipes();
    _changes = [];
    _service = _newService();
  });

  tearDown(() => _service.dispose());

  group('sign-in', () {
    test('a summary from signIn is cached with the clock time', () async {
      final id = await _install(
        source: _bundle(
          si: "[{ok: {signedIn: true, displayName: 'Ann', ownedCount: 2}}]",
        ),
      );
      final snap = _value(await _service.signIn(id));
      expect(snap.state, PluginAccountState.signedIn);
      expect(snap.summary!.displayName, 'Ann');
      expect(snap.updatedAt, _clock);
      expect(await _service.account(id), snap);
      expect(_changes.single.pluginId, id);
    });

    test('signIn resolving to nothing reads the account', () async {
      final id = await _install();
      final snap = _value(await _service.signIn(id));
      expect(snap.state, PluginAccountState.signedIn);
      expect(snap.summary!.creditBalance, 3);
      expect(snap.summary!.ownedCount, 7);
    });

    test('signIn nothing then an unreadable account is unknown', () async {
      final id = await _install(
        source: _bundle(ga: "[{err: 'network', reason: 'offline'}]"),
      );
      final snap = _value(await _service.signIn(id));
      expect(snap.state, PluginAccountState.unknown);
    });

    test('cancelling keeps the previous state', () async {
      final id = await _install(
        source: _bundle(
          si: "[{ok: undefined}, {err: 'auth-required', reason: 'cancelled'}]",
        ),
      );
      final first = _value(await _service.signIn(id));
      final e = _error(await _service.signIn(id));
      expect(e.code, GatewayErrorCode.authRequired);
      expect(e.reason, 'cancelled');
      expect(await _service.account(id), first);
    });

    test('a failure on a new plugin leaves it unknown', () async {
      final id = await _install(source: _bundle(si: "['throw']"));
      final e = _error(await _service.signIn(id));
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(await _service.account(id), PluginAccountSnapshot.unknown);
      expect(_changes, isEmpty);
    });

    test('a summary that says signed out is signed out', () async {
      final id = await _install(
        source: _bundle(si: '[{ok: {signedIn: false}}]'),
      );
      expect(
        _value(await _service.signIn(id)).state,
        PluginAccountState.signedOut,
      );
    });
  });

  group('sign-out', () {
    Future<String> signedIn({String? source}) async {
      final id = await _install(source: source);
      await _service.refresh(id);
      expect((await _service.account(id)).state, PluginAccountState.signedIn);
      _changes.clear();
      return id;
    }

    void expectWiped(String id) =>
        expect(_wipes.calls, ['secure-storage:$id', 'cookies:$id']);

    void expectSignedOut(PluginAccountSnapshot s) {
      expect(s.state, PluginAccountState.signedOut);
      expect(s.summary, isNull);
      expect(s.updatedAt, _clock);
    }

    test('wipes after the plugin signed out', () async {
      final id = await signedIn();
      _clock = _clock.add(const Duration(minutes: 5));
      final r = await _service.signOut(id);
      expect(r.complete, isTrue);
      expectWiped(id);
      expectSignedOut(r.snapshot);
      expect(await _service.account(id), r.snapshot);
      expect(_changes, hasLength(1));
    });

    test('wipes when the plugin reports an error', () async {
      final id = await signedIn(
        source: _bundle(so: "[{err: 'network', reason: 'offline'}]"),
      );
      final r = await _service.signOut(id);
      expect(r.pluginError!.code, GatewayErrorCode.network);
      expect(r.wiped, isTrue);
      expect(r.complete, isFalse);
      expectWiped(id);
      expectSignedOut(r.snapshot);
    });

    test('wipes when the plugin never answers', () async {
      final id = await signedIn(source: _bundle(so: "['hang']"));
      final r = await _service.signOut(id);
      expect(r.pluginError!.code, GatewayErrorCode.pluginFault);
      expect(r.pluginError!.reason, 'timeout');
      expectWiped(id);
      expectSignedOut(r.snapshot);
    });

    test('wipes when the plugin is suspended', () async {
      final id = await signedIn();
      await _scheduler.suspend(id, SuspensionReason.unexplainedCreditDrop);
      final r = await _service.signOut(id);
      expect(r.pluginError!.code, GatewayErrorCode.suspended);
      expectWiped(id);
      expectSignedOut(r.snapshot);
    });

    test('wipes when the plugin has no signOut', () async {
      final id = await _install(source: _bundle(so: null));
      final r = await _service.signOut(id);
      expect(r.pluginError, isNotNull);
      expectWiped(id);
      expectSignedOut(r.snapshot);
    });

    test('wipes when the plugin is no longer installed', () async {
      final id = await signedIn();
      _table.remove(id);
      final r = await _service.signOut(id);
      expect(r.pluginError!.code, GatewayErrorCode.notInstalled);
      expectWiped(id);
      expectSignedOut(r.snapshot);
    });

    test('a failing wipe does not stop the others and is reported', () async {
      final id = await signedIn();
      _wipes.failing.add('secure-storage');
      final r = await _service.signOut(id);
      expect(r.failedWipes, ['secure-storage']);
      expect(r.wiped, isFalse);
      expectWiped(id);
      expectSignedOut(r.snapshot);
      _wipes.failing.clear();
      _wipes.calls.clear();
      final again = await _service.signOut(id);
      expect(again.wiped, isTrue);
      expectWiped(id);
    });

    test('a refresh in flight does not bring the summary back', () async {
      final id = await _install(
        source: _bundle(
          ga: "[{ok: {signedIn: true, displayName: 'Ann'}}, 'hang']",
        ),
      );
      await _service.refresh(id);
      _clock = _clock.add(const Duration(minutes: 5));
      final refresh = _service.refresh(id);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final out = await _service.signOut(id);
      final late = await refresh;
      expect(late, isA<GatewayFailure<PluginAccountSnapshot>>());
      expect(out.wiped, isTrue);
      expectSignedOut(await _service.account(id));
    });

    test('a refresh queued after sign-out sees the signed-out state', () async {
      final id = await signedIn();
      final out = _service.signOut(id);
      final refresh = _service.refresh(id);
      await out;
      final snap = _value(await refresh);
      expect(snap.state, PluginAccountState.signedOut);
      expect(snap.summary, isNull);
    });
  });

  group('refresh', () {
    const two =
        '[{ok: {signedIn: true, creditBalance: 3}}, '
        '{ok: {signedIn: true, creditBalance: 1}}]';

    test('caches the summary and its time', () async {
      final id = await _install();
      final snap = _value(await _service.refresh(id));
      expect(snap.state, PluginAccountState.signedIn);
      expect(snap.updatedAt, _clock);
      expect(snap.summary!.displayName, 'Ann');
    });

    test('inside the minimum interval the plugin is not called', () async {
      final id = await _install(source: _bundle(ga: two));
      await _service.refresh(id);
      _clock = _clock.add(const Duration(seconds: 59));
      expect(_value(await _service.refresh(id)).summary!.creditBalance, 3);
      _clock = _clock.add(const Duration(seconds: 1));
      final later = _value(await _service.refresh(id));
      expect(later.summary!.creditBalance, 1);
      expect(later.updatedAt, _clock);
    });

    test('force bypasses the interval', () async {
      final id = await _install(source: _bundle(ga: two));
      await _service.refresh(id);
      final forced = _value(await _service.refresh(id, force: true));
      expect(forced.summary!.creditBalance, 1);
    });

    test('offline keeps the old summary with its old time', () async {
      final id = await _install(
        source: _bundle(
          ga:
              "[{ok: {signedIn: true, displayName: 'Ann'}}, "
              "{err: 'network', reason: 'offline'}]",
        ),
      );
      final first = _value(await _service.refresh(id));
      _clock = _clock.add(const Duration(hours: 1));
      final e = _error(await _service.refresh(id));
      expect(e.code, GatewayErrorCode.network);
      final kept = await _service.account(id);
      expect(kept, first);
      expect(kept.updatedAt, isNot(_clock));
      expect(_changes, hasLength(1));
    });

    test('the cache survives a new service', () async {
      final cache = InMemoryPluginAccountCache();
      final a = _newService(cache: cache);
      final id = await _install();
      await a.refresh(id);
      final b = _newService(cache: cache);
      final snap = await b.account(id);
      expect(snap.state, PluginAccountState.signedIn);
      expect(snap.summary!.displayName, 'Ann');
      await a.dispose();
      await b.dispose();
    });
  });

  group('auth-required', () {
    test(
      'a refresh failing with it marks the account, wipes nothing',
      () async {
        final id = await _install(
          source: _bundle(
            ga:
                "[{ok: {signedIn: true, displayName: 'Ann'}}, "
                "{err: 'auth-required'}]",
          ),
        );
        final first = _value(await _service.refresh(id));
        _clock = _clock.add(const Duration(hours: 1));
        final e = _error(await _service.refresh(id));
        expect(e.code, GatewayErrorCode.authRequired);
        final snap = await _service.account(id);
        expect(snap.state, PluginAccountState.authRequired);
        expect(snap.summary, first.summary);
        expect(snap.updatedAt, first.updatedAt);
        expect(_wipes.calls, isEmpty);
      },
    );

    test('many failing calls make one state change', () async {
      final id = await _install();
      await _service.refresh(id);
      _changes.clear();
      await Future.wait([
        for (var i = 0; i < 5; i++) _service.noteAuthRequired(id),
      ]);
      final failed = GatewayFailure<void>(
        GatewayError(
          code: GatewayErrorCode.authRequired,
          pluginId: id,
          reason: 'cancelled',
        ),
      );
      await _service.observe(id, failed);
      expect(_changes, hasLength(1));
      expect(_changes.single.snapshot.state, PluginAccountState.authRequired);
      expect(_wipes.calls, isEmpty);
    });

    test('observe ignores other results', () async {
      final id = await _install();
      await _service.refresh(id);
      _changes.clear();
      await _service.observe(
        id,
        GatewayFailure<void>(
          GatewayError(code: GatewayErrorCode.network, pluginId: id),
        ),
      );
      await _service.observe(id, const GatewaySuccess<void>(null));
      expect(_changes, isEmpty);
      expect((await _service.account(id)).state, PluginAccountState.signedIn);
    });

    test('a signed-out account stays signed out', () async {
      final id = await _install();
      await _service.signOut(id);
      await _service.noteAuthRequired(id);
      expect((await _service.account(id)).state, PluginAccountState.signedOut);
    });

    test('an unknown account becomes auth-required', () async {
      final id = await _install();
      await _service.noteAuthRequired(id);
      final snap = await _service.account(id);
      expect(snap.state, PluginAccountState.authRequired);
      expect(snap.summary, isNull);
    });

    test('signing in again clears it', () async {
      final id = await _install(
        source: _bundle(
          ga:
              "[{err: 'auth-required'}, "
              "{ok: {signedIn: true, displayName: 'Ann'}}]",
        ),
      );
      await _service.refresh(id);
      expect(
        (await _service.account(id)).state,
        PluginAccountState.authRequired,
      );
      final snap = _value(await _service.signIn(id));
      expect(snap.state, PluginAccountState.signedIn);
    });
  });

  group('independence and removal', () {
    test('two plugins do not share state', () async {
      final a = await _install();
      final b = await _install();
      await _service.refresh(a);
      await _service.refresh(b);
      await _service.signOut(a);
      expect((await _service.account(a)).state, PluginAccountState.signedOut);
      expect((await _service.account(b)).state, PluginAccountState.signedIn);
      expect(_wipes.calls, everyElement(endsWith(':$a')));
    });

    test('forget drops the snapshot and the cached copy', () async {
      final cache = InMemoryPluginAccountCache();
      final s = _newService(cache: cache);
      final id = await _install();
      await s.refresh(id);
      await s.forget(id);
      expect(await cache.load(id), isNull);
      expect(await s.account(id), PluginAccountSnapshot.unknown);
      expect(_wipes.calls, isEmpty);
      await s.dispose();
    });

    test(
      'a refresh in flight when the plugin is forgotten is dropped',
      () async {
        final cache = InMemoryPluginAccountCache();
        final s = _newService(cache: cache);
        final id = await _install(source: _bundle(ga: "['hang']"));
        final refresh = s.refresh(id);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await s.forget(id);
        await refresh;
        expect(await cache.load(id), isNull);
        await s.dispose();
      },
    );
  });
}

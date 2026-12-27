// Task 4.9 of add-plugin-runtime: rate-limit back-off for every entry point of
// `PluginGateway`, and the table that maps each gateway error to host
// behaviour and a plain-text, truncated, attributed user message.
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

late Directory _dir;
late PluginScheduler _scheduler;
late GatewayPluginTable _table;
late PluginGateway _gateway;
final _started = <String, List<String>>{};
var _n = 0;
var _clock = DateTime.utc(2026, 12, 18, 12);

final class _Observer extends PluginCallObserver {
  _Observer(this.id);
  final String id;

  @override
  void callStarted(int callId, String entryPoint) =>
      (_started[id] ??= []).add(entryPoint);
}

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

const _source = '''
function fail(code, retry) {
  throw host.PluginError(code, 'plugin <b>said</b> no', { retryAfterSeconds: retry });
}
var searchCalls = 0;
async function search(q, page) {
  searchCalls++;
  switch (q.text) {
    case 'rate': fail('rate-limited', 30);
    case 'rate-default': fail('rate-limited');
    case 'rate-huge': fail('rate-limited', 999999);
    case 'rate-once': if (searchCalls === 1) fail('rate-limited', 30);
  }
  return { items: [], nextPage: null };
}
async function getDetails(id) {
  if (id === 'rate') fail('rate-limited', 10);
  throw host.PluginError('not-entitled', 'gone', { reason: 'not-found' });
}
''';

Future<String> _install() async {
  final id = 'test.mapping.p${_n++}';
  final file = File('${_dir.path}/$id.js')..writeAsStringSync(_source);
  const caps = {PluginCapability.search};
  await _scheduler.register(
    PluginBundle(
      pluginId: id,
      capabilities: caps,
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: const [],
    ),
  );
  _table.put(
    GatewayPlugin(
      pluginId: id,
      capabilities: caps,
      allowlist: DomainAllowlist.parse(const []),
      enabled: true,
    ),
  );
  return id;
}

int _calls(String id, String entryPoint) =>
    (_started[id] ?? const <String>[]).where((e) => e == entryPoint).length;

GatewayError _error<T>(GatewayResult<T> r) {
  expect(r, isA<GatewayFailure<T>>(), reason: '$r');
  return r.errorOrNull!;
}

PluginSearchQuery _q(String text) => PluginSearchQuery(text: text);

GatewayError _err(
  GatewayErrorCode code, {
  String? reason,
  int? retryAfterSeconds,
  String? message,
  bool suspended = false,
}) => GatewayError(
  code: code,
  pluginId: 'p',
  reason: reason,
  retryAfterSeconds: retryAfterSeconds,
  message: message,
  pluginSuspended: suspended,
);

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-error-mapping-test');
    _table = GatewayPluginTable();
    _scheduler = PluginScheduler(
      observerFor: _Observer.new,
      signInFlavour: SignInFlavour.open,
    );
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

  setUp(() => _clock = DateTime.utc(2026, 12, 18, 12));

  group('back-off per entry point', () {
    test('search is not called again until retryAfterSeconds passed', () async {
      final id = await _install();
      expect(
        _error(await _gateway.search(id, _q('rate'))).retryAfterSeconds,
        30,
      );
      expect(_calls(id, 'search'), 1);

      _clock = _clock.add(const Duration(seconds: 10));
      final early = _error(await _gateway.search(id, _q('ok')));
      expect(early.code, GatewayErrorCode.rateLimited);
      expect(early.reason, 'back-off');
      expect(early.retryAfterSeconds, 20);
      expect(_calls(id, 'search'), 1, reason: 'plugin not called');

      _clock = _clock.add(const Duration(seconds: 20));
      expect(
        await _gateway.search(id, _q('ok')),
        isA<GatewaySuccess<PluginSearchPage>>(),
      );
      expect(_calls(id, 'search'), 2);
    });

    test('another entry point of the same plugin stays callable', () async {
      final id = await _install();
      await _gateway.search(id, _q('rate'));
      final other = _error(await _gateway.getDetails(id, 'x'));
      expect(other.code, GatewayErrorCode.notEntitled);
      expect(_calls(id, 'getDetails'), 1);
    });

    test('another plugin is unaffected', () async {
      final a = await _install();
      final b = await _install();
      await _gateway.search(a, _q('rate'));
      expect(
        await _gateway.search(b, _q('ok')),
        isA<GatewaySuccess<PluginSearchPage>>(),
      );
    });

    test('no retry hint waits the default back-off', () async {
      final id = await _install();
      await _gateway.search(id, _q('rate-default'));
      _clock = _clock.add(gatewayDefaultBackoff - const Duration(seconds: 1));
      expect(_error(await _gateway.search(id, _q('ok'))).reason, 'back-off');
      _clock = _clock.add(const Duration(seconds: 1));
      expect(
        await _gateway.search(id, _q('ok')),
        isA<GatewaySuccess<PluginSearchPage>>(),
      );
    });

    test('a huge retry hint is capped', () async {
      final id = await _install();
      final first = _error(await _gateway.search(id, _q('rate-huge')));
      expect(first.retryAfterSeconds, maxPluginRetryAfterSeconds);
      _clock = _clock.add(const Duration(seconds: maxPluginRetryAfterSeconds));
      expect(
        await _gateway.search(id, _q('ok')),
        isA<GatewaySuccess<PluginSearchPage>>(),
      );
    });

    test('only rate-limited starts a back-off, no spacing otherwise', () async {
      final id = await _install();
      for (var i = 0; i < 3; i++) {
        expect(
          await _gateway.search(id, _q('ok')),
          isA<GatewaySuccess<PluginSearchPage>>(),
        );
      }
      expect(_calls(id, 'search'), 3);
    });

    test('a disabled plugin reports disabled, not back-off', () async {
      final id = await _install();
      await _gateway.search(id, _q('rate'));
      final plugin = _table.plugin(id)!;
      _table.put(
        GatewayPlugin(
          pluginId: id,
          capabilities: plugin.capabilities,
          allowlist: plugin.allowlist,
          enabled: false,
        ),
      );
      expect(
        _error(await _gateway.search(id, _q('ok'))).code,
        GatewayErrorCode.disabled,
      );
    });
  });

  group('error table', () {
    test('every gateway error code has a row', () {
      for (final code in GatewayErrorCode.values) {
        final d = describeGatewayError(_err(code), pluginName: 'Shelf');
        expect(d.userMessage, startsWith('Shelf: '), reason: code.wireName);
      }
    });

    test('host behaviour per code', () {
      GatewayErrorBehaviour of(GatewayErrorCode c, {int? retry}) =>
          describeGatewayError(
            _err(c, retryAfterSeconds: retry),
            pluginName: 'Shelf',
          ).behaviour;
      expect(of(GatewayErrorCode.authRequired), GatewayErrorBehaviour.signIn);
      expect(of(GatewayErrorCode.notEntitled), GatewayErrorBehaviour.none);
      expect(
        of(GatewayErrorCode.rateLimited, retry: 60),
        GatewayErrorBehaviour.backOff,
      );
      expect(of(GatewayErrorCode.network), GatewayErrorBehaviour.retry);
      expect(of(GatewayErrorCode.pluginFault), GatewayErrorBehaviour.none);
      expect(of(GatewayErrorCode.unavailable), GatewayErrorBehaviour.retry);
      expect(
        of(GatewayErrorCode.confirmationRefused),
        GatewayErrorBehaviour.askAgain,
      );
    });

    test('rate-limited says when to try again, in the owner wording', () {
      String say(int? s) => describeGatewayError(
        _err(GatewayErrorCode.rateLimited, retryAfterSeconds: s),
        pluginName: 'Shelf',
      ).userMessage;
      expect(say(60), 'Shelf: Try again in a minute');
      expect(say(null), 'Shelf: Try again in a minute');
      expect(say(30), 'Shelf: Try again in 30 seconds');
      expect(say(1), 'Shelf: Try again in a second');
      expect(say(150), 'Shelf: Try again in 3 minutes');
      expect(say(3600), 'Shelf: Try again in an hour');
    });

    test('not-found names the title, or the format of a text download', () {
      String say(String entryPoint) => describeGatewayError(
        GatewayError(
          code: GatewayErrorCode.notEntitled,
          pluginId: 'p',
          entryPoint: entryPoint,
          reason: 'not-found',
        ),
        pluginName: 'Shelf',
      ).userMessage;
      expect(say('getDetails'), 'Shelf: This title is no longer available');
      expect(say('getDownload'), 'Shelf: This title is no longer available');
      expect(say('getTextDownload'), 'Shelf: This format is not available');
    });

    test('auth-required offers sign-in', () {
      final d = describeGatewayError(
        _err(GatewayErrorCode.authRequired),
        pluginName: 'Shelf',
      );
      expect(d.action, 'Sign in');
      expect(d.userMessage, 'Shelf: Sign in to continue');
    });

    test('plugin text is plain, bounded, attributed and not markup', () {
      final d = describeGatewayError(
        _err(
          GatewayErrorCode.network,
          message:
              'line1\nline2\u0007 <b>x</b> https://evil.example/ ${'z' * 400}',
        ),
        pluginName: 'Shelf',
      );
      final detail = d.pluginMessage!;
      expect(detail.length, lessThanOrEqualTo(maxPluginErrorMessageChars));
      expect(detail, isNot(contains('\n')));
      expect(detail, isNot(contains('\u0007')));
      expect(
        detail,
        contains('<b>x</b>'),
        reason: 'literal text, never parsed',
      );
      expect(d.userMessage, startsWith('Shelf: '));
      expect(d.userMessage, contains(detail));
    });

    test('the plugin name is cleaned and bounded too', () {
      final d = describeGatewayError(
        _err(GatewayErrorCode.network),
        pluginName: 'Evil\n${'N' * 500}',
      );
      expect(d.userMessage, isNot(contains('\n')));
      expect(
        d.userMessage.length,
        lessThan(maxAttributedNameChars + 'Evil '.length + 200),
      );
    });

    test('secrets in plugin text are redacted again', () {
      final d = describeGatewayError(
        _err(GatewayErrorCode.network, message: 'token=abc123456 failed'),
        pluginName: 'Shelf',
        redact: (t) => t.replaceAll('abc123456', redactionMarker),
      );
      expect(d.userMessage, isNot(contains('abc123456')));
      expect(d.userMessage, contains(redactionMarker));
    });

    test('a suspended plugin says so', () {
      final d = describeGatewayError(
        _err(GatewayErrorCode.pluginFault, suspended: true),
        pluginName: 'Shelf',
      );
      expect(d.userMessage, contains('paused'));
    });

    test('offline network reason has its own wording', () {
      final d = describeGatewayError(
        _err(GatewayErrorCode.network, reason: 'offline'),
        pluginName: 'Shelf',
      );
      expect(d.userMessage, 'Shelf: No internet connection');
    });
  });
}

// `host.auth.openSignIn` and `host.auth.callbackUrl` (task 4.8 of
// add-plugin-runtime; plugin-host-api spec, "Host-mediated sign-in flow"
// and "Sign-in callback address per flavour"; design D7), with a fake
// presenter: argument refusals before any sheet, both modes, what the
// plugin receives and nothing more, cancellation at every point, the
// one-sheet rule, callbacks of other plugins and look-alikes, cookie
// filtering, secret registration, and end to end through a real runtime
// with the deadline paused and the 15 minute cap.
import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../runtime/watchdog_test.dart' show FakeClock;

const _id = 'org.example.store';

PluginManifest _manifest({
  String id = _id,
  String name = 'Mock Store',
  List<String> capabilities = const ['search', 'account'],
  List<String> network = const [
    'accounts.example.org',
    'login.example.org',
    'api.example.org',
  ],
  List<String>? signIn = const ['accounts.example.org', 'login.example.org'],
}) {
  final json = <String, Object?>{
    'id': id,
    'name': name,
    'version': '1.0.0',
    'author': {'name': 'Test'},
    'description': 'TEST ONLY',
    'apiVersion': '1.0',
    'capabilities': capabilities,
    'permissions': {
      'network': network,
      'signIn': ?signIn,
      'secureStorage': false,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  };
  final parsed = parseManifestJson(json);
  if (parsed is! ManifestParsed) {
    fail('bad test manifest: ${(parsed as ManifestRejected).errors}');
  }
  return parsed.manifest;
}

/// A presenter the test drives: each `present` waits for the test.
final class FakePresenter implements SignInPresenter {
  final requests = <SignInSheetRequest>[];
  final closes = <Future<void>>[];
  final _results = <Completer<SignInSheetResult>>[];
  final _shown = StreamController<SignInSheetRequest>.broadcast();

  /// When set, `present` answers at once with this.
  SignInSheetResult Function(SignInSheetRequest)? auto;

  /// When true, `present` throws.
  bool throws = false;

  /// When true, a close request ends the sheet as cancelled (a well-behaved
  /// presenter); when false the sheet ignores it (a stuck one).
  bool honoursClose = true;

  int closed = 0;

  /// The warnings shown (the tests here sign in first-party plugins, so
  /// none is expected; test/security/sign_in_policy_test.dart covers them).
  final warnings = <SignInSheetRequest>[];

  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async {
    warnings.add(request);
    return SignInWarningChoice.continueToSignIn;
  }

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) {
    if (throws) throw StateError('no window');
    requests.add(request);
    closes.add(close);
    final c = Completer<SignInSheetResult>();
    _results.add(c);
    unawaited(
      close.then((_) {
        closed++;
        if (honoursClose && !c.isCompleted) {
          c.complete(const SignInSheetCancelled());
        }
      }),
    );
    _shown.add(request);
    final a = auto;
    if (a != null) c.complete(a(request));
    return c.future;
  }

  void finish(SignInSheetResult result, [int index = -1]) =>
      _results[index < 0 ? _results.length + index : index].complete(result);

  Future<void> waitFor(int count) async {
    if (requests.length >= count) return;
    await _shown.stream.firstWhere((_) => requests.length >= count);
  }
}

/// Records pauses started by the service.
final class _Pauses {
  int started = 0;
  int ended = 0;
  bool get active => started > ended;
  void Function()? start() {
    started++;
    var done = false;
    return () {
      if (!done) ended++;
      done = true;
    };
  }
}

var _requestIds = 0;

HostRequest _request(
  List<Object?> args, {
  String pluginId = _id,
  HostCallCancellation? cancellation,
  _Pauses? pauses,
}) => HostRequest(
  pluginId: pluginId,
  callId: 1,
  entryPoint: 'signIn',
  requestId: ++_requestIds,
  member: 'auth.openSignIn',
  args: List.unmodifiable(args),
  cancellation: cancellation ?? HostCallCancellation(),
  startUserWait: pauses?.start,
);

final class _Rig {
  _Rig({
    Map<String, PluginManifest>? manifests,
    this.flavour = SignInFlavour.open,
  }) : manifests = manifests ?? {_id: _manifest()} {
    service = SignInService(
      presenter: presenter,
      manifests: (id) => this.manifests[id],
      trust: (_) => TrustLevel.firstParty,
      flavour: flavour,
      secrets: secrets,
    );
  }

  final Map<String, PluginManifest> manifests;
  final SignInFlavour flavour;
  final presenter = FakePresenter();
  final secrets = InMemorySecretRegistry();
  late final SignInService service;

  Future<Object?> open(
    Object? options, {
    String pluginId = _id,
    HostCallCancellation? cancellation,
    _Pauses? pauses,
  }) => _settle(
    service.openSignIn(
      _request(
        [options],
        pluginId: pluginId,
        cancellation: cancellation,
        pauses: pauses,
      ),
    ),
  );
}

Future<Object?> _settle(Future<Object?> f) =>
    f.then<Object?>((v) => v, onError: (Object e) => e);

TypeMatcher<HostCallError> _error(String code, String reason) =>
    isA<HostCallError>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.reason, 'reason', reason);

const _callback = 'golpo-open-plugin://callback/org.example.store';

SignInCapturedCookie _cookie(
  String name,
  String value, {
  String host = 'accounts.example.org',
  bool httpOnly = false,
}) => SignInCapturedCookie(
  host: host,
  name: name,
  value: value,
  httpOnly: httpOnly,
  secure: true,
);

void main() {
  group('callback address', () {
    test('per flavour and plugin (spec: "Open flavour callback")', () {
      expect(
        const SignInCallbackAddress(_id, flavour: SignInFlavour.open).url,
        'golpo-open-plugin://callback/org.example.store',
      );
      expect(
        const SignInCallbackAddress(_id, flavour: SignInFlavour.store).url,
        'golpo-plugin://callback/org.example.store',
      );
      expect(SignInFlavour.current, SignInFlavour.open, reason: 'no define');
      for (final id in ['a.b', 'org.ex-ample.x-y', 'a0.b1-c2.d3']) {
        final url = SignInCallbackAddress(id, flavour: SignInFlavour.open).url;
        final uri = Uri.parse(url);
        expect(uri.path, '/$id');
        expect(uri.host, 'callback');
        expect(Uri.parse(uri.toString()).toString(), url);
      }
    });

    test('accepts only exactly this plugin\'s address, with a query or '
        'fragment', () {
      const a = SignInCallbackAddress(_id, flavour: SignInFlavour.open);
      for (final ok in [
        _callback,
        '$_callback?code=abc&state=xyz',
        '$_callback#access_token=t&state=s',
        '$_callback?code=a%2Fb#frag',
        'GOLPO-OPEN-PLUGIN://CALLBACK/org.example.store?code=1',
      ]) {
        expect(a.accepts(ok), isTrue, reason: ok);
      }
      for (final bad in [
        'golpo-plugin://callback/org.example.store?code=1',
        'golpo-open-plugin://callback/org.example.other?code=1',
        'golpo-open-plugin://callback/org.example.store.evil?code=1',
        'golpo-open-plugin://callback/org.example.storex',
        'golpo-open-plugin://callback/org.example.store/',
        'golpo-open-plugin://callback/org.example.store/x',
        'golpo-open-plugin://callback/ORG.example.store',
        'golpo-open-plugin://callback/org%2Eexample.store',
        'golpo-open-plugin://user@callback/org.example.store',
        'golpo-open-plugin://callback:1/org.example.store',
        'golpo-open-plugin://callbacks/org.example.store',
        'golpo-open-plugin://evil/org.example.store',
        'golpo-open-plugin:/callback/org.example.store',
        'https://callback/org.example.store',
        '$_callback?code=a b',
        '$_callback?code=\u00e9',
        '$_callback?x=\\',
        '$_callback\n',
        '$_callback?${'a' * signInMaxCallbackUrlChars}',
        '',
      ]) {
        expect(a.accepts(bad), isFalse, reason: bad);
      }
    });

    test('parameter values of the query and fragment', () {
      expect(
        SignInCallbackAddress.parameterValues(
          '$_callback?code=abc%2B1&state=s1#access_token=tok&x',
        ),
        ['abc%2B1', 'abc+1', 's1', 'tok', 'x'],
      );
    });
  });

  group('refused before any sheet', () {
    for (final (label, options, reason) in <(String, Object?, String)>[
      ('no object', 'https://accounts.example.org/', 'invalid-argument'),
      ('null', null, 'invalid-argument'),
      ('a list', ['https://accounts.example.org/'], 'invalid-argument'),
      ('url missing', <String, Object?>{}, 'invalid-argument'),
      ('url not a string', {'url': 42}, 'invalid-argument'),
      ('url empty', {'url': ''}, 'invalid-argument'),
      (
        'url too long',
        {'url': 'https://accounts.example.org/${'a' * signInMaxUrlChars}'},
        'invalid-argument',
      ),
      (
        'unknown option',
        {'url': 'https://accounts.example.org/', 'injectScript': 'x'},
        'invalid-argument',
      ),
      (
        'callbackPrefix is gone',
        {'url': 'https://accounts.example.org/', 'callbackPrefix': 'x://'},
        'invalid-argument',
      ),
      (
        'captureCookies not a list',
        {'url': 'https://accounts.example.org/', 'captureCookies': 'session'},
        'invalid-argument',
      ),
      (
        'cookie name not a string',
        {
          'url': 'https://accounts.example.org/',
          'captureCookies': [1],
        },
        'invalid-argument',
      ),
      (
        'cookie name not a token',
        {
          'url': 'https://accounts.example.org/',
          'captureCookies': ['a b'],
        },
        'invalid-argument',
      ),
      (
        'cookie name with =',
        {
          'url': 'https://accounts.example.org/',
          'captureCookies': ['a=b'],
        },
        'invalid-argument',
      ),
      (
        'empty cookie name',
        {
          'url': 'https://accounts.example.org/',
          'captureCookies': [''],
        },
        'invalid-argument',
      ),
      (
        'cookie name too long',
        {
          'url': 'https://accounts.example.org/',
          'captureCookies': ['a' * (signInMaxCookieNameChars + 1)],
        },
        'invalid-argument',
      ),
      (
        'duplicate cookie name',
        {
          'url': 'https://accounts.example.org/',
          'captureCookies': ['s', 's'],
        },
        'invalid-argument',
      ),
      (
        'too many cookie names',
        {
          'url': 'https://accounts.example.org/',
          'captureCookies': [
            for (var i = 0; i <= signInMaxCookieNames; i++) 'c$i',
          ],
        },
        'invalid-argument',
      ),
      (
        'a network domain that is not a sign-in domain',
        {'url': 'https://api.example.org/login'},
        'sign-in-domain-not-allowed',
      ),
      (
        'an undeclared domain',
        {'url': 'https://evil.example/login'},
        'sign-in-domain-not-allowed',
      ),
      (
        'a look-alike subdomain',
        {'url': 'https://accounts.example.org.evil.example/'},
        'sign-in-domain-not-allowed',
      ),
      (
        'a subdomain of a sign-in domain',
        {'url': 'https://x.accounts.example.org/'},
        'sign-in-domain-not-allowed',
      ),
      (
        'plain http',
        {'url': 'http://accounts.example.org/login'},
        'sign-in-domain-not-allowed',
      ),
      (
        'another port',
        {'url': 'https://accounts.example.org:8443/login'},
        'sign-in-domain-not-allowed',
      ),
      (
        'userinfo',
        {'url': 'https://accounts.example.org@evil.example/'},
        'sign-in-domain-not-allowed',
      ),
      (
        'a javascript URL',
        {'url': 'javascript:alert(1)'},
        'sign-in-domain-not-allowed',
      ),
      (
        'a data URL',
        {'url': 'data:text/html,<form>'},
        'sign-in-domain-not-allowed',
      ),
      ('the callback scheme', {'url': _callback}, 'sign-in-domain-not-allowed'),
      (
        'a backslash trick',
        {'url': 'https://evil.example\\@accounts.example.org/'},
        'sign-in-domain-not-allowed',
      ),
      (
        'whitespace',
        {'url': ' https://accounts.example.org/'},
        'sign-in-domain-not-allowed',
      ),
    ]) {
      test(label, () async {
        final r = _Rig();
        expect(await r.open(options), _error('plugin-fault', reason));
        expect(r.presenter.requests, isEmpty);
        expect(r.service.isOpen, isFalse);
      });
    }

    test('more than one argument', () async {
      final r = _Rig();
      final result = await _settle(
        r.service.openSignIn(
          _request([
            {'url': 'https://accounts.example.org/'},
            'extra',
          ]),
        ),
      );
      expect(result, _error('plugin-fault', 'invalid-argument'));
      expect(r.presenter.requests, isEmpty);
    });

    test(
      'a plugin without account, or not installed, has no sign-in',
      () async {
        final r = _Rig(
          manifests: {
            'org.example.search': _manifest(
              id: 'org.example.search',
              capabilities: ['search'],
              signIn: null,
            ),
          },
        );
        for (final id in ['org.example.search', 'org.example.gone']) {
          expect(
            await r.open({
              'url': 'https://accounts.example.org/',
            }, pluginId: id),
            _error('plugin-fault', 'unknown-member'),
          );
        }
        expect(r.presenter.requests, isEmpty);
      },
    );

    test('a request already cancelled opens nothing', () async {
      final r = _Rig();
      final cancellation = HostCallCancellation()..cancel();
      expect(
        await r.open({
          'url': 'https://accounts.example.org/',
        }, cancellation: cancellation),
        _error('auth-required', 'cancelled'),
      );
      expect(r.presenter.requests, isEmpty);
    });
  });

  group('system session (no cookies requested)', () {
    test('returns only the callback URL (spec: "Successful sign-in returns '
        'only the callback")', () async {
      final r = _Rig();
      r.presenter.auto = (req) => SignInSheetCompleted(
        callbackUrl: '${req.callback.url}?code=abc',
        // A presenter that leaks cookies in this mode is ignored.
        cookies: [_cookie('session', 'leaked-value')],
      );
      final pauses = _Pauses();
      final result = await r.open({
        'url': 'https://Accounts.Example.org/login?client_id=x',
        'captureCookies': null,
      }, pauses: pauses);
      expect(result, {
        'callbackUrl': '$_callback?code=abc',
        'cookies': <Object?>[],
      });
      final req = r.presenter.requests.single;
      expect(req.mode, SignInMode.systemSession);
      expect(
        req.startUrl.toString(),
        'https://accounts.example.org/login?client_id=x',
      );
      expect(req.pluginName, 'Mock Store');
      expect(req.callback.url, _callback);
      expect(req.domains.hosts, ['accounts.example.org', 'login.example.org']);
      expect(pauses.started, 1);
      expect(pauses.active, isFalse);
    });

    test('an empty cookie list is the system session too', () async {
      final r = _Rig();
      r.presenter.auto = (req) =>
          SignInSheetCompleted(callbackUrl: req.callback.url);
      await r.open({
        'url': 'https://login.example.org/',
        'captureCookies': <String>[],
      });
      expect(r.presenter.requests.single.mode, SignInMode.systemSession);
    });

    test('the store flavour uses its own scheme', () async {
      final r = _Rig(flavour: SignInFlavour.store);
      r.presenter.auto = (req) =>
          SignInSheetCompleted(callbackUrl: '${req.callback.url}?code=1');
      expect(await r.open({'url': 'https://login.example.org/'}), {
        'callbackUrl': 'golpo-plugin://callback/org.example.store?code=1',
        'cookies': <Object?>[],
      });
    });
  });

  group('isolated web view (cookies requested)', () {
    test('returns only the named cookies of the sign-in domains (spec: "Any '
        'account plugin may capture named cookies")', () async {
      final r = _Rig();
      r.presenter.auto = (req) => SignInSheetCompleted(
        callbackUrl: '${req.callback.url}?code=abc',
        cookies: [
          _cookie('session', 'sess-value-1', httpOnly: true),
          _cookie('tracking', 'not-requested'),
          _cookie('session', 'other-host-value', host: 'elsewhere.example'),
          _cookie('session', 'api-host-value', host: 'api.example.org'),
          _cookie('session', 'second-copy-dropped'),
          _cookie('__Host-sid', 'host-prefixed', host: 'LOGIN.example.org.'),
          _cookie(
            'session',
            'bad value with spaces',
            host: 'login.example.org',
          ),
          _cookie(
            'session',
            'x' * cookieMaxNameValueBytes,
            host: 'login.example.org',
          ),
        ],
      );
      final result = await r.open({
        'url': 'https://accounts.example.org/',
        'captureCookies': ['session', '__Host-sid'],
      });
      expect(result, {
        'callbackUrl': '$_callback?code=abc',
        'cookies': [
          {
            'name': 'session',
            'value': 'sess-value-1',
            'domain': 'accounts.example.org',
          },
          {
            'name': '__Host-sid',
            'value': 'host-prefixed',
            'domain': 'login.example.org',
          },
        ],
      });
      final req = r.presenter.requests.single;
      expect(req.mode, SignInMode.isolatedWebView);
      expect(req.cookieNames, ['session', '__Host-sid']);
    });

    test('at most signInMaxCapturedCookies cookies', () async {
      final r = _Rig(
        manifests: {
          _id: _manifest(
            network: [for (var i = 0; i < 64; i++) 'h$i.example.org'],
            signIn: [for (var i = 0; i < 64; i++) 'h$i.example.org'],
          ),
        },
      );
      r.presenter.auto = (req) => SignInSheetCompleted(
        callbackUrl: req.callback.url,
        cookies: [
          for (var i = 0; i < 64; i++)
            for (final n in ['a', 'b'])
              _cookie(n, 'value-$i', host: 'h$i.example.org'),
        ],
      );
      final result = await r.open({
        'url': 'https://h0.example.org/',
        'captureCookies': ['a', 'b'],
      }) as Map;
      expect((result['cookies'] as List).length, signInMaxCapturedCookies);
    });

    test('values, the callback and its parameters are registered as '
        'secrets', () async {
      final r = _Rig();
      r.presenter.auto = (req) => SignInSheetCompleted(
        callbackUrl: '${req.callback.url}?code=auth-code-123&state=st4te-xyz',
        cookies: [_cookie('session', 'cookie-secret-1')],
      );
      await r.open({
        'url': 'https://accounts.example.org/',
        'captureCookies': ['session'],
      });
      final redactor = SecretRedactor(r.secrets);
      String logged(String pluginId, String text) => redactor
          .redact(
            PluginLogEntry(
              pluginId: pluginId,
              time: DateTime.utc(2026),
              level: PluginLogLevel.info,
              message: text,
            ),
          )
          .message;
      for (final secret in [
        'auth-code-123',
        'st4te-xyz',
        'cookie-secret-1',
        '$_callback?code=auth-code-123&state=st4te-xyz',
      ]) {
        expect(
          logged(_id, 'logged: $secret'),
          isNot(contains(secret)),
          reason: secret,
        );
      }
      expect(
        logged('org.example.other', 'v cookie-secret-1'),
        'v cookie-secret-1',
      );
    });

    test('nothing about the sheet appears in toString', () {
      final req = SignInSheetRequest(
        pluginId: _id,
        pluginName: 'Mock Store',
        startUrl: Uri.parse('https://accounts.example.org/?token=secret-q'),
        callback: const SignInCallbackAddress(_id, flavour: SignInFlavour.open),
        domains: SignInDomains.fromManifest(_manifest()),
        cookieNames: const ['session'],
      );
      expect('$req', isNot(contains('secret-q')));
      expect('${_cookie('s', 'secret-v')}', isNot(contains('secret-v')));
      expect(
        '${const SignInSheetCompleted(callbackUrl: '$_callback?code=secret-c')}',
        isNot(contains('secret-c')),
      );
    });
  });

  group('callbacks', () {
    test('another plugin\'s callback never completes the sheet (spec: '
        '"Callback for another plugin is ignored")', () async {
      final r = _Rig();
      r.presenter.auto = (req) => const SignInSheetCompleted(
        callbackUrl: 'golpo-open-plugin://callback/org.example.other?code=x',
      );
      expect(
        await r.open({'url': 'https://accounts.example.org/'}),
        _error('auth-required', 'cancelled'),
      );
    });

    test('a callback of the other flavour is refused', () async {
      final r = _Rig();
      r.presenter.auto = (req) => const SignInSheetCompleted(
        callbackUrl: 'golpo-plugin://callback/org.example.store?code=x',
      );
      expect(
        await r.open({'url': 'https://accounts.example.org/'}),
        _error('auth-required', 'cancelled'),
      );
    });

    test('two plugins get distinct addresses', () async {
      final r = _Rig(
        manifests: {
          _id: _manifest(),
          'org.example.b': _manifest(id: 'org.example.b', name: 'B'),
        },
      );
      r.presenter.auto = (req) =>
          SignInSheetCompleted(callbackUrl: '${req.callback.url}?code=1');
      await r.open({'url': 'https://accounts.example.org/'});
      await r.open({
        'url': 'https://accounts.example.org/',
      }, pluginId: 'org.example.b');
      expect(r.presenter.requests.map((q) => q.callback.url), [
        _callback,
        'golpo-open-plugin://callback/org.example.b',
      ]);
    });
  });

  group('closing', () {
    test('the user closing the sheet rejects with auth-required cancelled '
        '(spec: "User cancels sign-in")', () async {
      final r = _Rig();
      final pauses = _Pauses();
      final result = r.open({
        'url': 'https://accounts.example.org/',
      }, pauses: pauses);
      await r.presenter.waitFor(1);
      expect(pauses.active, isTrue);
      expect(r.service.isOpen, isTrue);
      r.presenter.finish(const SignInSheetCancelled());
      expect(await result, _error('auth-required', 'cancelled'));
      expect(pauses.active, isFalse);
      expect(r.service.isOpen, isFalse);
    });

    test('no sheet could be shown', () async {
      final r = _Rig();
      r.presenter.auto = (_) => const SignInSheetUnavailable('no window');
      expect(
        await r.open({'url': 'https://accounts.example.org/'}),
        _error('auth-required', 'sign-in-unavailable'),
      );
      r.presenter
        ..auto = null
        ..throws = true;
      expect(
        await r.open({'url': 'https://accounts.example.org/'}),
        _error('auth-required', 'sign-in-unavailable'),
      );
      expect(r.service.isOpen, isFalse);
    });

    test('cancellation while the sheet is open closes it', () async {
      final r = _Rig();
      final cancellation = HostCallCancellation();
      final pauses = _Pauses();
      final result = r.open(
        {'url': 'https://accounts.example.org/'},
        cancellation: cancellation,
        pauses: pauses,
      );
      await r.presenter.waitFor(1);
      cancellation.cancel();
      expect(await result, _error('auth-required', 'cancelled'));
      expect(r.presenter.closed, 1);
      expect(pauses.active, isFalse);
      await pumpEventQueue();
      expect(r.service.isOpen, isFalse);
    });

    test('a completion that races a cancellation is discarded', () async {
      final r = _Rig();
      final cancellation = HostCallCancellation();
      final result = r.open({
        'url': 'https://accounts.example.org/',
      }, cancellation: cancellation);
      await r.presenter.waitFor(1);
      r.presenter.honoursClose = false;
      cancellation.cancel();
      r.presenter.finish(
        const SignInSheetCompleted(callbackUrl: '$_callback?code=late'),
      );
      expect(await result, _error('auth-required', 'cancelled'));
    });

    test('a presenter that ignores the close still holds the one-sheet '
        'slot until it ends', () async {
      final r = _Rig();
      r.presenter.honoursClose = false;
      final cancellation = HostCallCancellation();
      final first = r.open({
        'url': 'https://accounts.example.org/',
      }, cancellation: cancellation);
      await r.presenter.waitFor(1);
      cancellation.cancel();
      expect(await first, _error('auth-required', 'cancelled'));
      expect(r.service.isOpen, isTrue);
      expect(
        await r.open({'url': 'https://accounts.example.org/'}),
        _error('rate-limited', 'sign-in-busy'),
      );
      r.presenter.finish(const SignInSheetCancelled());
      await pumpEventQueue();
      expect(r.service.isOpen, isFalse);
    });
  });

  group('one sheet at a time', () {
    test(
      'a second request while a sheet is open is refused, not queued',
      () async {
        final r = _Rig(
          manifests: {
            _id: _manifest(),
            'org.example.b': _manifest(id: 'org.example.b', name: 'B'),
          },
        );
        final first = r.open({'url': 'https://accounts.example.org/'});
        await r.presenter.waitFor(1);
        for (final id in [_id, 'org.example.b']) {
          final second = await r.open({
            'url': 'https://accounts.example.org/',
          }, pluginId: id);
          expect(second, _error('rate-limited', 'sign-in-busy'));
          expect(
            (second! as HostCallError).retryAfterSeconds,
            pluginQueueRetryAfterSeconds,
          );
        }
        expect(r.presenter.requests, hasLength(1));
        r.presenter.finish(
          const SignInSheetCompleted(callbackUrl: '$_callback?code=1'),
        );
        expect(await first, isA<Map<String, Object?>>());
        r.presenter.auto = (req) =>
            SignInSheetCompleted(callbackUrl: req.callback.url);
        expect(
          await r.open({'url': 'https://accounts.example.org/'}),
          isA<Map<String, Object?>>(),
        );
      },
    );
  });

  group('through a real runtime', () {
    late Directory dir;
    setUpAll(() => dir = Directory.systemTemp.createTempSync('golpo-sign-in-'));
    tearDownAll(() => dir.deleteSync(recursive: true));
    var n = 0;

    const source = r'''
async function signIn(cookies) {
  try {
    const r = await host.auth.openSignIn({
      url: 'https://accounts.example.org/login',
      captureCookies: cookies,
    });
    return { ok: r, callbackUrl: host.auth.callbackUrl };
  } catch (e) {
    return { code: e.code, reason: e.reason };
  }
}
async function signOut() { return null; }
async function getAccount() { return null; }
async function acquire() { return null; }
async function search() {
  return { auth: typeof host.auth };
}
async function getDetails() { return null; }
''';

    ({PluginRuntime rt, FakePresenter presenter, FakeClock clock}) rig({
      List<String> capabilities = const ['search', 'account'],
    }) {
      final file = File('${dir.path}/b${n++}.js')..writeAsStringSync(source);
      final manifest = _manifest(capabilities: capabilities);
      final presenter = FakePresenter();
      final service = SignInService(
        presenter: presenter,
        manifests: (id) => id == _id ? manifest : null,
        trust: (_) => TrustLevel.firstParty,
        flavour: SignInFlavour.open,
      );
      final clock = FakeClock();
      final rt = PluginRuntime(
        PluginBundle(
          pluginId: _id,
          capabilities: {
            for (final c in capabilities) PluginCapability.fromWireName(c)!,
          },
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          networkDomains: manifest.permissions.network,
        ),
        hostDispatcher: HostServiceRouter()..addAll(service.hostMembers),
        clock: clock,
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(rt.dispose);
      return (rt: rt, presenter: presenter, clock: clock);
    }

    test('the plugin receives the callback; the deadline is paused while '
        'the sheet is open', () async {
      final r = rig();
      await r.rt.load();
      final result = _settle(r.rt.call('signIn', [null]));
      final callId = r.rt.activeCallId!;
      await r.presenter.waitFor(1);
      final before = r.rt.deadlineOf(callId)!;
      expect(before.isPaused, isTrue);
      r.clock.advance(const Duration(minutes: 10));
      expect(r.rt.activeCallId, callId, reason: 'still waiting for the user');
      r.presenter.finish(
        const SignInSheetCompleted(callbackUrl: '$_callback?code=abc'),
      );
      expect(await result, {
        'ok': {'callbackUrl': '$_callback?code=abc', 'cookies': <Object?>[]},
        'callbackUrl': _callback,
      });
    });

    test(
      'closing the sheet reaches the plugin as auth-required cancelled',
      () async {
        final r = rig();
        await r.rt.load();
        final result = _settle(
          r.rt.call('signIn', [
            <String>['session'],
          ]),
        );
        await r.presenter.waitFor(1);
        expect(r.presenter.requests.single.mode, SignInMode.isolatedWebView);
        r.presenter.finish(const SignInSheetCancelled());
        expect(await result, {'code': 'auth-required', 'reason': 'cancelled'});
      },
    );

    test('at the 15 minute cap the sheet is closed and the call ends as '
        'cancelled, not a fault', () async {
      final r = rig();
      await r.rt.load();
      final result = _settle(r.rt.call('signIn', [null]));
      await r.presenter.waitFor(1);
      r.clock.advance(pluginUserWaitCap - const Duration(seconds: 1));
      expect(r.presenter.closed, 0);
      r.clock.advance(const Duration(seconds: 1));
      expect(await result, isA<PluginCallCancelled>());
      expect(r.presenter.closed, 1);
    });

    test('a plugin without account sees no host.auth (spec: "Sign-in '
        'absent without the account capability")', () async {
      final r = rig(capabilities: ['search']);
      await r.rt.load();
      expect(await r.rt.call('search', const []), {'auth': 'undefined'});
      expect(r.presenter.requests, isEmpty);
    });
  });
}

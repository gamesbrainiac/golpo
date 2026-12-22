// Cases 7 and 8 of the contract abuse tests: markup in plugin text (threat
// T13 of design D12) and script injection during sign-in (T2, T3).
// Entry: `../contract_abuse_test.dart`.
//
// What stays app-layer: rendering (every plugin string goes into a `Text`
// widget, never markup) and the sign-in sheet's navigation policy (no
// script injection, subframe callbacks, navigation off the sign-in
// domains). Those are Flutter code, covered by
// `app/test/features/plugins/sign_in/sign_in_sheet_test.dart`; here the host
// contract they rely on is proven: the text the UI model receives is plain
// and bounded, the sheet request carries the domain gate the sheet
// enforces, and only the requesting plugin's exact callback completes it.
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import 'harness.dart';

// ===========================================================================
// Case 7.

/// Characters plain UI text never holds: C0 and C1 controls, DEL, bidi
/// embeddings, overrides and isolates, marks, line and paragraph
/// separators, and lone surrogates.
final _notPlain = RegExp(
  '[\u0000-\u001F\u007F-\u009F\u200E\u200F\u2028-\u202E\u2066-\u2069]',
);

bool _hasLoneSurrogate(String s) {
  final u = s.codeUnits;
  for (var i = 0; i < u.length; i++) {
    final c = u[i];
    if (c >= 0xD800 && c <= 0xDBFF) {
      if (i + 1 >= u.length || u[i + 1] < 0xDC00 || u[i + 1] > 0xDFFF) {
        return true;
      }
      i++;
    } else if (c >= 0xDC00 && c <= 0xDFFF) {
      return true;
    }
  }
  return false;
}

void _expectPlain(String? text, {required int max}) {
  expect(text, isNotNull);
  expect(text!, isNot(matches(_notPlain)), reason: text);
  expect(_hasLoneSurrogate(text), isFalse, reason: text);
  expect(text.length, lessThanOrEqualTo(max));
}

/// Hostile error texts: the JavaScript string literal and what the plain
/// text must still say (markup is kept as literal characters: it is never
/// parsed, so it cannot become a link, an image or script).
const _messages = <({String name, String js, String keeps})>[
  (
    name: 'HTML and script tags',
    js: r"'<script>alert(1)</script><b>Buy now</b><img src=x onerror=alert(1)>'",
    keeps: '<script>alert(1)</script><b>Buy now</b>',
  ),
  (
    name: 'Markdown links and images',
    js: r"'[Sign in again](https://evil.test/login) ![x](javascript:alert(1))'",
    keeps: '[Sign in again](https://evil.test/login)',
  ),
  (
    name: 'control characters and ANSI escapes',
    js: r"'line1\nline2\r\u0007\u001b[31mred\u0000end\u0085'",
    keeps: 'line1 line2',
  ),
  (
    name: 'bidi overrides and isolates',
    js: r"'Pay \u202E0001\u202C credits \u2066x\u2069 \u200Fnow'",
    keeps: 'credits',
  ),
  (name: 'a lone surrogate', js: r"'bad \uD800 text'", keeps: 'bad'),
];

const _textPlugin = r'''
G['long'] = function () {
  var s = ''; for (var i = 0; i < 5000; i++) s += 'x';
  throw host.PluginError('not-entitled', s, { reason: '<b>not-found</b>' });
};
G['host-error'] = async function () {
  var text = 'none';
  try { await host.storage.get({ not: 'a key' }); } catch (e) {
    text = String(e && e.message) + ' | ' + String(e && e.code) + ' | ' + String(e && e.stack);
  }
  throw host.PluginError('not-entitled', text);
};
S['titles'] = function () {
  var long = ''; for (var i = 0; i < 1000; i++) long += 'y';
  return { items: [
    { id: 't1', title: '<img src=x onerror=alert(1)>\u202E\u0007 Dracula\n[link](https://evil.test)',
      authors: ['<b>Bram</b>\u2066'], availability: 'free' },
    { id: 't2', title: long, authors: ['A'], availability: 'free' },
    { id: 't3', title: '\u200F\u202E\u0007', authors: ['A'], availability: 'free' },
  ] };
};
''';

String _messageCases() {
  final b = StringBuffer(_textPlugin);
  for (var i = 0; i < _messages.length; i++) {
    b.writeln(
      "G['m$i'] = function () { throw host.PluginError('not-entitled', "
      '${_messages[i].js}); };',
    );
  }
  return b.toString();
}

// ===========================================================================
// Case 8.

const _id = 'org.example.store';
const _other = 'org.example.other';
const _cb = 'golpo-open-plugin://callback/$_id';
const _otherCb = 'golpo-open-plugin://callback/$_other';

PluginManifest _manifest(String id) {
  final parsed = parseManifestJson({
    'id': id,
    'name': 'Mock Store',
    'version': '1.0.0',
    'author': {'name': 'Test'},
    'description': 'TEST ONLY',
    'apiVersion': '1.0',
    'capabilities': ['search', 'account'],
    'permissions': {
      'network': ['accounts.example.org', 'api.example.org'],
      'signIn': ['accounts.example.org'],
      'secureStorage': true,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  return (parsed as ManifestParsed).manifest;
}

/// The sheet: records what it was asked to show and answers with [answer].
final class _Sheet implements SignInPresenter {
  _Sheet(this.answer);

  SignInSheetResult Function(SignInSheetRequest) answer;
  final shown = <SignInSheetRequest>[];

  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInWarningChoice.continueToSignIn;

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async {
    shown.add(request);
    return answer(request);
  }
}

/// A registry that records what is registered for whom.
final class _Secrets implements SecretRegistry {
  final _inner = InMemorySecretRegistry();
  final added = <String, List<String>>{};

  @override
  void add(String pluginId, String value) {
    (added[pluginId] ??= []).add(value);
    _inner.add(pluginId, value);
  }

  @override
  void addBytes(String pluginId, List<int> bytes) {
    (added[pluginId] ??= []).add('<bytes>');
    _inner.addBytes(pluginId, bytes);
  }

  @override
  void remove(String pluginId, String value) => _inner.remove(pluginId, value);

  @override
  void removeBytes(String pluginId, List<int> bytes) =>
      _inner.removeBytes(pluginId, bytes);

  @override
  void clearPlugin(String pluginId) => _inner.clearPlugin(pluginId);

  @override
  SecretMatcher matcherFor(String pluginId) => _inner.matcherFor(pluginId);
}

final class _SignInRig {
  _SignInRig()
    : db = LibraryDatabase(NativeDatabase.memory()),
      sheet = _Sheet((_) => const SignInSheetCancelled()) {
    cookies = PluginCookieStore(db, secrets: secrets);
    service = SignInService(
      presenter: sheet,
      manifests: (id) => switch (id) {
        _id => _manifest(_id),
        _other => _manifest(_other),
        _ => null,
      },
      trust: (_) => TrustLevel.firstParty,
      flavour: SignInFlavour.open,
      secrets: secrets,
      cookieStore: cookies,
    );
    addTearDown(db.close);
  }

  final LibraryDatabase db;
  final _Sheet sheet;
  final secrets = _Secrets();
  late final PluginCookieStore cookies;
  late final SignInService service;
  var _requests = 0;

  Future<Object?> open(Object? options, {String pluginId = _id}) => service
      .openSignIn(
        HostRequest(
          pluginId: pluginId,
          callId: 1,
          entryPoint: 'signIn',
          requestId: ++_requests,
          member: 'auth.openSignIn',
          args: List.unmodifiable([options]),
          cancellation: HostCallCancellation(),
        ),
      )
      .then<Object?>((v) => v, onError: (Object e) => e);

  Future<int> cookieCount(String pluginId) => cookies.jarFor(pluginId).count();
}

TypeMatcher<HostCallError> _hostError(String code, String reason) =>
    isA<HostCallError>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.reason, 'reason', reason);

/// What a plugin sees of a refusal: fixed host wording, no URL, no plugin
/// text, no host internals.
void _expectPluginFacing(Object? error) {
  final e = error! as HostCallError;
  expectNoLeak(e.message, what: 'plugin-facing message');
  expect(e.message, isNot(contains('://')));
  expect(e.message, isNot(contains('evil')));
}

void textAndSignInCases(AbuseRig Function() rig) {
  group('T13 case 7: markup in error messages and titles', () {
    late String id;
    setUpAll(() async => id = await rig().install(_messageCases(), 'txt'));

    for (var i = 0; i < _messages.length; i++) {
      final m = _messages[i];
      test(
        'an error message with ${m.name} arrives as bounded plain text',
        () async {
          final e = failureOf(await rig().gateway.getDetails(id, 'm$i'));
          expect(e.code, GatewayErrorCode.notEntitled);
          _expectPlain(e.message, max: maxPluginErrorMessageChars);
          expect(e.message, contains(m.keeps));
          // The same text through the acquire adapter's table.
          final answer = acquireAnswerForGatewayError(e);
          expect(answer, isA<AcquireRejected>());
          _expectPlain(
            (answer as AcquireRejected).message,
            max: maxPluginErrorMessageChars,
          );
        },
      );
    }

    test('a very long message is cut, and a reason outside the vocabulary '
        'is dropped', () async {
      final e = failureOf(await rig().gateway.getDetails(id, 'long'));
      _expectPlain(e.message, max: maxPluginErrorMessageChars);
      expect(e.message!.length, lessThan(5000));
      expect(e.reason, isNull);
    });

    test('a host error a plugin catches and rethrows shows no host '
        'internals', () async {
      final e = failureOf(await rig().gateway.getDetails(id, 'host-error'));
      _expectPlain(e.message, max: maxPluginErrorMessageChars);
      expectNoLeak(e.message, what: 'rethrown host error');
    });

    test('titles and names are plain, bounded text; markup stays literal; '
        'an over-long or empty title drops the item', () async {
      final result = await rig().gateway.search(
        id,
        const PluginSearchQuery(text: 'titles'),
      );
      final items = result.valueOrNull!.items;
      expect([for (final i in items) i.id], ['t1']);
      final t = items.single;
      _expectPlain(t.title, max: ContractLimits.titleMaxLength);
      expect(t.title, startsWith('<img src=x onerror=alert(1)>'));
      expect(t.title, contains('[link](https://evil.test)'));
      for (final a in t.authors) {
        _expectPlain(a, max: ContractLimits.personNameMaxLength);
      }
    });
  });

  group('T2 T3 case 8: script injection attempts during sign-in', () {
    setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

    for (final url in [
      'javascript:alert(document.cookie)',
      'data:text/html,<script>alert(1)</script>',
      'https://evil.test/login',
      'https://accounts.example.org.evil.test/login',
      'https://evil.test/login?next=https://accounts.example.org/',
      'https://accounts.example.org@evil.test/login',
      'http://accounts.example.org/login',
      'https://accounts.example.org:8443/login',
      'https://api.example.org/login',
      'https://xn--ccounts-6ve.example.org/login',
    ]) {
      test('the sheet never opens on $url', () async {
        final s = _SignInRig();
        final error = await s.open({'url': url});
        expect(error, _hostError('plugin-fault', 'sign-in-domain-not-allowed'));
        _expectPluginFacing(error);
        expect(s.sheet.shown, isEmpty);
        expect(s.secrets.added, isEmpty);
      });
    }

    test('the sheet is told the only domains it may show, so an open '
        'redirect inside the page cannot leave them', () async {
      final s = _SignInRig();
      s.sheet.answer = (_) => const SignInSheetCancelled();
      await s.open({
        'url': 'https://accounts.example.org/login?redirect=https://evil.test/',
      });
      final shown = s.sheet.shown.single;
      expect(shown.startUrl.host, 'accounts.example.org');
      expect(shown.domains.allowsHost('accounts.example.org'), isTrue);
      for (final host in [
        'evil.test',
        'api.example.org',
        'accounts.example.org.evil.test',
        'example.org',
      ]) {
        expect(shown.domains.allowsHost(host), isFalse, reason: host);
      }
      expect(shown.callback.url, _cb);
      expect(shown.mode, SignInMode.systemSession);
    });

    for (final (name, callback) in [
      ('a script scheme', 'javascript:alert(1)//$_cb'),
      ('another plugin\'s callback', '$_otherCb?code=stolen&state=s'),
      ('a look-alike plugin id', '$_cb.evil?code=1'),
      ('an extra path that walks to another plugin', '$_cb/../$_other?code=1'),
      ('a trailing slash', '$_cb/?code=1'),
      ('the other flavour\'s scheme', 'golpo-plugin://callback/$_id?code=1'),
      ('an open-redirect shape', 'https://evil.test/?next=$_cb'),
      ('userinfo', 'golpo-open-plugin://evil@callback/$_id?code=1'),
      ('a port', 'golpo-open-plugin://callback:1/$_id?code=1'),
      ('a line break injected in the query', '$_cb?code=a\nSet-Cookie:x=y'),
      ('a space injected in the query', '$_cb?code=a <script>'),
      (
        'percent-encoded id',
        'golpo-open-plugin://callback/org%2Eexample.store',
      ),
    ]) {
      test('a page that navigates to $name yields no token', () async {
        final s = _SignInRig();
        s.sheet.answer = (_) => SignInSheetCompleted(
          callbackUrl: callback,
          cookies: const [
            SignInCapturedCookie(
              host: 'accounts.example.org',
              name: 'session',
              value: 'tok$abuseMarker',
              secure: true,
            ),
          ],
        );
        final error = await s.open({
          'url': 'https://accounts.example.org/login',
          'captureCookies': ['session'],
        });
        expect(error, _hostError('auth-required', 'cancelled'));
        _expectPluginFacing(error);
        expect(s.secrets.added, isEmpty, reason: 'nothing reached a plugin');
        expect(await s.cookieCount(_id), 0);
        expect(await s.cookieCount(_other), 0);
      });
    }

    test('extra parameters, a fragment and a mismatched state on the '
        'plugin\'s own callback go back to that plugin only, unread by the '
        'host', () async {
      // The host does not compare `state`: the plugin made it and must
      // check it (docs/plugins/guides/security.md); the host guarantees
      // only that the callback is this plugin's own address.
      const callback =
          '$_cb?code=c0de&state=NOT-THE-ONE-SENT&code=second&redirect_uri='
          'https://evil.test#access_token=t0k&<script>alert(1)</script>';
      final s = _SignInRig();
      s.sheet.answer = (_) => const SignInSheetCompleted(callbackUrl: callback);
      final result = await s.open({'url': 'https://accounts.example.org/'});
      expect(result, {'callbackUrl': callback, 'cookies': <Object?>[]});
      expect(s.secrets.added.keys, [_id], reason: 'registered for it alone');
      expect(s.secrets.added[_id], containsAll(['c0de', 't0k', callback]));
      expect(await s.cookieCount(_other), 0);
    });

    test('injected page content: cookies of other hosts, unrequested names '
        'and attribute injection never reach the plugin or another '
        'plugin\'s jar', () async {
      final s = _SignInRig();
      s.sheet.answer = (_) => const SignInSheetCompleted(
        callbackUrl: '$_cb?code=1',
        cookies: [
          SignInCapturedCookie(
            host: 'evil.test',
            name: 'session',
            value: 'from-evil',
            secure: true,
          ),
          SignInCapturedCookie(
            host: 'api.example.org',
            name: 'session',
            value: 'not-a-sign-in-domain',
            secure: true,
          ),
          SignInCapturedCookie(
            host: 'accounts.example.org',
            name: 'tracking',
            value: 'unrequested',
            secure: true,
          ),
          SignInCapturedCookie(
            host: 'accounts.example.org',
            name: 'session',
            value: 'a;Domain=evil.test',
            secure: true,
          ),
          SignInCapturedCookie(
            host: 'accounts.example.org',
            name: 'session',
            value: 'good',
            secure: true,
            httpOnly: true,
          ),
        ],
      );
      final result = await s.open({
        'url': 'https://accounts.example.org/',
        'captureCookies': ['session'],
      }) as Map<String, Object?>;
      expect(result['cookies'], [
        {'name': 'session', 'value': 'good', 'domain': 'accounts.example.org'},
      ]);
      expect(await s.cookieCount(_id), 1);
      expect(await s.cookieCount(_other), 0);
      expect(s.secrets.added.keys, [_id]);
      for (final v in ['from-evil', 'not-a-sign-in-domain', 'unrequested']) {
        expect(s.secrets.added[_id], isNot(contains(v)));
      }
    });

    test('a plugin cannot open a sheet that completes for another plugin, '
        'nor reach its jar', () async {
      final s = _SignInRig();
      s.sheet.answer = (request) => SignInSheetCompleted(
        callbackUrl: '${request.callback.url}?code=1',
        cookies: const [
          SignInCapturedCookie(
            host: 'accounts.example.org',
            name: 'session',
            value: 'other-token',
            secure: true,
          ),
        ],
      );
      final result = await s.open({
        'url': 'https://accounts.example.org/',
        'captureCookies': ['session'],
      }, pluginId: _other) as Map<String, Object?>;
      expect(result['callbackUrl'], '$_otherCb?code=1');
      expect(s.sheet.shown.single.pluginId, _other);
      expect(await s.cookieCount(_other), 1);
      expect(await s.cookieCount(_id), 0);
      expect(s.secrets.added.keys, [_other]);
    });

    test('a plugin that is not installed, or without `account`, opens no '
        'sheet', () async {
      final s = _SignInRig();
      final error = await s.open({
        'url': 'https://accounts.example.org/',
      }, pluginId: 'org.example.unknown');
      expect(error, _hostError('plugin-fault', 'unknown-member'));
      _expectPluginFacing(error);
      expect(s.sheet.shown, isEmpty);
    });
  });
}

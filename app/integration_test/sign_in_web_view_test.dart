// The sign-in sheet's isolated web view against a real platform web view
// (task 4.8; design D7). On Android it is the journey "sign-in-web-view" of
// `make e2e-android` (docs/device-tests.md); never `flutter test
// integration_test/...` with a listener's phone attached, which installs over
// and then removes the app of the build's own id.
//
// A store's login page is played by a loopback HTTP server inside the test
// process on the device. A real web view does not trust a test certificate
// authority, and the product never bypasses TLS, so the test does NOT weaken
// the product: it passes its own [_LoopbackPolicy] (defined here, under
// integration_test/, and never compiled into the app) that lets the sheet
// load `http://127.0.0.1:<port>` and read cookies there instead of the
// declared https sign-in domains. Everything else is the product's code: the
// sheet, its controller, the web view configuration (no script channel), the
// navigation delegate, callback interception before the request is sent,
// cookie capture through the app's native store channel (HttpOnly included)
// and the wipe before and after. Android allows the cleartext loopback only
// in debug builds (src/debug/res/xml/network_security_config.xml).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_controller.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_navigation.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_platform_web_view.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_system_session.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _pluginId = 'org.example.store';
const _callback = 'golpo-open-plugin://callback/$_pluginId';

/// The strict policy, except that the loopback test server stands in for
/// the declared https sign-in domain.
final class _LoopbackPolicy implements SignInNavigationPolicy {
  const _LoopbackPolicy(this.origin);

  final Uri origin;

  @override
  SignInNavigationDecision decide(
    SignInSheetRequest request,
    String url, {
    required bool isMainFrame,
  }) {
    final uri = Uri.tryParse(url);
    if (uri != null &&
        uri.scheme == 'http' &&
        uri.host == origin.host &&
        uri.port == origin.port) {
      return const SignInNavigationAllow();
    }
    return SignInNavigationPolicy.strict.decide(
      request,
      url,
      isMainFrame: isMainFrame,
    );
  }

  @override
  List<Uri> cookieOrigins(SignInSheetRequest request) => [origin];

  @override
  SignInDomainBarState domainBar(SignInSheetRequest request, String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      return const SignInDomainBarState.unknown();
    }
    return SignInDomainBarState(
      domain: uri.host,
      host: uri.host,
      secure: uri.scheme == 'https',
      onSignInDomain: uri.host == origin.host,
    );
  }
}

/// The login page: sets an HttpOnly session cookie whose value contains
/// '=', a cookie the plugin did not ask for, then its script tries a
/// custom scheme (refused) and posts the form, whose answer redirects to the
/// callback.
final class _LoginServer {
  late final HttpServer _server;
  final hits = <String>[];

  Uri get origin => Uri.parse('http://127.0.0.1:${_server.port}/');

  Future<void> start({
    String callback = '$_callback?code=c0de&state=st',
  }) async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      // The web view's own favicon fetch is not the page's doing.
      if (request.uri.path != '/favicon.ico') {
        hits.add('${request.method} ${request.uri.path}');
      }
      final res = request.response;
      switch (request.uri.path) {
        case '/login':
          res.headers
            ..contentType = ContentType.html
            ..add('Set-Cookie', 'session=abc==; Path=/; HttpOnly')
            ..add('Set-Cookie', 'tracking=nope; Path=/');
          res.write('''<!doctype html><html><body>
<form method="post" action="/submit"><input name="user" value="u"></form>
<script>
  try { window.location.href = 'intent://evil#Intent;end'; } catch (e) {}
  setTimeout(function () { document.forms[0].submit(); }, 300);
</script></body></html>''');
        case '/submit':
          res
            ..statusCode = HttpStatus.found
            ..headers.set('Location', callback);
        default:
          res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

SignInSheetRequest _request() {
  final parsed = parseManifestJson({
    'id': _pluginId,
    'name': 'Mock Store',
    'version': '1.0.0',
    'author': {'name': 'Test'},
    'description': 'TEST ONLY',
    'apiVersion': '1.0',
    'capabilities': ['account'],
    'permissions': {
      'network': ['accounts.example.org'],
      'signIn': ['accounts.example.org'],
      'secureStorage': false,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  final manifest = (parsed as ManifestParsed).manifest;
  return SignInSheetRequest(
    pluginId: _pluginId,
    pluginName: manifest.name,
    startUrl: Uri.parse('https://accounts.example.org/login'),
    callback: const SignInCallbackAddress(
      _pluginId,
      flavour: SignInFlavour.open,
    ),
    domains: SignInDomains.fromManifest(manifest),
    cookieNames: const ['session'],
  );
}

final class _NoSystemSession implements SystemAuthSession {
  @override
  Future<SystemAuthOutcome> authenticate(Uri url, String callbackScheme) =>
      throw StateError('not used');

  @override
  Future<void> cancel() async {}
}

/// Pumps an app and starts [controller]'s sheet for [request]; the result
/// is recorded in the returned list when the sheet ends.
Future<List<SignInSheetResult>> _show(
  WidgetTester tester,
  SignInSheetController controller,
  SignInSheetRequest request,
  GlobalKey<NavigatorState> navigatorKey,
) async {
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigatorKey,
      theme: GolpoTheme.dark(),
      home: const Scaffold(body: Center(child: Text('Library'))),
    ),
  );
  final box = <SignInSheetResult>[];
  unawaited(
    controller.present(request, close: Completer<void>().future).then(box.add),
  );
  return box;
}

/// Pumps real frames until [done]; fails naming [what] when 45 seconds pass
/// (the assertion after it would only say what was found instead).
Future<void> _pumpUntil(
  WidgetTester tester,
  String what,
  bool Function() done,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 45));
  while (!done()) {
    if (!DateTime.now().isBefore(deadline)) fail('gave up waiting: $what');
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a real web view signs in: the callback is intercepted, only '
      'the named cookie (HttpOnly) is captured, and the store is wiped', (
    tester,
  ) async {
    final server = _LoginServer();
    await server.start();
    addTearDown(server.stop);
    const host = PlatformSignInWebViewHost();
    final base = _request();
    // The sheet starts on the loopback login page.
    final request = SignInSheetRequest(
      pluginId: base.pluginId,
      pluginName: base.pluginName,
      startUrl: server.origin.resolve('/login'),
      callback: base.callback,
      domains: base.domains,
      cookieNames: base.cookieNames,
    );
    final navigatorKey = GlobalKey<NavigatorState>();
    final controller = SignInSheetController(
      navigatorKey: () => navigatorKey,
      systemSession: _NoSystemSession(),
      webViewHost: host,
      policy: _LoopbackPolicy(server.origin),
    );

    final box = await _show(tester, controller, request, navigatorKey);
    await _pumpUntil(
      tester,
      'the sign-in sheet to complete at the callback',
      () => box.isNotEmpty,
    );

    expect(box.single, isA<SignInSheetCompleted>());
    final completed = box.single as SignInSheetCompleted;
    expect(completed.callbackUrl, '$_callback?code=c0de&state=st');
    expect(completed.cookies, hasLength(1));
    expect(completed.cookies.single.name, 'session');
    expect(completed.cookies.single.value, 'abc==');
    expect(
      server.hits,
      ['GET /login', 'POST /submit'],
      reason: 'the refused intent: URL and the callback never reached a server',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(signInSheetKey), findsNothing);
    // Wiped after the sheet: nothing is left for the next one.
    expect(await host.cookies(server.origin, {'session', 'tracking'}), isEmpty);
  });

  testWidgets('the domain bar shows the page; closing the sheet cancels and '
      'wipes', (tester) async {
    final server = _LoginServer();
    // A callback for another plugin never completes the sheet.
    await server.start(
      callback: 'golpo-open-plugin://callback/org.example.other?code=x',
    );
    addTearDown(server.stop);
    const host = PlatformSignInWebViewHost();
    final base = _request();
    final request = SignInSheetRequest(
      pluginId: base.pluginId,
      pluginName: base.pluginName,
      startUrl: server.origin.resolve('/login'),
      callback: base.callback,
      domains: base.domains,
      cookieNames: base.cookieNames,
    );
    final navigatorKey = GlobalKey<NavigatorState>();
    final controller = SignInSheetController(
      navigatorKey: () => navigatorKey,
      systemSession: _NoSystemSession(),
      webViewHost: host,
      policy: _LoopbackPolicy(server.origin),
    );
    final box = await _show(tester, controller, request, navigatorKey);
    await _pumpUntil(
      tester,
      'the page to post its form (POST /submit)',
      () => server.hits.contains('POST /submit'),
    );
    // Give the refused redirect time to arrive; the sheet stays.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(box, isEmpty);
    expect(find.byKey(signInSheetKey), findsOneWidget);
    final barText = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(signInDomainBarKey),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .join(' | ');
    expect(
      find.text('The page could not be loaded.').evaluate().length +
          find.text('127.0.0.1').evaluate().length,
      greaterThan(0),
      reason: 'domain bar: $barText',
    );
    expect(
      find.descendant(
        of: find.byKey(signInDomainBarKey),
        matching: find.text('127.0.0.1'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(signInCloseKey));
    await _pumpUntil(
      tester,
      'the sheet to report that it was cancelled',
      () => box.isNotEmpty,
    );
    expect(box.single, isA<SignInSheetCancelled>());
    // The result arrives when the route pops; its exit animation follows.
    await _pumpUntil(
      tester,
      'the sign-in sheet to leave the screen',
      () => find.byKey(signInSheetKey).evaluate().isEmpty,
    );
    expect(find.byKey(signInSheetKey), findsNothing);
    expect(controller.isShowing, isFalse);
    expect(await host.cookies(server.origin, {'session', 'tracking'}), isEmpty);
  });
}

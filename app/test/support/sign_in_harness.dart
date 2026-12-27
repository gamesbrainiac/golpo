// Shared by the sign-in widget tests (test/features/plugins/sign_in/) and
// the "Sign-in sheet" widget steps: the app's sign-in controller in front of
// the host's real SignInService, with a fake web view and a fake platform
// session in place of the platform views.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_controller.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_system_session.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_web_view.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the fake web content.
const fakeWebContentKey = ValueKey('fake-web-content');

/// One fake web view: what the sheet asked of it, and a way to play the
/// page's part.
final class FakeSignInWebView implements SignInWebView {
  FakeSignInWebView(this.host, this.events);

  final FakeSignInWebViewHost host;
  final SignInWebViewEvents events;
  final history = <String>[];
  final loads = <Uri>[];
  final refused = <String>[];
  bool disposed = false;
  int reloads = 0;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'web content',
    child: const ColoredBox(key: fakeWebContentKey, color: Color(0xFF808080)),
  );

  @override
  Future<void> load(Uri url) async {
    loads.add(url);
    await navigate(url.toString());
  }

  /// The page (or a redirect) asks to go to [url]: the sheet decides; when
  /// allowed the page loads and becomes the current one. Returns whether it
  /// was allowed.
  Future<bool> navigate(String url, {bool isMainFrame = true}) async {
    final ok = await events.onNavigationRequest(url, isMainFrame: isMainFrame);
    if (!ok) {
      refused.add(url);
      return false;
    }
    if (!isMainFrame) return true;
    events
      ..onLoading(true)
      ..onUrlChanged(url);
    history.add(url);
    events
      ..onUrlChanged(url)
      ..onLoading(false);
    return true;
  }

  /// The page's own script changes the URL (`history.pushState`), which no
  /// navigation request reports.
  void pushState(String url) {
    history.add(url);
    events.onUrlChanged(url);
  }

  /// The main frame failed to load.
  void fail() {
    events
      ..onLoading(true)
      ..onLoadFailed();
  }

  @override
  Future<bool> canGoBack() async => history.length > 1;

  @override
  Future<void> goBack() async {
    if (history.length < 2) return;
    history.removeLast();
    events.onUrlChanged(history.last);
  }

  @override
  Future<void> reload() async {
    reloads++;
    if (history.isNotEmpty) await navigate(history.last);
  }

  @override
  Future<String?> currentUrl() async => history.isEmpty ? null : history.last;

  @override
  void dispose() => disposed = true;
}

/// The fake store behind [FakeSignInWebView]s.
final class FakeSignInWebViewHost implements SignInWebViewHost {
  final views = <FakeSignInWebView>[];

  /// Cookies the pages set, by host.
  final jar = <String, List<SignInCapturedCookie>>{};
  int wipes = 0;
  bool wipeFails = false;

  /// Origins whose cookies were read.
  final readOrigins = <Uri>[];

  FakeSignInWebView get view => views.last;

  /// A page on [host] sets a cookie.
  void setCookie(
    String host,
    String name,
    String value, {
    bool httpOnly = false,
  }) => (jar[host] ??= []).add(
    SignInCapturedCookie(
      host: host,
      name: name,
      value: value,
      httpOnly: httpOnly,
      secure: true,
    ),
  );

  @override
  SignInWebView create(SignInWebViewEvents events) {
    final v = FakeSignInWebView(this, events);
    views.add(v);
    return v;
  }

  @override
  Future<void> wipe() async {
    if (wipeFails) throw StateError('wipe failed');
    wipes++;
    jar.clear();
  }

  @override
  Future<List<SignInCapturedCookie>> cookies(
    Uri origin,
    Set<String> names,
  ) async {
    readOrigins.add(origin);
    return [
      for (final c in jar[origin.host] ?? const <SignInCapturedCookie>[])
        if (names.contains(c.name)) c,
    ];
  }
}

/// A fake platform authentication session the test answers.
final class FakeSystemAuthSession implements SystemAuthSession {
  final calls = <(Uri, String)>[];
  Completer<SystemAuthOutcome>? _pending;
  int cancels = 0;

  @override
  Future<SystemAuthOutcome> authenticate(Uri url, String callbackScheme) {
    calls.add((url, callbackScheme));
    final c = Completer<SystemAuthOutcome>();
    _pending = c;
    return c.future;
  }

  void answer(SystemAuthOutcome outcome) => _pending!.complete(outcome);

  @override
  Future<void> cancel() async {
    cancels++;
    final p = _pending;
    if (p != null && !p.isCompleted) p.complete(const SystemAuthCancelled());
  }
}

PluginManifest signInTestManifest({
  String id = 'org.example.store',
  String name = 'Mock Store',
  List<String> signIn = const ['accounts.example.org'],
}) {
  final parsed = parseManifestJson({
    'id': id,
    'name': name,
    'version': '1.0.0',
    'author': {'name': 'Test'},
    'description': 'TEST ONLY',
    'apiVersion': '1.0',
    'capabilities': ['search', 'account'],
    'permissions': {
      'network': [...signIn, 'api.example.org'],
      'signIn': signIn,
      'secureStorage': false,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  return (parsed as ManifestParsed).manifest;
}

/// The "Sign-in sheet" scenario in progress (widget steps); set by "an
/// account plugin {string} with the sign-in domain {string}".
SignInHarness? signInScenario;

/// The plugin of the scenario "Sign-in callback follows the flavour", and the
/// callback address it read.
PluginManifest? callbackScenarioPlugin;
String? callbackScenarioAddress;

/// The domain the page went to in "the sign-in page navigates to the
/// domain {string}".
String? signInScenarioDomain;

/// The app's controller in front of the host's SignInService, in a pumped
/// app.
final class SignInHarness {
  SignInHarness({PluginManifest? manifest, this.trust = TrustLevel.firstParty})
    : manifest = manifest ?? signInTestManifest();

  final PluginManifest manifest;

  /// The plugin's recorded trust level (null: unknown); anything but
  /// first-party gets the unverified-plugin warning before each sheet.
  TrustLevel? trust;

  /// How many times the host asked for the plugin's trust level.
  int trustLookups = 0;
  final navigatorKey = GlobalKey<NavigatorState>();
  final web = FakeSignInWebViewHost();
  final system = FakeSystemAuthSession();
  late final SignInSheetController controller;
  late final SignInService service;
  final cancellation = HostCallCancellation();

  /// The plugin's result (a map) or its error, once the call ended.
  Object? outcome;
  bool get ended => _ended;
  bool _ended = false;

  String get callbackUrl => 'golpo-open-plugin://callback/${manifest.id}';

  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    Size size = const Size(390, 844),
    bool dark = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        signInNavigatorKeyProvider.overrideWithValue(navigatorKey),
        systemAuthSessionProvider.overrideWithValue(system),
        signInWebViewHostProvider.overrideWithValue(web),
      ],
    );
    addTearDown(container.dispose);
    controller = container.read(signInSheetControllerProvider);
    service = SignInService(
      presenter: controller,
      manifests: (id) => id == manifest.id ? manifest : null,
      trust: (id) {
        trustLookups++;
        return id == manifest.id ? trust : null;
      },
      flavour: SignInFlavour.open,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
          debugShowCheckedModeBanner: false,
          builder: (context, page) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: page!,
          ),
          home: const Scaffold(body: Center(child: Text('Library'))),
        ),
      ),
    );
  }

  /// The plugin calls `host.auth.openSignIn({ url, captureCookies })`.
  Future<void> open(
    WidgetTester tester, {
    String url = 'https://accounts.example.org/login',
    List<String>? captureCookies = const ['session'],
  }) async {
    final request = HostRequest(
      pluginId: manifest.id,
      callId: 1,
      entryPoint: 'signIn',
      requestId: 1,
      member: 'auth.openSignIn',
      args: [
        {'url': url, 'captureCookies': ?captureCookies},
      ],
      cancellation: cancellation,
    );
    unawaited(
      service
          .openSignIn(request)
          .then<void>(
            (v) {
              outcome = v;
              _ended = true;
            },
            onError: (Object e) {
              outcome = e;
              _ended = true;
            },
          ),
    );
    await tester.pumpAndSettle();
  }

  /// Lets the call finish after the sheet closed.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10 && !_ended; i++) {
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    await tester.pumpAndSettle();
  }

  /// The cookies the plugin received, as `{name, value, domain}` maps.
  List<Map<Object?, Object?>> get cookies => [
    for (final c in (outcome! as Map)['cookies'] as List) c as Map,
  ];

  /// The text of the domain bar.
  String domainBarText(WidgetTester tester) => tester
      .widgetList<Text>(
        find.descendant(
          of: find.byKey(signInDomainBarKey),
          matching: find.byType(Text),
        ),
      )
      .map((t) => t.data)
      .join(' | ');
}

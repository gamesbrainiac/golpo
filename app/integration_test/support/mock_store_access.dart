// How a journey reaches the repository's mock store (tools/mock-store), the
// real service in a process of its own:
//
//  - [MockStoreFromEmulator]: as a development build does. Nothing is
//    replaced: the emulator's name lookup, port 443, the development CA and
//    the one address that the build of the test copy names
//    (`make e2e-android TARGET=emulator`), the sign-in page in the system's
//    web view and Android's own download engine;
//  - [MockStoreFromHost]: from `flutter test`, where the store listens on some
//    loopback port. Only the way there is replaced: the name lookup and the
//    port. The development rule for the store's name (its CA, its one
//    address) is the product's, so this needs GOLPO_DEV_HOSTS too. The Dart
//    download engine has no such rule and refuses the address; for it the
//    name has a public one. A host has no web view: [_PageOverHttp] is one
//    without a picture.
//
// Every other name is unknown, as it is on an emulator that asks the
// development DNS responder.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_controller.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_web_view.dart';
import 'package:golpo/platform/plugin_bundled/asset_bundled_catalog.dart';
import 'package:golpo/platform/plugin_trust/first_party_keys_loader.dart';
import 'package:golpo/platform/plugin_trust/revocation_list_loader.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart' show publicAddress;
import 'package:webview_flutter/webview_flutter.dart';

import '../e2e/environment.dart';
import 'plugin_world.dart';

/// The store's development name and the plugin it serves.
const mockStoreHost = 'mock-store.golpo.test';
const mockStorePluginId = 'org.golpo.mockstore';
const mockStorePluginLink =
    'https://$mockStoreHost/plugins/$mockStorePluginId.golpo';

/// Set by the wrapper under `app/test/e2e/`, which starts the store.
MockStoreFromHost? mockStoreOnHost;

sealed class MockStoreAccess {
  const MockStoreAccess();

  /// The access this run has; fails when it has none.
  static MockStoreAccess ofThisRun() {
    if (!golpoDevHosts) {
      fail(
        'this build does not trust the mock store: '
        'make e2e-android TARGET=emulator makes one that does',
      );
    }
    if (onTestCopy) return const MockStoreFromEmulator();
    return mockStoreOnHost ?? fail('no mock store was started');
  }

  /// Fills in the store's sign-in page, which is open, and sends it.
  Future<void> signIn(WidgetTester tester, String user, String password);
}

final class MockStoreFromEmulator extends MockStoreAccess {
  const MockStoreFromEmulator();

  /// The page is the system's web view and out of a widget test's reach, so
  /// its fields are filled from outside, as nothing in the app ever does.
  @override
  Future<void> signIn(WidgetTester tester, String user, String password) async {
    final view = find.byType(WebViewWidget);
    await until(tester, 'the web view', () => view.evaluate().isNotEmpty);
    final page = tester.widget<WebViewWidget>(view).platform.params.controller;
    await until(tester, "the store's sign-in page", () async {
      final there = await tester.runAsync(
        () => page.runJavaScriptReturningResult(
          "document.readyState === 'complete' && "
          "document.querySelector('#password') !== null",
        ),
      );
      return '$there' == 'true';
    });
    await tester.runAsync(
      () => page.runJavaScript('''
document.querySelector('#username').value = ${jsonEncode(user)};
document.querySelector('#password').value = ${jsonEncode(password)};
document.querySelector('button.primary').click();
'''),
    );
  }
}

final class MockStoreFromHost extends MockStoreAccess {
  MockStoreFromHost({required this.port, required this.caPem});

  /// Where the store listens on loopback.
  final int port;

  /// The CA that signed its certificate.
  final String caPem;

  late final _pages = _PagesOverHttp(this);

  /// For the Dart download engine, which verifies as the platform does.
  void trustInThisProcess() => SecurityContext.defaultContext
      .setTrustedCertificatesBytes(utf8.encode(caPem));

  late final transferPolicy = SecureTransferPolicy(
    resolver: _Names(publicAddress),
    connector: _ToPort(port),
  );

  DevHostOverrides get _development => DevHostOverrides(
    address: InternetAddress.loopbackIPv4.address,
    caPem: caPem,
  );

  /// The app's plugin host as `buildAppPluginHost` builds it, link installs
  /// and the sign-in sheet, each with this way to the store.
  List<Override> overrides(SecureKeyValueStore secureStore) => [
    pluginHostBuilderProvider.overrideWith((ref) {
      final presenter = ref.watch(signInSheetControllerProvider);
      final features = ref.watch(libraryFeatureRegistryProvider);
      return (database, root) => PluginHost(
        database: database,
        root: root,
        firstPartyKeys: loadFirstPartyKeys,
        revocationList: loadShippedRevocationList,
        catalog: AssetBundledPluginCatalog(productBuild: false),
        secureStore: secureStore,
        signInPresenter: presenter,
        signInFlavour: SignInFlavour.open,
        appVersion: '1.0.0',
        productBuild: false,
        httpClientFor: (allowlist) => SecureHttpClient(
          allowlist: allowlist,
          resolver: _Names(InternetAddress.loopbackIPv4),
          connector: _ToPort(port),
          developmentHosts: true,
          developmentHostsForTesting: _development,
        ),
        library: DriftLibraryRepository(database, features: features),
        storageRoot: ref.read(storageRootProvider).value,
        onProblem: logPluginHostProblem,
      );
    }),
    pluginUrlSourceFactoryProvider.overrideWithValue(
      (url) => UrlPackageSource(
        url.toString(),
        fetcher: PackageFetcher(
          resolver: _Names(InternetAddress.loopbackIPv4),
          connector: _ToPort(port),
          developmentHostsForTesting: _development,
        ),
      ),
    ),
    signInWebViewHostProvider.overrideWithValue(_pages),
  ];

  @override
  Future<void> signIn(WidgetTester tester, String user, String password) async {
    await until(
      tester,
      "the store's sign-in page",
      () => _pages.open?.hasForm ?? false,
    );
    await tester.runAsync(() => _pages.open!.send(user, password));
  }
}

/// Knows the store's name and no other.
final class _Names implements HostResolver {
  _Names(this._store);

  final InternetAddress _store;

  @override
  Future<List<InternetAddress>> lookup(String host) async =>
      host == mockStoreHost
      ? [_store]
      : throw SocketException('no such name here: $host');
}

/// Port 443, as the app asks for, is the store's own port here.
final class _ToPort implements PinnedConnector {
  _ToPort(this._port);

  final int _port;

  @override
  PendingConnection startConnect(InternetAddress address, int port) {
    // (No `expect`: it refuses to run while the test waits for real work.)
    if (port != 443) throw StateError('the app asked for port $port');
    return const SystemPinnedConnector().startConnect(
      InternetAddress.loopbackIPv4,
      _port,
    );
  }
}

final class _PagesOverHttp implements SignInWebViewHost {
  _PagesOverHttp(this._store);

  final MockStoreFromHost _store;

  /// The page of the sheet that is open.
  _PageOverHttp? open;

  @override
  SignInWebView create(SignInWebViewEvents events) =>
      open = _PageOverHttp(_store, events);

  @override
  Future<void> wipe() async => open = null;

  @override
  Future<List<SignInCapturedCookie>> cookies(
    Uri origin,
    Set<String> names,
  ) async => const [];
}

/// The sign-in page as a web view treats it: every address is first put to the
/// sheet, the page's one form is sent as it stands, a redirect is followed.
final class _PageOverHttp implements SignInWebView {
  _PageOverHttp(this._store, this._events);

  final MockStoreFromHost _store;
  final SignInWebViewEvents _events;
  Uri? _url;
  String _html = '';

  bool get hasForm => _html.contains('name="password"');

  @override
  Widget build(BuildContext context) =>
      const Center(child: Text('(no web view on the host)'));

  @override
  Future<void> load(Uri url) => _go(url);

  Future<void> send(String user, String password) {
    String hidden(String pattern) =>
        RegExp(pattern).firstMatch(_html)![1]!.replaceAll('&amp;', '&');
    return _go(
      _url!.resolve(hidden('<form method="post" action="([^"]*)"')),
      form: {
        'username': user,
        'password': password,
        'form_token': hidden('name="form_token" value="([^"]*)"'),
      },
    );
  }

  Future<void> _go(Uri url, {Map<String, String>? form}) async {
    if (!await _events.onNavigationRequest('$url', isMainFrame: true)) return;
    if (url.origin != 'https://$mockStoreHost') {
      throw StateError('the page led to another site: ${url.origin}');
    }
    _events
      ..onUrlChanged('$url')
      ..onLoading(true);
    // The certificate is for `localhost` as well as for the store's name.
    final client = HttpClient(
      context: SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(utf8.encode(_store.caPem)),
    );
    try {
      final request = await client.openUrl(
        form == null ? 'GET' : 'POST',
        url.replace(host: 'localhost', port: _store.port),
      );
      request.followRedirects = false;
      if (form != null) {
        request.headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
        );
        request.write(Uri(queryParameters: form).query);
      }
      final response = await request.close();
      final body = await utf8.decodeStream(response);
      final next = response.headers.value('location');
      if (next != null) return await _go(url.resolve(next));
      _url = url;
      _html = body;
      _events.onLoading(false);
    } finally {
      client.close();
    }
  }

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<void> goBack() async {}

  @override
  Future<void> reload() async {}

  @override
  Future<String?> currentUrl() async => _url?.toString();

  @override
  void dispose() {}
}

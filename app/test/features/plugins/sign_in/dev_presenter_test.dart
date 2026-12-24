// add-reference-plugins task 4.19 (design D9 point 3): in a development
// build (`GOLPO_DEV_HOSTS`) Android always signs in through the isolated
// in-app web view, because a Custom Tab runs in Chrome, which never trusts
// the development CA of the debug network security configuration; iOS and
// every other build keep today's choice (the system session unless cookies
// are requested). `make check` runs this file twice: without the define
// (tools/test.sh, the app suite) and with it (tools/test.sh, the
// development-hosts run), so both halves of every expectation are gated.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_controller.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../../support/sign_in_harness.dart';

SignInSheetRequest _request({List<String> cookies = const []}) {
  final m = signInTestManifest();
  return SignInSheetRequest(
    pluginId: m.id,
    pluginName: m.name,
    startUrl: Uri.parse('https://accounts.example.org/login'),
    callback: SignInCallbackAddress(m.id, flavour: SignInFlavour.open),
    domains: SignInDomains.fromManifest(m),
    cookieNames: cookies,
  );
}

void main() {
  const dev = golpoDevHosts;

  test(
    'the build under test (${dev ? 'GOLPO_DEV_HOSTS=true' : 'no define'})',
    () {
      expect(golpoDevHosts, const bool.fromEnvironment('GOLPO_DEV_HOSTS'));
    },
  );

  group('signInModeFor', () {
    test('Android without cookies: the web view only in a development '
        'build', () {
      expect(
        signInModeFor(_request(), TargetPlatform.android),
        dev ? SignInMode.isolatedWebView : SignInMode.systemSession,
      );
    });

    test('iOS without cookies: always the system session', () {
      expect(
        signInModeFor(_request(), TargetPlatform.iOS),
        SignInMode.systemSession,
      );
    });

    test('with cookies: always the web view, on both platforms', () {
      for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
        expect(
          signInModeFor(_request(cookies: const ['session']), p),
          SignInMode.isolatedWebView,
        );
      }
    });

    test('other platforms keep the request mode', () {
      for (final p in [
        TargetPlatform.macOS,
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.fuchsia,
      ]) {
        expect(signInModeFor(_request(), p), SignInMode.systemSession);
      }
    });
  });

  group('the presenter', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<SignInHarness> openWithoutCookies(
      WidgetTester tester,
      TargetPlatform platform,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      final h = SignInHarness();
      await h.pump(tester);
      await h.open(tester, captureCookies: null);
      return h;
    }

    testWidgets('Android: a sign-in without cookies opens '
        '${dev ? 'the in-app web view' : 'the system session'}', (
      tester,
    ) async {
      final h = await openWithoutCookies(tester, TargetPlatform.android);
      if (dev) {
        expect(h.system.calls, isEmpty);
        expect(find.byKey(signInSheetKey), findsOneWidget);
        expect(h.web.views, hasLength(1));
        expect(h.web.view.history.first, 'https://accounts.example.org/login');
      } else {
        expect(h.system.calls, hasLength(1));
        expect(h.system.calls.single.$1.host, 'accounts.example.org');
        expect(find.byKey(signInSheetKey), findsNothing);
        expect(h.web.views, isEmpty);
      }
      h.cancellation.cancel();
      await h.settle(tester);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iOS: a sign-in without cookies opens the system session in '
        'every build', (tester) async {
      final h = await openWithoutCookies(tester, TargetPlatform.iOS);
      expect(h.system.calls, hasLength(1));
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.web.views, isEmpty);
      h.cancellation.cancel();
      await h.settle(tester);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('a development web-view sign-in completes at the callback '
        'and captures nothing', (tester) async {
      if (!dev) return;
      final h = await openWithoutCookies(tester, TargetPlatform.android);
      h.web.setCookie('accounts.example.org', 'session', 'S1');
      await h.web.view.navigate('${h.callbackUrl}?code=abc&state=xyz');
      await h.settle(tester);
      expect(find.byKey(signInSheetKey), findsNothing);
      final result = h.outcome! as Map;
      expect(result['callbackUrl'], '${h.callbackUrl}?code=abc&state=xyz');
      expect(result['cookies'], isEmpty);
      expect(h.web.wipes, 2);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}

// The sign-in sheet and its controller (task 4.8; plugin-host-api spec,
// "Host-mediated sign-in flow", "Navigation leaves the sign-in domains",
// "Sign-in sheet is accessible"; design D7), in front of the host's real
// SignInService, with a fake web view standing in for the platform view.
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_system_session.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/sign_in_harness.dart';

TypeMatcher<HostCallError> _error(String code, String reason) =>
    isA<HostCallError>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.reason, 'reason', reason);

Future<SignInHarness> _open(
  WidgetTester tester, {
  List<String>? cookies = const ['session'],
  String url = 'https://accounts.example.org/login',
  double textScale = 1,
  Size size = const Size(390, 844),
  bool dark = true,
}) async {
  final h = SignInHarness();
  await h.pump(tester, textScale: textScale, size: size, dark: dark);
  await h.open(tester, url: url, captureCookies: cookies);
  return h;
}

void main() {
  group('opening', () {
    testWidgets('the store is wiped, the start page loads and the domain bar '
        'shows it', (tester) async {
      final h = await _open(tester);
      expect(find.byKey(signInSheetKey), findsOneWidget);
      expect(find.text('Sign in to Mock Store'), findsOneWidget);
      expect(h.web.wipes, 1, reason: 'wiped before the page loads');
      expect(
        h.web.view.loads.single.toString(),
        'https://accounts.example.org/login',
      );
      expect(h.domainBarText(tester), contains('example.org'));
      expect(h.domainBarText(tester), contains('accounts.example.org'));
      expect(h.domainBarText(tester), isNot(contains('Not a sign-in site')));
      expect(find.byIcon(Icons.lock), findsOneWidget);
    });

    testWidgets('the sheet is full height', (tester) async {
      await _open(tester);
      final rect = tester.getRect(find.byKey(signInSheetKey));
      expect(rect.height, greaterThan(844 * 0.9));
    });

    testWidgets('if the store cannot be wiped no sheet opens', (tester) async {
      final h = SignInHarness();
      await h.pump(tester);
      h.web.wipeFails = true;
      await h.open(tester);
      await h.settle(tester);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.web.views, isEmpty);
      expect(h.outcome, _error('auth-required', 'sign-in-unavailable'));
    });

    testWidgets('a URL off the sign-in domains opens nothing', (tester) async {
      final h = await _open(tester, url: 'https://api.example.org/login');
      await h.settle(tester);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.web.wipes, 0);
      expect(h.outcome, _error('plugin-fault', 'sign-in-domain-not-allowed'));
    });
  });

  group('domain bar', () {
    testWidgets('follows navigations, redirects and history changes (spec: '
        '"Navigation leaves the sign-in domains")', (tester) async {
      final h = await _open(tester);
      await h.web.view.navigate('https://login.idp.example.net/oauth');
      await tester.pump();
      expect(h.domainBarText(tester), contains('idp.example.net'));
      expect(h.domainBarText(tester), contains('login.idp.example.net'));
      expect(
        h.domainBarText(tester),
        contains('Not a sign-in site of Mock Store'),
      );
      h.web.view.pushState('https://elsewhere.example/next');
      await tester.pump();
      expect(h.domainBarText(tester), contains('elsewhere.example'));
      await tester.tap(find.byKey(signInBackKey));
      await tester.pump();
      await tester.pump();
      expect(h.domainBarText(tester), contains('idp.example.net'));
    });

    testWidgets('a refused URL the platform reports anyway does not change '
        'the bar (found on Android: a refused custom-scheme redirect)', (
      tester,
    ) async {
      final h = await _open(tester);
      for (final url in [
        'golpo-open-plugin://callback/org.example.other?code=x',
        'http://evil.example/',
        'chrome-error://chromewebdata/',
        'about:blank',
      ]) {
        h.web.view.pushState(url);
        await tester.pump();
        expect(h.domainBarText(tester), contains('accounts.example.org'));
        expect(h.domainBarText(tester), isNot(contains('Not a sign-in')));
      }
    });

    testWidgets('a look-alike Unicode domain is shown in its xn-- form', (
      tester,
    ) async {
      final h = await _open(tester);
      await h.web.view.navigate('https://xn--exmple-cua.org/login');
      await tester.pump();
      expect(h.domainBarText(tester), contains('xn--exmple-cua.org'));
      expect(h.domainBarText(tester), contains('Not a sign-in site'));
    });

    testWidgets('every change of domain is announced; a page on the same '
        'domain is not', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = await _open(tester);
      tester.takeAnnouncements();
      await h.web.view.navigate('https://accounts.example.org/2fa');
      await tester.pump();
      expect(tester.takeAnnouncements(), isEmpty);
      await h.web.view.navigate('https://elsewhere.example/');
      await tester.pump();
      expect(tester.takeAnnouncements().map((a) => a.message), [
        'Page domain elsewhere.example, secure connection, not a sign-in '
            'domain of Mock Store.',
      ]);
      semantics.dispose();
    });
  });

  group('navigation rules', () {
    for (final url in [
      'http://accounts.example.org/login',
      'intent://scan/#Intent;scheme=zxing;end',
      'tel:123',
      'file:///etc/passwd',
      'data:text/html,<h1>x</h1>',
      'javascript:alert(1)',
      'blob:https://accounts.example.org/uuid',
      'market://details?id=x',
      'golpo-open-plugin://callback/org.example.other?code=x',
      'golpo-plugin://callback/org.example.store?code=x',
      'golpo-open-plugin://callback/org.example.store/x?code=x',
      'https://accounts.example.org@evil.example/',
      'https://evil.example\\@accounts.example.org/',
    ]) {
      testWidgets('refuses $url', (tester) async {
        final h = await _open(tester);
        expect(await h.web.view.navigate(url), isFalse);
        await tester.pump();
        expect(find.byKey(signInSheetKey), findsOneWidget);
        expect(h.domainBarText(tester), contains('accounts.example.org'));
        expect(h.ended, isFalse);
      });
    }

    testWidgets('allows https anywhere and blank subframes', (tester) async {
      final h = await _open(tester);
      expect(
        await h.web.view.navigate(
          'https://www.google.com/recaptcha/api2/anchor',
          isMainFrame: false,
        ),
        isTrue,
      );
      expect(
        await h.web.view.navigate('about:blank', isMainFrame: false),
        isTrue,
      );
      expect(await h.web.view.navigate('about:blank'), isFalse);
      expect(await h.web.view.navigate('https://idp.example.net/'), isTrue);
    });

    testWidgets('the callback from a subframe does not complete', (
      tester,
    ) async {
      final h = await _open(tester);
      expect(
        await h.web.view.navigate(
          '${h.callbackUrl}?code=x',
          isMainFrame: false,
        ),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(signInSheetKey), findsOneWidget);
      expect(h.ended, isFalse);
    });
  });

  group('completing', () {
    testWidgets('the callback is intercepted, never loaded, and only the '
        'named cookies of the sign-in domains are returned', (tester) async {
      final h = await _open(tester, cookies: ['session', 'remember']);
      h.web
        ..setCookie(
          'accounts.example.org',
          'session',
          's3ss10n=v',
          httpOnly: true,
        )
        ..setCookie('accounts.example.org', 'remember', 'yes-please')
        ..setCookie('accounts.example.org', 'tracking', 'nope')
        ..setCookie('elsewhere.example', 'session', 'other-site')
        ..setCookie('api.example.org', 'session', 'network-only');
      await h.web.view.navigate('https://elsewhere.example/');
      final loaded = await h.web.view.navigate(
        '${h.callbackUrl}?code=abc&state=s',
      );
      expect(loaded, isFalse, reason: 'the callback is never sent');
      await h.settle(tester);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.outcome, isA<Map<String, Object?>>());
      expect(
        (h.outcome! as Map)['callbackUrl'],
        '${h.callbackUrl}?code=abc&state=s',
      );
      expect(h.cookies, [
        {
          'name': 'session',
          'value': 's3ss10n=v',
          'domain': 'accounts.example.org',
        },
        {
          'name': 'remember',
          'value': 'yes-please',
          'domain': 'accounts.example.org',
        },
      ]);
      expect(h.web.readOrigins.map((o) => o.toString()), [
        'https://accounts.example.org/',
      ]);
      expect(h.web.wipes, 2, reason: 'wiped again after the sheet');
      expect(h.web.jar, isEmpty);
    });

    testWidgets('the system session is used when no cookie is requested', (
      tester,
    ) async {
      final h = await _open(tester, cookies: null);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.web.views, isEmpty);
      final (url, scheme) = h.system.calls.single;
      expect(url.toString(), 'https://accounts.example.org/login');
      expect(scheme, 'golpo-open-plugin');
      h.system.answer(SystemAuthCompleted('${h.callbackUrl}?code=xyz'));
      await h.settle(tester);
      expect(h.outcome, {
        'callbackUrl': '${h.callbackUrl}?code=xyz',
        'cookies': <Object?>[],
      });
    });

    testWidgets('a system session returning another plugin\'s address '
        'gives nothing', (tester) async {
      final h = await _open(tester, cookies: null);
      h.system.answer(
        const SystemAuthCompleted(
          'golpo-open-plugin://callback/org.example.other?code=xyz',
        ),
      );
      await h.settle(tester);
      expect(h.outcome, _error('auth-required', 'cancelled'));
    });

    testWidgets('a system session that fails to start is unavailable', (
      tester,
    ) async {
      final h = await _open(tester, cookies: null);
      h.system.answer(const SystemAuthFailed('NO_BROWSER'));
      await h.settle(tester);
      expect(h.outcome, _error('auth-required', 'sign-in-unavailable'));
    });
  });

  group('closing', () {
    testWidgets('the close button cancels and wipes (spec: "User cancels '
        'sign-in")', (tester) async {
      final h = await _open(tester);
      h.web.setCookie('accounts.example.org', 'session', 'half-done');
      await tester.tap(find.byKey(signInCloseKey));
      await h.settle(tester);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.outcome, _error('auth-required', 'cancelled'));
      expect(h.web.wipes, 2);
      expect(h.web.readOrigins, isEmpty, reason: 'no cookie is read');
    });

    testWidgets('back goes through the page history first, then closes', (
      tester,
    ) async {
      final h = await _open(tester);
      await h.web.view.navigate('https://accounts.example.org/step2');
      await tester.pump();
      final back = tester.widget<IconButton>(find.byKey(signInBackKey));
      expect(back.onPressed, isNotNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(signInSheetKey), findsOneWidget);
      expect(h.web.view.history.last, 'https://accounts.example.org/login');
      await tester.binding.handlePopRoute();
      await h.settle(tester);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.outcome, _error('auth-required', 'cancelled'));
    });

    testWidgets('the host closing the call closes the sheet', (tester) async {
      final h = await _open(tester);
      h.cancellation.cancel();
      await h.settle(tester);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.outcome, _error('auth-required', 'cancelled'));
      expect(h.web.wipes, 2);
      expect(h.controller.isShowing, isFalse);
    });

    testWidgets('the host closing a system session cancels it', (tester) async {
      final h = await _open(tester, cookies: null);
      h.cancellation.cancel();
      await h.settle(tester);
      expect(h.system.cancels, 1);
      expect(h.outcome, _error('auth-required', 'cancelled'));
    });

    testWidgets('the app going to the background keeps the sheet (a 2FA code '
        'from another app)', (tester) async {
      final h = await _open(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(signInSheetKey), findsOneWidget);
      expect(h.ended, isFalse);
    });
  });

  group('load errors', () {
    testWidgets('a failed load shows an error with Try again; nothing is '
        'bypassed', (tester) async {
      final h = await _open(tester);
      h.web.view.fail();
      await tester.pump();
      expect(find.text('The page could not be loaded.'), findsOneWidget);
      await tester.tap(find.byKey(signInRetryKey));
      await tester.pumpAndSettle();
      expect(find.text('The page could not be loaded.'), findsNothing);
      expect(h.web.view.reloads, 1);
      expect(h.ended, isFalse);
    });
  });

  group('accessibility', () {
    testWidgets('announces "Sign in to Mock Store", reads the domain and '
        'labels the close button "Cancel sign-in" (spec: "Sign-in sheet is '
        'accessible")', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = SignInHarness();
      await h.pump(tester);
      await h.open(tester);
      final said = tester.takeAnnouncements().map((a) => a.message).toList();
      expect(said.first, 'Sign in to Mock Store');
      expect(
        tester.getSemantics(find.byKey(signInDomainBarKey)),
        matchesSemantics(
          label:
              'Page domain example.org, site accounts.example.org, secure '
              'connection.',
          isLiveRegion: true,
        ),
      );
      expect(find.bySemanticsLabel('Cancel sign-in'), findsOneWidget);
      final close = tester.getSize(find.byKey(signInCloseKey));
      expect(close.width, greaterThanOrEqualTo(48));
      expect(close.height, greaterThanOrEqualTo(48));
      final header = find.semantics.byFlag(SemanticsFlag.isHeader);
      expect(
        header.evaluate().map((n) => n.label),
        contains('Sign in to Mock Store'),
      );
      semantics.dispose();
    });

    testWidgets('the reading order is close, title, back, domain, page', (
      tester,
    ) async {
      await _open(tester);
      double top(Finder f) => tester.getRect(f).top;
      double left(Finder f) => tester.getRect(f).left;
      expect(
        left(find.byKey(signInCloseKey)),
        lessThan(left(find.text('Sign in to Mock Store'))),
      );
      expect(
        left(find.text('Sign in to Mock Store')),
        lessThan(left(find.byKey(signInBackKey))),
      );
      expect(
        top(find.byKey(signInCloseKey)),
        lessThan(top(find.byKey(signInDomainBarKey))),
      );
      expect(
        top(find.byKey(signInDomainBarKey)),
        lessThan(top(find.byKey(fakeWebContentKey))),
      );
    });

    for (final (name, size) in [
      ('portrait', const Size(390, 844)),
      ('landscape', const Size(844, 390)),
      ('small portrait', const Size(320, 568)),
    ]) {
      for (final dark in [true, false]) {
        testWidgets('at 200% text in $name (${dark ? 'dark' : 'light'}) '
            'nothing overflows, the domain is whole and targets stay 48 dp', (
          tester,
        ) async {
          final h = await _open(tester, textScale: 2, size: size, dark: dark);
          await h.web.view.navigate('https://elsewhere.example/');
          await tester.pump();
          h.web.view.fail();
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text('elsewhere.example'), findsOneWidget);
          for (final key in [signInCloseKey, signInBackKey, signInRetryKey]) {
            final box = tester.getSize(find.byKey(key));
            expect(box.height, greaterThanOrEqualTo(48), reason: '$key');
            expect(box.width, greaterThanOrEqualTo(48), reason: '$key');
          }
        });
      }
    }
  });

  group('one sheet at a time', () {
    testWidgets('a second sign-in while the sheet is open is refused', (
      tester,
    ) async {
      final h = await _open(tester);
      final second = await h.service
          .openSignIn(
            HostRequest(
              pluginId: h.manifest.id,
              callId: 2,
              entryPoint: 'signIn',
              requestId: 2,
              member: 'auth.openSignIn',
              args: const [
                {'url': 'https://accounts.example.org/'},
              ],
              cancellation: HostCallCancellation(),
            ),
          )
          .then<Object?>((v) => v, onError: (Object e) => e);
      expect(second, _error('rate-limited', 'sign-in-busy'));
      expect(find.byKey(signInSheetKey), findsOneWidget);
      expect(h.web.views, hasLength(1));
    });
  });
}

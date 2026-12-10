// The unverified-plugin warning before every sign-in (task 4.21;
// plugin-host-api spec, "Unverified account plugins warn at every sign-in";
// design D7), shown by the app's sign-in controller in front of the host's
// real SignInService, with a fake web view and a fake platform session.
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_system_session.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_warning_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/sign_in_harness.dart';

TypeMatcher<HostCallError> _error(String code, String reason) =>
    isA<HostCallError>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.reason, 'reason', reason);

Future<SignInHarness> _open(
  WidgetTester tester, {
  TrustLevel? trust = TrustLevel.unverified,
  List<String>? cookies = const ['session'],
  String name = 'Mock Store',
  double textScale = 1,
  Size size = const Size(390, 844),
  bool dark = true,
}) async {
  final h = SignInHarness(
    manifest: signInTestManifest(name: name),
    trust: trust,
  );
  await h.pump(tester, textScale: textScale, size: size, dark: dark);
  await h.open(tester, captureCookies: cookies);
  return h;
}

/// Waits out the arm delay, then taps "Continue to sign in".
Future<void> _continue(WidgetTester tester) async {
  await tester.pump(signInWarningArmDelay);
  await tester.tap(find.byKey(signInWarningContinueKey));
  await tester.pumpAndSettle();
}

Future<void> _cancel(WidgetTester tester, SignInHarness h) async {
  await tester.tap(find.byKey(signInWarningCancelKey));
  await h.settle(tester);
}

void main() {
  group('shown before the sign-in page', () {
    testWidgets('names the plugin and the sign-in domain; nothing is loaded '
        'or wiped before "Continue to sign in" (spec: "Warning before '
        'sign-in")', (tester) async {
      final h = await _open(tester);
      expect(find.byKey(signInWarningKey), findsOneWidget);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(find.text(signInWarningTitle), findsOneWidget);
      expect(
        find.textContaining('Golpo has not verified Mock Store.'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'cannot confirm who made this plugin or what it does with your '
          'account',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Mock Store will see the account you sign in to'),
        findsOneWidget,
      );
      expect(find.text('example.org'), findsOneWidget);
      expect(find.text('accounts.example.org'), findsOneWidget);
      expect(find.text(signInWarningContinueLabel), findsOneWidget);
      expect(h.web.views, isEmpty);
      expect(h.web.wipes, 0);
      expect(h.system.calls, isEmpty);
      expect(h.ended, isFalse);

      await _continue(tester);
      expect(find.byKey(signInWarningKey), findsNothing);
      expect(find.byKey(signInSheetKey), findsOneWidget);
      expect(
        h.web.view.loads.single.toString(),
        'https://accounts.example.org/login',
      );
    });

    testWidgets('the whole flow still completes after Continue', (
      tester,
    ) async {
      final h = await _open(tester);
      await _continue(tester);
      h.web.setCookie('accounts.example.org', 'session', 's1');
      await h.web.view.navigate('${h.callbackUrl}?code=abc');
      await h.settle(tester);
      expect((h.outcome! as Map)['callbackUrl'], '${h.callbackUrl}?code=abc');
      expect(h.cookies.single['name'], 'session');
    });

    testWidgets('before the system session too (no cookies requested)', (
      tester,
    ) async {
      final h = await _open(tester, cookies: null);
      expect(find.byKey(signInWarningKey), findsOneWidget);
      expect(h.system.calls, isEmpty);
      await _continue(tester);
      expect(h.system.calls, hasLength(1));
      h.system.answer(SystemAuthCompleted('${h.callbackUrl}?code=abc'));
      await h.settle(tester);
      expect((h.outcome! as Map)['callbackUrl'], '${h.callbackUrl}?code=abc');
    });

    testWidgets('when the trust level is unknown the warning is shown '
        '(fails safe)', (tester) async {
      final h = await _open(tester, trust: null);
      expect(find.byKey(signInWarningKey), findsOneWidget);
      expect(h.trustLookups, 1);
    });

    testWidgets('first-party plugins sign in directly (spec: "First-party '
        'plugins sign in directly")', (tester) async {
      final h = await _open(tester, trust: TrustLevel.firstParty);
      expect(find.byKey(signInWarningKey), findsNothing);
      expect(find.byKey(signInSheetKey), findsOneWidget);
      expect(h.web.view.loads, hasLength(1));
    });

    testWidgets('shown on every sign-in, with no option to skip it', (
      tester,
    ) async {
      final h = await _open(tester);
      await _continue(tester);
      await tester.tap(find.byKey(signInCloseKey));
      await h.settle(tester);
      expect(h.outcome, _error('auth-required', 'cancelled'));
      await h.open(tester);
      expect(find.byKey(signInWarningKey), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('again'), findsNothing);
      expect(h.trustLookups, 2);
    });
  });

  group('declining', () {
    testWidgets('Cancel loads no page and the call rejects with '
        'auth-required reason cancelled (spec: "Warning declined")', (
      tester,
    ) async {
      final h = await _open(tester);
      await _cancel(tester, h);
      expect(find.byKey(signInWarningKey), findsNothing);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.web.views, isEmpty);
      expect(h.web.wipes, 0);
      expect(h.outcome, _error('auth-required', 'cancelled'));
    });

    testWidgets('back closes it like Cancel', (tester) async {
      final h = await _open(tester);
      final navigator = h.navigatorKey.currentState!;
      await navigator.maybePop();
      await h.settle(tester);
      expect(h.web.views, isEmpty);
      expect(h.outcome, _error('auth-required', 'cancelled'));
    });

    testWidgets('the app going to the background closes it', (tester) async {
      final h = await _open(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle(tester);
      expect(find.byKey(signInWarningKey), findsNothing);
      expect(h.web.views, isEmpty);
      expect(h.outcome, _error('auth-required', 'cancelled'));
    });

    testWidgets('when the call ends meanwhile the warning closes and no page '
        'opens', (tester) async {
      final h = await _open(tester);
      h.cancellation.cancel();
      await h.settle(tester);
      expect(find.byKey(signInWarningKey), findsNothing);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.web.views, isEmpty);
      expect(h.outcome, _error('auth-required', 'cancelled'));
    });

    testWidgets('a second sign-in while the warning is open is refused', (
      tester,
    ) async {
      final h = await _open(tester);
      await expectLater(
        h.service.openSignIn(
          HostRequest(
            pluginId: h.manifest.id,
            callId: 2,
            entryPoint: 'signIn',
            requestId: 2,
            member: 'auth.openSignIn',
            args: const [
              {'url': 'https://accounts.example.org/login'},
            ],
            cancellation: HostCallCancellation(),
          ),
        ),
        throwsA(_error('rate-limited', 'sign-in-busy')),
      );
      expect(find.byKey(signInWarningKey), findsOneWidget);
    });
  });

  group('tap-jacking', () {
    testWidgets('"Continue to sign in" does nothing until the arm delay has '
        'passed; Cancel has focus', (tester) async {
      final h = await _open(tester);
      final button = tester.widget<FilledButton>(
        find.byKey(signInWarningContinueKey),
      );
      expect(button.onPressed, isNull);
      await tester.tap(find.byKey(signInWarningContinueKey));
      await tester.pump();
      expect(find.byKey(signInWarningKey), findsOneWidget);
      expect(h.web.views, isEmpty);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(signInWarningCancelKey))
            .autofocus,
        isTrue,
      );
      await tester.pump(signInWarningArmDelay);
      expect(
        tester
            .widget<FilledButton>(find.byKey(signInWarningContinueKey))
            .onPressed,
        isNotNull,
      );
    });
  });

  group('text', () {
    testWidgets('the plugin name is shown without invisible or '
        'direction-changing characters', (tester) async {
      await _open(tester, name: 'Mock\u202E Store\u200B');
      expect(
        find.textContaining('Golpo has not verified Mock Store.'),
        findsOneWidget,
      );
      expect(find.textContaining('\u202E'), findsNothing);
      expect(find.textContaining('\u200B'), findsNothing);
    });

    test('the sentences name the plugin, the registrable domain and the '
        'host', () {
      final m = signInTestManifest();
      final request = SignInSheetRequest(
        pluginId: m.id,
        pluginName: 'Mock Store',
        startUrl: Uri.parse('https://accounts.example.org/login'),
        callback: SignInCallbackAddress(m.id, flavour: SignInFlavour.open),
        domains: SignInDomains.fromManifest(m),
        cookieNames: const [],
      );
      expect(signInWarningDomain(request), 'example.org');
      expect(signInWarningSentences(request), [
        'Golpo has not verified Mock Store. Golpo cannot confirm who made '
            'this plugin or what it does with your account.',
        'Mock Store will see the account you sign in to on example.org '
            '(accounts.example.org).',
        'Continue only if you trust Mock Store.',
      ]);
    });
  });

  group('accessibility', () {
    testWidgets('announces the warning, has a heading and labelled buttons '
        'of at least 48 dp', (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(tester);
      final said = tester.takeAnnouncements().map((a) => a.message).toList();
      expect(said.first, startsWith('Unverified plugin. Golpo has not '));
      expect(said.first, contains('example.org (accounts.example.org)'));
      final header = find.semantics.byFlag(SemanticsFlag.isHeader);
      expect(
        header.evaluate().map((n) => n.label),
        contains(signInWarningTitle),
      );
      expect(find.bySemanticsLabel('Cancel, do not sign in'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Continue to sign in to example.org with Mock Store',
        ),
        findsOneWidget,
      );
      for (final key in [signInWarningCancelKey, signInWarningContinueKey]) {
        final box = tester.getSize(find.byKey(key));
        expect(box.height, greaterThanOrEqualTo(48), reason: '$key');
        expect(box.width, greaterThanOrEqualTo(48), reason: '$key');
      }
      semantics.dispose();
    });

    testWidgets('the reading order is heading, warning, Cancel, Continue', (
      tester,
    ) async {
      await _open(tester);
      double top(Finder f) => tester.getRect(f).top;
      double left(Finder f) => tester.getRect(f).left;
      expect(
        top(find.text(signInWarningTitle)),
        lessThan(top(find.byKey(signInWarningSummaryKey))),
      );
      expect(
        top(find.byKey(signInWarningSummaryKey)),
        lessThan(top(find.byKey(signInWarningCancelKey))),
      );
      expect(
        left(find.byKey(signInWarningCancelKey)),
        lessThan(left(find.byKey(signInWarningContinueKey))),
      );
    });

    for (final (name, size) in [
      ('portrait', const Size(390, 844)),
      ('landscape', const Size(844, 390)),
      ('small portrait', const Size(320, 568)),
    ]) {
      for (final dark in [true, false]) {
        testWidgets('at 200% text in $name (${dark ? 'dark' : 'light'}) '
            'nothing overflows and both buttons stay reachable', (
          tester,
        ) async {
          final h = await _open(tester, textScale: 2, size: size, dark: dark);
          expect(tester.takeException(), isNull);
          expect(find.text('example.org'), findsOneWidget);
          for (final key in [
            signInWarningCancelKey,
            signInWarningContinueKey,
          ]) {
            final box = tester.getSize(find.byKey(key));
            expect(box.height, greaterThanOrEqualTo(48), reason: '$key');
          }
          await _continue(tester);
          expect(find.byKey(signInSheetKey), findsOneWidget);
          expect(h.web.view.loads, hasLength(1));
        });
      }
    }
  });
}

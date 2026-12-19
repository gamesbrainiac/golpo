// The account warnings (task 6.17 of add-plugin-runtime; plugin-management
// spec "Pre-install consent summary" and "Trust levels"; plugin-host-api spec
// "Unverified account plugins warn at every sign-in"): the sign-in domain
// line and the strong unverified-account warning on the consent sheet, and
// the warning sheet shown before each unverified sign-in, with semantics,
// 44 pt targets, 200% text size and goldens. Regenerate the goldens from the
// `app/` directory with:
//   fvm flutter test --update-goldens test/features/plugins/account_warning_test.dart
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_warning_sheet.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../support/device_fixtures.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/sign_in_harness.dart';

const _signInLine = 'Signs in at login.mockstore.test';

void _accountConsent({bool unsigned = true}) {
  pluginScenario.consent
    ..capabilities = ['search', 'account']
    ..network = ['api.mockstore.test', 'cdn.mockstore.test']
    ..signIn = ['login.mockstore.test']
    ..unsigned = unsigned;
}

double _top(WidgetTester tester, Finder f) => tester.getRect(f).top;

Future<SignInHarness> _openWarning(
  WidgetTester tester, {
  double textScale = 1,
  bool dark = true,
}) async {
  final h = SignInHarness(
    manifest: signInTestManifest(name: 'Mock Store'),
    trust: TrustLevel.unverified,
  );
  await h.pump(tester, textScale: textScale, dark: dark);
  await h.open(tester);
  expect(find.byKey(signInWarningKey), findsOneWidget);
  return h;
}

void main() {
  group('consent sheet', () {
    testWidgets('an unverified account plugin shows the sign-in domain, both '
        'warnings and keeps Install off until the risk tick', (tester) async {
      _accountConsent();
      await openConsentSheet(tester);
      await showsInConsent(tester, consentUnverifiedWarning);
      await showsInConsent(tester, consentAccountWarning);
      await showsInConsent(tester, _signInLine);
      await installNeedsTick(tester, consentRiskLabel);
    });

    testWidgets('a first-party account plugin names the sign-in domain '
        'without any warning', (tester) async {
      _accountConsent(unsigned: false);
      await openConsentSheet(tester);
      await showsInConsent(tester, _signInLine);
      expect(find.text(consentUnverifiedWarning), findsNothing);
      expect(find.text(consentAccountWarning), findsNothing);
      expect(find.byKey(consentRiskKey), findsNothing);
    });

    testWidgets('an unverified plugin without account has no account '
        'warning and no sign-in line', (tester) async {
      pluginScenario.consent
        ..capabilities = ['search']
        ..unsigned = true;
      await openConsentSheet(tester);
      expect(find.text(consentUnverifiedWarning), findsOneWidget);
      expect(find.text(consentAccountWarning), findsNothing);
      expect(find.textContaining('Signs in at'), findsNothing);
    });

    testWidgets('the warnings are read as one node each, in order, before '
        'Install', (tester) async {
      final semantics = tester.ensureSemantics();
      _accountConsent();
      await openConsentSheet(tester);
      expect(
        tester.getSemantics(find.text(consentAccountWarning)).label,
        consentAccountWarning,
      );
      expect(
        tester.getSemantics(find.text(consentUnverifiedWarning)).label,
        consentUnverifiedWarning,
      );
      final unverified = _top(tester, find.byKey(consentWarningKey));
      final account = _top(tester, find.byKey(consentAccountWarningKey));
      final install = _top(tester, find.byKey(consentInstallKey));
      expect(unverified, lessThan(account));
      expect(account, lessThan(install));
      semantics.dispose();
    });

    testWidgets('at 200% text size nothing is cut off and the targets are '
        'at least 44 points', (tester) async {
      useDevice(tester, phone, textScale: 2);
      _accountConsent();
      await openConsentSheet(tester);
      expect(tester.takeException(), isNull);
      await showsInConsent(tester, consentAccountWarning);
      await showsInConsent(tester, _signInLine);
      for (final key in [consentInstallKey, consentCancelKey, consentRiskKey]) {
        await tester.ensureVisible(find.byKey(key));
        final box = tester.getSize(find.byKey(key));
        expect(box.height, greaterThanOrEqualTo(44), reason: '$key');
        expect(box.width, greaterThanOrEqualTo(44), reason: '$key');
      }
    });

    testWidgets(
      'golden: the unverified account consent sheet at 200%',
      tags: ['golden'],
      (tester) async {
        useDevice(tester, phone, textScale: 2);
        _accountConsent();
        await openConsentSheet(tester);
        await expectLater(
          find.byKey(consentSheetKey),
          matchesGoldenFile('goldens/account_warning_consent_200.png'),
        );
      },
    );
  });

  group('sign-in warning sheet', () {
    testWidgets('is shown before every sign-in, not only the first', (
      tester,
    ) async {
      final h = await _openWarning(tester);
      await tester.pump(signInWarningArmDelay);
      await tester.tap(find.byKey(signInWarningContinueKey));
      await tester.pumpAndSettle();
      expect(find.byKey(signInSheetKey), findsOneWidget);
      await h.web.view.navigate('${h.callbackUrl}?code=abc');
      await h.settle(tester);
      expect(h.ended, isTrue);

      await h.open(tester);
      expect(find.byKey(signInWarningKey), findsOneWidget);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.web.views, hasLength(1));
    });

    testWidgets('Cancel starts no sign-in', (tester) async {
      final h = await _openWarning(tester);
      await tester.tap(find.byKey(signInWarningCancelKey));
      await h.settle(tester);
      expect(find.byKey(signInWarningKey), findsNothing);
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(h.web.views, isEmpty);
      expect(h.system.calls, isEmpty);
    });

    testWidgets('names the plugin and the domain, with Cancel before '
        'Continue in the reading order', (tester) async {
      final semantics = tester.ensureSemantics();
      await _openWarning(tester);
      expect(find.text(signInWarningTitle), findsOneWidget);
      expect(find.text('example.org'), findsOneWidget);
      expect(find.textContaining('Mock Store'), findsWidgets);
      expect(find.bySemanticsLabel('Cancel, do not sign in'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Continue to sign in to example.org with Mock Store',
        ),
        findsOneWidget,
      );
      final headers = find.semantics
          .byFlag(SemanticsFlag.isHeader)
          .evaluate()
          .map((n) => n.label);
      expect(headers, contains(signInWarningTitle));
      expect(
        _top(tester, find.text(signInWarningTitle)),
        lessThan(_top(tester, find.byKey(signInWarningSummaryKey))),
      );
      expect(
        tester.getRect(find.byKey(signInWarningCancelKey)).left,
        lessThan(tester.getRect(find.byKey(signInWarningContinueKey)).left),
      );
      semantics.dispose();
    });

    testWidgets('both buttons are at least 44 points at 200% text size '
        'without overflow', (tester) async {
      await _openWarning(tester, textScale: 2);
      expect(tester.takeException(), isNull);
      for (final key in [signInWarningCancelKey, signInWarningContinueKey]) {
        final box = tester.getSize(find.byKey(key));
        expect(box.height, greaterThanOrEqualTo(44), reason: '$key');
        expect(box.width, greaterThanOrEqualTo(44), reason: '$key');
      }
    });

    for (final dark in [true, false]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets(
        'golden: the warning sheet at 200% ($mode)',
        tags: ['golden'],
        (tester) async {
          await _openWarning(tester, textScale: 2, dark: dark);
          await expectLater(
            find.byKey(signInWarningKey),
            matchesGoldenFile('goldens/account_warning_sign_in_200_$mode.png'),
          );
        },
      );
    }
  });
}

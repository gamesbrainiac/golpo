// The "Keys you can enter" section of the install consent sheet and the update
// permission-diff sheet (plugin-management spec, "Consent and removal cover
// secret settings"): each secret setting's label, never a value.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_parts.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/update/permission_diff_sheet.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const _torbox = 'TorBox API key';
const _premiumize = 'Premiumize API key';

Map<String, Object?> _json({
  String apiVersion = '1.1',
  List<String> network = const ['api.mockstore.test'],
  List<Map<String, Object?>> settings = const [],
}) => {
  'id': 'org.example.store',
  'name': 'Mock Store',
  'version': '1.2.0',
  'author': {'name': 'Example Author'},
  'description': 'Finds audiobooks.',
  'apiVersion': apiVersion,
  'capabilities': ['search'],
  'permissions': {'network': network, 'secureStorage': true},
  'settings': settings,
  'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
};

Map<String, Object?> _secret(String key, String label) => {
  'key': key,
  'label': label,
  'type': 'secret',
  'default': '',
};

PluginManifest _manifest(Map<String, Object?> json) {
  final parsed = PluginManifest.fromJson(json);
  return switch (parsed) {
    ManifestParsed(:final manifest) => manifest,
    _ => fail('manifest refused: $parsed'),
  };
}

ConsentRequest _install(Map<String, Object?> json) => ConsentRequest.of(
  manifest: _manifest(json),
  trust: TrustLevel.firstParty,
  signer: null,
  source: PackageBytesSource(const [], name: 'store.golpo'),
);

ConsentRequest _update(
  Map<String, Object?> before,
  Map<String, Object?> after, {
  AnyWebsiteAfterUpdate anyWebsite = AnyWebsiteAfterUpdate.notChosen,
  bool fullConsent = false,
}) {
  final beforeManifest = _manifest(before);
  final afterManifest = _manifest(after);
  return ConsentRequest.forUpdate(
    manifest: afterManifest,
    trust: TrustLevel.firstParty,
    signer: null,
    source: PackageBytesSource(const [], name: 'store.golpo'),
    update: UpdateConsentDetails(
      installedVersion: beforeManifest.version.toString(),
      diff: PermissionDiff.between(
        before: beforeManifest,
        after: afterManifest,
        trustBefore: TrustLevel.firstParty,
        trustAfter: TrustLevel.firstParty,
        signerBefore: null,
        signerAfter: null,
      ),
      fullConsent: fullConsent,
      anyWebsite: anyWebsite,
    ),
  );
}

Future<void> _pumpSheet(
  WidgetTester tester,
  Widget sheet, {
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: GolpoTheme.light(),
      debugShowCheckedModeBanner: false,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: page!,
      ),
      home: Scaffold(body: sheet),
    ),
  );
  // The sheets arm Install after a delay; let it pass so no timer is left.
  await tester.pump(consentArmDelay);
}

Future<void> _pumpInstall(
  WidgetTester tester,
  ConsentRequest request, {
  double textScale = 1,
  Size size = const Size(390, 844),
}) => _pumpSheet(
  tester,
  ConsentSheet(request: request, onAccept: () {}),
  textScale: textScale,
  size: size,
);

Map<String, Object?> _withKeys() => _json(
  settings: [
    _secret('torboxApiKey', _torbox),
    _secret('premiumizeApiKey', _premiumize),
  ],
);

void main() {
  group('install consent sheet', () {
    testWidgets('lists the labels under the heading, with the storage line', (
      tester,
    ) async {
      await _pumpInstall(tester, _install(_withKeys()));
      final heading = find.text(consentKeysHeading);
      expect(heading, findsOneWidget);
      final headingTop = tester.getTopLeft(heading).dy;
      for (final label in [_torbox, _premiumize]) {
        final finder = find.text(label);
        expect(finder, findsOneWidget, reason: label);
        expect(tester.getTopLeft(finder).dy, greaterThan(headingTop));
      }
      expect(find.text(consentKeysStorageLine), findsOneWidget);
      expect(find.byKey(consentKeysKey), findsOneWidget);
    });

    testWidgets('no section when the plugin declares no secret setting', (
      tester,
    ) async {
      await _pumpInstall(tester, _install(_json()));
      expect(find.text(consentKeysHeading), findsNothing);
      expect(find.byKey(consentKeysKey), findsNothing);
      expect(find.text(consentKeysStorageLine), findsNothing);
    });

    testWidgets('a label is plain text, not markup', (tester) async {
      await _pumpInstall(
        tester,
        _install(
          _json(settings: [_secret('k', '**Bold** [link](https://x.test)')]),
        ),
      );
      expect(find.text('**Bold** [link](https://x.test)'), findsOneWidget);
    });

    testWidgets('at 200% text size the keys are shown without overflow', (
      tester,
    ) async {
      await _pumpInstall(
        tester,
        _install(_withKeys()),
        textScale: 2,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
      final label = find.text(_premiumize);
      await tester.ensureVisible(label);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text(consentKeysStorageLine), findsOneWidget);
    });

    testWidgets('screen reader: heading is a header, each label one node', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpInstall(tester, _install(_withKeys()));
      final headingNode = tester.getSemantics(find.text(consentKeysHeading));
      expect(headingNode.flagsCollection.isHeader, isTrue);
      expect(
        tester.getSemantics(find.text(_torbox)),
        matchesSemantics(label: _torbox, isButton: false),
      );
      handle.dispose();
    });

    testWidgets(
      'golden: the consent sheet with keys at 200%',
      tags: ['golden'],
      (tester) async {
        await _pumpInstall(
          tester,
          _install(_withKeys()),
          textScale: 2,
          size: const Size(390, 844),
        );
        await expectLater(
          find.byKey(consentSheetKey),
          matchesGoldenFile('goldens/consent_secret_keys_200.png'),
        );
      },
    );
  });

  group('update permission-diff sheet', () {
    testWidgets('an update that adds a secret setting lists its label', (
      tester,
    ) async {
      final request = _update(_json(), _withKeys());
      await _pumpSheet(
        tester,
        PermissionDiffSheet(request: request, onAccept: () {}),
      );
      expect(find.text(consentKeysHeading), findsOneWidget);
      expect(find.text(_torbox), findsOneWidget);
      expect(find.text(_premiumize), findsOneWidget);
      // A new key is a change, so the "no new access" line does not show.
      expect(find.text(diffNothingNewLine), findsNothing);
    });

    // The choice of any website (allow-any-host D12): the listed websites
    // are not where a key may go while it stays.
    for (final (anyWebsite, line, ends) in [
      (AnyWebsiteAfterUpdate.notChosen, consentKeysStorageLine, false),
      (AnyWebsiteAfterUpdate.stays, consentKeysAnyWebsiteLine, false),
      (AnyWebsiteAfterUpdate.ends, consentKeysStorageLine, true),
    ]) {
      testWidgets('the choice of any website, ${anyWebsite.name}: what is said '
          'about keys and the choice', (tester) async {
        for (final full in [false, true]) {
          final request = _update(
            _json(),
            _withKeys(),
            anyWebsite: anyWebsite,
            fullConsent: full,
          );
          // The full screen is for an update that ends the choice.
          if (full && anyWebsite == AnyWebsiteAfterUpdate.stays) continue;
          await _pumpSheet(
            tester,
            full
                ? ConsentSheet(
                    key: UniqueKey(),
                    request: request,
                    onAccept: () {},
                  )
                : PermissionDiffSheet(request: request, onAccept: () {}),
          );
          expect(find.text(line), findsOneWidget);
          expect(
            find.text(
              'After this update, you need to allow any website again.',
            ),
            ends ? findsOneWidget : findsNothing,
          );
        }
      });
    }

    testWidgets('an update with no secret setting shows no keys section', (
      tester,
    ) async {
      final request = _update(_json(), _json());
      await _pumpSheet(
        tester,
        PermissionDiffSheet(request: request, onAccept: () {}),
      );
      expect(find.text(consentKeysHeading), findsNothing);
      expect(find.text(diffNothingNewLine), findsOneWidget);
    });
  });
}

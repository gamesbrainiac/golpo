// The update permission-diff sheet (task 6.9 of add-plugin-runtime; spec
// "Updates with permission re-consent"): what is added, removed and
// unchanged, who is announced first, and how the sheet is chosen.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_parts.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/progress_sync_visibility.dart';
import 'package:golpo/features/plugins/update/permission_diff_sheet.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const _openKey = ValueKey('open-diff');

class _Source implements InstallSource {
  @override
  InstallSourceKind get kind => InstallSourceKind.file;
  @override
  String get origin => 'store.golpo';
  @override
  Stream<List<int>> open() => const Stream.empty();
}

PluginManifest _manifest({
  required String version,
  List<String> capabilities = const ['search'],
  List<String> network = const ['api.mockstore.test'],
  List<String> signIn = const [],
  bool secureStorage = false,
  String apiVersion = '1.0',
}) {
  final parsed = PluginManifest.fromJson({
    'id': 'org.example.store',
    'name': 'Mock Store',
    'version': version,
    'author': {'name': 'Example Author'},
    'description': 'Finds audiobooks.',
    'apiVersion': apiVersion,
    'capabilities': capabilities,
    'permissions': {
      'network': network,
      if (signIn.isNotEmpty) 'signIn': signIn,
      'secureStorage': secureStorage,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  return switch (parsed) {
    ManifestParsed(:final manifest) => manifest,
    _ => fail('manifest refused: $parsed'),
  };
}

ConsentRequest _update({
  PluginManifest? before,
  PluginManifest? after,
  TrustLevel trustBefore = TrustLevel.unverified,
  TrustLevel trustAfter = TrustLevel.unverified,
  bool fullConsent = false,
}) {
  final b = before ?? _manifest(version: '1.0.0');
  final a =
      after ??
      _manifest(
        version: '1.1.0',
        network: const ['api.mockstore.test', 'analytics.example.com'],
      );
  return ConsentRequest.forUpdate(
    manifest: a,
    trust: trustAfter,
    signer: null,
    source: _Source(),
    update: UpdateConsentDetails(
      installedVersion: b.version.toString(),
      diff: PermissionDiff.between(
        before: b,
        after: a,
        trustBefore: trustBefore,
        trustAfter: trustAfter,
        signerBefore: null,
        signerAfter: null,
      ),
      fullConsent: fullConsent,
    ),
  );
}

Future<List<ConsentDecision>> _pump(
  WidgetTester tester,
  ConsentRequest request, {
  double textScale = 1,
  Size size = const Size(390, 844),
  bool dark = true,
  bool showProgressSync = progressSyncAvailable,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final decisions = <ConsentDecision>[];
  final key = GlobalKey<NavigatorState>();
  final controller = ConsentSheetController(
    navigatorKey: () => key,
    showProgressSync: showProgressSync,
  );
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: key,
      theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
      debugShowCheckedModeBanner: false,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: page!,
      ),
      home: Scaffold(
        body: Center(
          child: TextButton(
            key: _openKey,
            onPressed: () async =>
                decisions.add(await controller.present(request)),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(_openKey));
  await tester.pumpAndSettle();
  await tester.pump(consentArmDelay);
  await tester.pumpAndSettle();
  return decisions;
}

bool _enabled(WidgetTester tester, Key key) =>
    tester.widget<ButtonStyleButton>(find.byKey(key)).onPressed != null;

void main() {
  group('any website', () {
    PluginManifest manifest(
      String version,
      List<String> network, {
      bool storage = false,
    }) => _manifest(
      version: version,
      network: network,
      secureStorage: storage,
      apiVersion: '1.3',
    );
    Finder warning(String text) => find.descendant(
      of: find.byKey(consentAnyWebsiteKey),
      matching: find.text(text),
    );

    for (final storage in [false, true]) {
      testWidgets('added: warned about first, keys named: $storage', (
        tester,
      ) async {
        final decisions = await _pump(
          tester,
          _update(
            before: manifest('1.0.0', ['api.mockstore.test'], storage: storage),
            after: manifest('1.1.0', [
              'api.mockstore.test',
              '*',
              'new.example.com',
            ], storage: storage),
          ),
        );
        expect(warning('New: can contact any website'), findsOneWidget);
        expect(
          warning(
            storage
                ? "This plugin isn't limited to a list of websites. It can "
                      'send what you type into it, including keys you enter, '
                      'to any site.'
                : "This plugin isn't limited to a list of websites. It can "
                      'send what you type into it to any site.',
          ),
          findsOneWidget,
        );
        expect(find.text('New: can contact new.example.com'), findsOneWidget);
        expect(find.textContaining('*'), findsNothing);
        await tester.tap(find.byKey(diffUpdateKey));
        await tester.pumpAndSettle();
        expect(decisions, [ConsentDecision.accept]);
      });
    }

    // The exact words of the LibriVox update that adds any-website access for
    // the links of TorBox and Premiumize (NET-102).
    testWidgets('the LibriVox update says what is new', (tester) async {
      PluginManifest librivox(String version, {required bool anyWebsite}) {
        final json = jsonDecode(
          File('../plugins/org.golpo.librivox/manifest.json')
              .readAsStringSync(),
        ) as Map<String, Object?>;
        json['version'] = version;
        final permissions = json['permissions']! as Map<String, Object?>;
        final network = permissions['network']! as List<Object?>;
        expect(network, contains('*'));
        if (!anyWebsite) network.remove('*');
        return (PluginManifest.fromJson(json) as ManifestParsed).manifest;
      }

      final decisions = await _pump(
        tester,
        _update(
          before: librivox('0.2.7', anyWebsite: false),
          after: librivox('0.2.8', anyWebsite: true),
          trustBefore: TrustLevel.firstParty,
          trustAfter: TrustLevel.firstParty,
        ),
        size: const Size(390, 1400),
      );
      final texts = [
        for (final t in tester.widgetList<Text>(
          find.descendant(
            of: find.byKey(diffSheetKey),
            matching: find.byType(Text),
          ),
        ))
          t.data,
      ];
      expect(texts, [
        'Update LibriVox to 0.2.8?',
        'From version 0.2.7 to version 0.2.8',
        'New access',
        'New: can contact any website',
        "This plugin isn't limited to a list of websites. It can send what you "
            'type into it, including keys you enter, to any site.',
        'Keys you can enter',
        'TorBox API key',
        'Premiumize API key',
        "Stored in this device's keychain. Sent only by the plugin, which can "
            'contact any website.',
        'Stays the same (15)',
        'Cancel',
        'Update',
      ]);
      await tester.tap(find.byKey(diffUpdateKey));
      await tester.pumpAndSettle();
      expect(decisions, [ConsentDecision.accept]);
    });

    testWidgets('removed and unchanged use the same words', (tester) async {
      await _pump(
        tester,
        _update(
          before: manifest('1.0.0', ['*']),
          after: manifest('1.1.0', ['api.mockstore.test']),
        ),
      );
      expect(find.text('Removed: can contact any website'), findsOneWidget);
      expect(find.byKey(consentAnyWebsiteKey), findsNothing);
      await tester.tap(find.byKey(diffCancelKey));
      await tester.pumpAndSettle();
    });
  });

  group('progress sync on an update', () {
    const line =
        'New: Progress sync: save your listening progress with its service';

    testWidgets('an update that only adds it asks for nothing new', (
      tester,
    ) async {
      await _pump(
        tester,
        _update(
          after: _manifest(
            version: '1.1.0',
            capabilities: const ['search', 'progress-sync'],
          ),
        ),
      );
      expect(find.byKey(diffSheetKey), findsOneWidget);
      expect(find.text(line), findsNothing);
      expect(find.textContaining('save your listening progress'), findsNothing);
      expect(find.byKey(diffAddedKey), findsNothing);
      expect(find.text(diffNothingNewLine), findsOneWidget);
    });

    testWidgets('beside other new access, only the other access is listed', (
      tester,
    ) async {
      await _pump(
        tester,
        _update(
          after: _manifest(
            version: '1.1.0',
            capabilities: const ['search', 'account', 'progress-sync'],
          ),
        ),
      );
      expect(
        find.text(
          'New: Sign in to your account and use credits with your confirmation',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('save your listening progress'), findsNothing);
    });

    testWidgets('the line comes back when the app shows progress sync', (
      tester,
    ) async {
      await _pump(
        tester,
        _update(
          after: _manifest(
            version: '1.1.0',
            capabilities: const ['search', 'progress-sync'],
          ),
        ),
        showProgressSync: true,
      );
      expect(find.text(line), findsOneWidget);
      expect(find.text(diffNothingNewLine), findsNothing);
    });
  });

  testWidgets('shows what is new, the title and the versions', (tester) async {
    await _pump(tester, _update());
    expect(find.byKey(diffSheetKey), findsOneWidget);
    expect(find.byKey(consentSheetKey), findsNothing);
    expect(find.text('Update Mock Store to 1.1.0?'), findsOneWidget);
    expect(find.text('From version 1.0.0 to version 1.1.0'), findsOneWidget);
    expect(find.text(diffAddedHeading), findsOneWidget);
    expect(find.text('New: can contact analytics.example.com'), findsOneWidget);
    expect(find.text(diffRemovedHeading), findsNothing);
  });

  testWidgets('added permissions come before the Update button', (
    tester,
  ) async {
    await _pump(tester, _update());
    final added = tester.getTopLeft(
      find.text('New: can contact analytics.example.com'),
    );
    final update = tester.getTopLeft(find.byKey(diffUpdateKey));
    expect(added.dy, lessThan(update.dy));
    // And in the semantics traversal.
    final handle = tester.ensureSemantics();
    final order = <String>[];
    void walk(SemanticsNode n) {
      order.add(n.label);
      n.visitChildren((c) {
        walk(c);
        return true;
      });
    }

    walk(tester.getSemantics(find.byKey(diffSheetKey)));
    final newIndex = order.indexWhere((l) => l.contains('New: can contact'));
    final updateIndex = order.indexWhere((l) => l == 'Update Mock Store');
    expect(newIndex, isNonNegative);
    expect(updateIndex, greaterThan(newIndex));
    handle.dispose();
  });

  testWidgets('capabilities, sign-in and secure storage are listed as new', (
    tester,
  ) async {
    await _pump(
      tester,
      _update(
        after: _manifest(
          version: '1.1.0',
          capabilities: const ['search', 'account'],
          signIn: const ['login.mockstore.test'],
          secureStorage: true,
        ),
      ),
    );
    for (final text in [
      'New: Sign in to your account and use credits with your confirmation',
      'New: Signs in at login.mockstore.test',
      'New: Stores sign-in tokens securely on this device',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('removed access is listed and the unchanged part is collapsed', (
    tester,
  ) async {
    await _pump(
      tester,
      _update(
        before: _manifest(
          version: '1.0.0',
          capabilities: const ['search', 'texts'],
          network: const ['api.mockstore.test', 'old.mockstore.test'],
        ),
        after: _manifest(
          version: '1.1.0',
          capabilities: const ['search', 'account'],
          network: const ['api.mockstore.test'],
        ),
      ),
    );
    expect(find.text(diffRemovedHeading), findsOneWidget);
    expect(
      find.text('Removed: can contact old.mockstore.test'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Removed: Texts: find and download ebooks to read alongside audiobooks',
      ),
      findsOneWidget,
    );
    // Unchanged lines stay hidden until opened.
    expect(find.text('Search its catalogue'), findsNothing);
    await tester.tap(find.text('Stays the same (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Search its catalogue'), findsOneWidget);
    expect(find.text('api.mockstore.test'), findsOneWidget);
    // What was added never appears among the unchanged ones.
    expect(
      find.text(
        'Sign in to your account and use credits with your confirmation',
      ),
      findsNothing,
    );
  });

  testWidgets('a widened wildcard is new and explained', (tester) async {
    await _pump(
      tester,
      _update(
        after: _manifest(version: '1.1.0', network: const ['*.mockstore.test']),
      ),
    );
    expect(
      find.textContaining('New: can contact *.mockstore.test. Any subdomain'),
      findsOneWidget,
    );
  });

  testWidgets('Update is armed after the delay and accepts', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final decisions = await _pump(tester, _update());
    expect(_enabled(tester, diffUpdateKey), isTrue);
    await tester.tap(find.byKey(diffUpdateKey));
    await tester.pumpAndSettle();
    expect(decisions, [ConsentDecision.accept]);
  });

  testWidgets('Cancel declines', (tester) async {
    final decisions = await _pump(tester, _update());
    await tester.tap(find.byKey(diffCancelKey));
    await tester.pumpAndSettle();
    expect(decisions, [ConsentDecision.decline]);
  });

  testWidgets('the barrier declines', (tester) async {
    final decisions = await _pump(tester, _update());
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(decisions, [ConsentDecision.decline]);
  });

  testWidgets('a lowered trust level needs the risk tick', (tester) async {
    final decisions = await _pump(
      tester,
      _update(
        trustBefore: TrustLevel.firstParty,
        after: _manifest(version: '1.1.0'),
      ),
    );
    expect(find.text(diffTrustLoweredWarning), findsOneWidget);
    expect(_enabled(tester, diffUpdateKey), isFalse);
    await tester.ensureVisible(find.byKey(diffRiskKey));
    await tester.tap(find.byKey(diffRiskKey));
    await tester.pumpAndSettle();
    expect(_enabled(tester, diffUpdateKey), isTrue);
    await tester.tap(find.byKey(diffUpdateKey));
    await tester.pumpAndSettle();
    expect(decisions, [ConsentDecision.accept]);
  });

  testWidgets('an update that needs full consent shows the full sheet', (
    tester,
  ) async {
    await _pump(tester, _update(fullConsent: true));
    expect(find.byKey(consentSheetKey), findsOneWidget);
    expect(find.byKey(diffSheetKey), findsNothing);
  });

  testWidgets('each line is one semantics node', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _update());
    final node = tester.getSemantics(
      find.text('New: can contact analytics.example.com'),
    );
    expect(node.label, 'New: can contact analytics.example.com');
    handle.dispose();
  });

  for (final dark in [true, false]) {
    testWidgets('320 px wide at 2x text scale, ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await _pump(
        tester,
        _update(
          before: _manifest(
            version: '1.0.0',
            network: const ['api.mockstore.test', 'old.mockstore.test'],
          ),
          after: _manifest(
            version: '1.1.0',
            capabilities: const ['search', 'account'],
            network: const ['api.mockstore.test', 'analytics.example.com'],
            signIn: const ['login.mockstore.test'],
            secureStorage: true,
          ),
        ),
        textScale: 2,
        size: const Size(320, 640),
        dark: dark,
      );
      expect(tester.takeException(), isNull);
      for (final key in [diffUpdateKey, diffCancelKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.height, greaterThanOrEqualTo(48));
        expect(size.width, greaterThanOrEqualTo(48));
      }
    });
  }
}

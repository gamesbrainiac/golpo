@Timeout(Duration(seconds: 30))
library;

import 'dart:math';

import 'package:flutter/rendering.dart' show SemanticsFlag;
import 'package:flutter/semantics.dart' show SemanticsHandle;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/player/text/reader/external_link_target.dart';
import 'package:golpo/platform/external_links/url_launcher_external_link_launcher.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import '../../../theme/font_loader.dart';

// Task 2.28 (finding TXT-220-3): the sheet shows the host the browser will
// contact, in ASCII; hosts that cannot be shown truthfully are refused.

void main() {
  group('resolveExternalLink: what the browser is asked to open', () {
    // (address, launched address or null when refused). Every case of the
    // task's list; one row each.
    final cases = <(String, String?)>[
      // Plain ASCII: unchanged.
      ('https://example.org/page?q=1#f', 'https://example.org/page?q=1#f'),
      ('HTTPS://EXAMPLE.org:8443/a', 'https://example.org:8443/a'),
      ('https://192.168.1.10/x', 'https://192.168.1.10/x'),
      ('http://localhost/', 'http://localhost/'),
      // Valid international names: opened in the A-label form.
      ('https://b\u00fccher.example/', 'https://xn--bcher-kva.example/'),
      ('https://xn--bcher-kva.example/', 'https://xn--bcher-kva.example/'),
      ('https://\u0430pple.com/', 'https://xn--pple-43d.com/'),
      // Slash, at, dot look-alikes: the browser may read them as delimiters.
      ('https://good.example\u2215login.evil.example/', null),
      ('https://good.example\u2044login.evil.example/', null),
      ('https://good.example\uFF0Flogin.evil.example/', null),
      ('https://good.example\uFF20evil.example/', null),
      ('https://good\u3002example/', null),
      ('https://good\uFF0Eexample/', null),
      ('https://good\uFF61example/', null),
      ('https://good.example\u2024evil.example/', null),
      // Invisible characters and whitespace.
      ('https://good.example\u200B.evil.example/', null),
      ('https://good.example\u2060.evil.example/', null),
      ('https://good.example\uFEFF.evil.example/', null),
      ('https://good.example\u00AD.evil.example/', null),
      ('https://good.example\u3000.evil.example/', null),
      ('https://good .example/', null),
      ('https://good.example\t.evil/', null),
      // Percent-encoded delimiters.
      ('https://good.example%2Flogin.evil.example/', null),
      ('https://good%40evil.example/', null),
      // Dart reads the escaped dot as a dot, as a browser does: shown and
      // launched alike as good.evil.example.
      ('https://good%2Eevil.example/', 'https://good.evil.example/'),
      ('https://good%2fevil.example/', null),
      ('https://good%00.example/', null),
      // Labels that fail IDNA.
      ('https://${'a' * 64}.example/', null),
      ('https://-bad.example/', null),
      ('https://bad-.example/', null),
      ('https://xn--bcher-kvb.example/', null),
      ('https://xn--a b.example/', null),
      ('https://xn--99999999999999.example/', null),
      ('https://xn--abc.example/', null),
      ('https://xn--.example/', null),
      ('https://good..example/', null),
      ('https://.example/', null),
      ('https://${List.filled(40, 'abcdefgh').join('.')}/', null),
      ('https://bad_name.example/', null),
      // Decomposed accent: a browser would normalise it differently.
      ('https://e\u0301cole.example/', null),
      // Trailing dots.
      ('https://example.org./', null),
      ('https://example.org../', null),
      // IPv4 in odd notations; IPv6.
      ('https://2130706433/', null),
      ('https://0177.0.0.1/', null),
      ('https://0x7f.0.0.1/', null),
      ('https://127.1/', null),
      ('https://1.2.3/', null),
      ('https://256.1.1.1/', null),
      ('https://01.2.3.4/', null),
      ('https://[::1]/', null),
      ('https://[2001:db8::1]:8080/', null),
      // User info, userinfo look-alikes, backslash tricks.
      ('https://user@example.org/', null),
      ('https://good.example:pw@evil.example/', null),
      (
        'https://good.example\\@evil.example/',
        'https://good.example/@evil.example/',
      ),
      ('https://example.org:notaport/', null),
      // Other schemes and empty hosts.
      ('ftp://example.org/', null),
      ('https:///path', null),
      ('https://', null),
    ];
    for (final (address, expected) in cases) {
      test('${address.length > 60 ? address.substring(0, 60) : address} '
          '-> ${expected ?? 'refused'}', () {
        final r = resolveExternalLink(address);
        if (expected == null) {
          expect(r, isNull, reason: address);
        } else {
          expect(r, isNotNull, reason: address);
          expect(r!.launchUri.toString(), expected);
          expect(r.launchUri.host, r.host);
        }
      });
    }

    test('the shown host is the launched host, over 4000 seeded hosts', () {
      final rnd = Random(228);
      const alphabet = [
        'a',
        'b',
        'z',
        '0',
        '9',
        '-',
        '.',
        '.',
        '%',
        '2',
        'F',
        'e',
        'x',
        'n',
        '\u00e9',
        '\u00fc',
        '\u0430',
        '\u03b1',
        '\u4e2d',
        '\u2215',
        '\u2044',
        '\uFF0F',
        '\u3002',
        '\uFF20',
        '\u200B',
        '\u00AD',
        ' ',
        '@',
        ':',
        '[',
        ']',
        '\\',
        '?',
        '#',
        '/',
        '\u0301',
        'xn--',
        '0x',
        '1',
        '2130706433',
      ];
      var shown = 0;
      var refused = 0;
      for (var i = 0; i < 4000; i++) {
        final host = StringBuffer();
        for (var n = rnd.nextInt(14) + 1; n > 0; n--) {
          host.write(alphabet[rnd.nextInt(alphabet.length)]);
        }
        final r = resolveExternalLink('https://$host/p');
        if (r == null) {
          refused++;
          continue;
        }
        shown++;
        // What the sheet shows is r.host; what is launched must have it.
        expect(r.launchUri.host, r.host, reason: '$host');
        expect(r.launchUri.scheme, 'https', reason: '$host');
        expect(r.launchUri.userInfo, isEmpty, reason: '$host');
        // ASCII only, no delimiter or look-alike can be in it.
        expect(
          RegExp(r'^[a-z0-9.\-]+$').hasMatch(r.host),
          isTrue,
          reason: '$host -> ${r.host}',
        );
        // And resolving the launched address again changes nothing.
        expect(
          resolveExternalLink(r.launchUri.toString())!.launchUri,
          r.launchUri,
          reason: '$host',
        );
      }
      expect(refused, greaterThan(1000));
      expect(shown, greaterThan(100));
    });
  });

  group('the launcher launches exactly the shown address', () {
    test('the launched host equals the host the sheet shows', () async {
      final calls = <Uri>[];
      final launcher = UrlLauncherExternalLinkLauncher.withLaunch((u, m) async {
        calls.add(u);
        expect(m, LaunchMode.externalApplication);
        return true;
      });
      for (final address in [
        'https://b\u00fccher.example/a?b=c',
        'https://\u0430pple.com/',
        'https://Example.ORG/x',
      ]) {
        final r = resolveExternalLink(address)!;
        expect(await launcher.open(r.launchUri), isTrue);
        expect(calls.last.host, r.host);
      }
      expect(calls.map((u) => u.host), [
        'xn--bcher-kva.example',
        'xn--pple-43d.com',
        'example.org',
      ]);
    });

    test(
      'an address that is not its own resolved form launches nothing',
      () async {
        final calls = <Uri>[];
        final launcher = UrlLauncherExternalLinkLauncher.withLaunch((
          u,
          m,
        ) async {
          calls.add(u);
          return true;
        });
        for (final address in [
          Uri.parse('https://b\u00fccher.example/'),
          Uri.parse('https://good.example\u2215evil.example/'),
          Uri.parse('https://example.org./'),
          Uri.parse('https://2130706433/'),
        ]) {
          expect(await launcher.open(address), isFalse, reason: '$address');
        }
        expect(calls, isEmpty);
      },
    );
  });

  group('the sheet', () {
    Future<List<Uri>> open(
      WidgetTester tester,
      String address, {
      bool dark = true,
      double scale = 1,
      Size size = const Size(360, 700),
    }) async {
      await ensureGolpoFonts();
      // Loading fonts schedules a relayout frame; let it run first.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final calls = <Uri>[];
      final launcher = UrlLauncherExternalLinkLauncher.withLaunch((u, m) async {
        calls.add(u);
        return true;
      });
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    confirmExternalLink(context, address, launcher),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return calls;
    }

    const written = 'https://b\u00fccher.example/path';

    testWidgets('both forms: the real site first, the written form second', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final calls = await open(tester, written);
      final site = find.text('Site: xn--bcher-kva.example');
      final book = find.text('Written in the book as: b\u00fccher.example');
      expect(site, findsOneWidget);
      expect(book, findsOneWidget);
      expect(tester.getTopLeft(site).dy, lessThan(tester.getTopLeft(book).dy));
      // Both are read: each has its own semantics node with its text.
      expect(
        find.bySemanticsLabel('Site: xn--bcher-kva.example'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Written in the book as: b\u00fccher.example'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Your browser will open the plain-letter form'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(externalLinkOpenKey));
      await tester.pumpAndSettle();
      expect(calls.single.host, 'xn--bcher-kva.example');
      expect(calls.single.toString(), 'https://xn--bcher-kva.example/path');
      handle.dispose();
    });

    testWidgets('an encoded host written as such is warned about truthfully', (
      tester,
    ) async {
      await open(tester, 'https://xn--bcher-kva.example/');
      expect(find.text('Site: xn--bcher-kva.example'), findsOneWidget);
      expect(find.textContaining('Written in the book as'), findsNothing);
      expect(find.textContaining('encoded form (xn--)'), findsOneWidget);
      expect(find.textContaining('plain-letter'), findsNothing);
    });

    testWidgets('a plain ASCII host shows no second line and no warning', (
      tester,
    ) async {
      await open(tester, 'https://example.org/');
      expect(find.text('Site: example.org'), findsOneWidget);
      expect(find.textContaining('Written in the book as'), findsNothing);
      expect(find.textContaining('international'), findsNothing);
    });

    testWidgets('a refused host opens no sheet', (tester) async {
      final calls = await open(
        tester,
        'https://good.example\u2215evil.example/',
      );
      expect(find.byType(ExternalLinkSheet), findsNothing);
      expect(calls, isEmpty);
    });

    testWidgets('200% text on 320 pt shows everything, scrolls, no overflow', (
      tester,
    ) async {
      await open(tester, written, scale: 2, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
      expect(find.byKey(externalLinkOpenKey), findsOneWidget);
      expect(find.textContaining('Written in the book as'), findsOneWidget);
      await tester.ensureVisible(find.byKey(externalLinkOpenKey));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(ExternalLinkSheet),
        matchesGoldenFile('goldens/external_link_two_forms_text_200.png'),
      );
    }, tags: ['golden']);

    for (final dark in [true, false]) {
      final name = dark ? 'dark' : 'light';
      testWidgets('two-form sheet, $name', (tester) async {
        await open(tester, written, dark: dark);
        await expectLater(
          find.byType(ExternalLinkSheet),
          matchesGoldenFile('goldens/external_link_two_forms_$name.png'),
        );
      }, tags: ['golden']);
    }
  });
}

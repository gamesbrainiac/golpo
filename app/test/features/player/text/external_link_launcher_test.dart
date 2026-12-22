@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/platform/external_links/url_launcher_external_link_launcher.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import 'reader_fixtures.dart';

/// Records what the launcher asked of the system; answers [result] or throws.
final class FakeLaunch {
  FakeLaunch({this.result = true, this.error});

  final bool result;
  final Object? error;
  final List<(Uri, LaunchMode)> calls = [];

  Future<bool> call(Uri address, LaunchMode mode) async {
    calls.add((address, mode));
    if (error != null) throw error!;
    return result;
  }
}

void main() {
  group('UrlLauncherExternalLinkLauncher', () {
    test('https opens in the external browser mode', () async {
      final fake = FakeLaunch();
      final launcher = UrlLauncherExternalLinkLauncher.withLaunch(fake.call);
      expect(await launcher.open(Uri.parse('https://example.org/page')), true);
      expect(fake.calls, [
        (Uri.parse('https://example.org/page'), LaunchMode.externalApplication),
      ]);
    });

    test('http opens too', () async {
      final fake = FakeLaunch();
      final launcher = UrlLauncherExternalLinkLauncher.withLaunch(fake.call);
      expect(await launcher.open(Uri.parse('http://example.org/')), true);
      expect(fake.calls.single.$1, Uri.parse('http://example.org/'));
    });

    test('schemes other than http and https launch nothing', () async {
      final fake = FakeLaunch();
      final launcher = UrlLauncherExternalLinkLauncher.withLaunch(fake.call);
      const refused = [
        'javascript:alert(1)',
        'file:///etc/passwd',
        'intent://example.org/#Intent;scheme=https;end',
        'data:text/html,hi',
        'tel:+123456',
        'golpo://play',
        'ftp://example.org/file',
      ];
      for (final address in refused) {
        expect(await launcher.open(Uri.parse(address)), false, reason: address);
      }
      expect(fake.calls, isEmpty);
    });

    test('empty, host-less and user-info addresses launch nothing', () async {
      final fake = FakeLaunch();
      final launcher = UrlLauncherExternalLinkLauncher.withLaunch(fake.call);
      for (final address in [
        Uri(),
        Uri(scheme: 'https'),
        Uri.parse('https:///path'),
        Uri.parse('https://user:pass@example.org/'),
        Uri.parse('https://user@example.org/'),
      ]) {
        expect(await launcher.open(address), false, reason: '$address');
      }
      expect(fake.calls, isEmpty);
    });

    test(
      'a platform that says no, or throws, gives false, not a crash',
      () async {
        final no = FakeLaunch(result: false);
        expect(
          await UrlLauncherExternalLinkLauncher.withLaunch(no.call)
              .open(Uri.parse('https://example.org/')),
          false,
        );
        final boom = FakeLaunch(error: PlatformException(code: 'x'));
        expect(
          await UrlLauncherExternalLinkLauncher.withLaunch(boom.call)
              .open(Uri.parse('https://example.org/')),
          false,
        );
        final other = FakeLaunch(error: StateError('no browser'));
        expect(
          await UrlLauncherExternalLinkLauncher.withLaunch(other.call)
              .open(Uri.parse('https://example.org/')),
          false,
        );
      },
    );
  });

  group('the confirmation sheet', () {
    testWidgets('tap link, Cancel: nothing is launched', (tester) async {
      final rig = ReaderRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      await tester.tapOnText(find.textRange.ofSubstring('web link'));
      await rig.settle(tester);
      await tester.tap(find.byKey(externalLinkCancelKey));
      await rig.settle(tester);
      expect(rig.launcher.opened, isEmpty);
    });

    testWidgets('tap link, Open: launched once with the address shown', (
      tester,
    ) async {
      final rig = ReaderRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      await tester.tapOnText(find.textRange.ofSubstring('web link'));
      await rig.settle(tester);
      final shown = tester.widget<SelectableText>(
        find.byKey(externalLinkAddressKey),
      );
      expect(shown.data, 'https://example.org/page');
      await tester.tap(find.byKey(externalLinkOpenKey));
      await rig.settle(tester);
      expect(rig.launcher.opened, [Uri.parse('https://example.org/page')]);
    });

    testWidgets('a double tap on Open launches once', (tester) async {
      final rig = ReaderRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      await tester.tapOnText(find.textRange.ofSubstring('web link'));
      await rig.settle(tester);
      final open = find.byKey(externalLinkOpenKey);
      await tester.tap(open);
      await tester.tap(open, warnIfMissed: false);
      await rig.settle(tester);
      expect(rig.launcher.opened, hasLength(1));
    });

    testWidgets('a refused launch shows "Could not open the link"', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: GolpoTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => confirmExternalLink(
                  context,
                  'https://example.org/',
                  UrlLauncherExternalLinkLauncher.withLaunch(
                    FakeLaunch(result: false).call,
                  ),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(externalLinkOpenKey));
      await tester.pumpAndSettle();
      expect(find.text('Could not open the link'), findsOneWidget);
    });
  });
}

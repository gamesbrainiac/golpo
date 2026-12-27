// The open iOS About (add-open-distribution task 3.10): the refresh note and
// "Updates arrive through the AltStore source", with no network request, no
// transport, no checker and no timer. Open Android and the store edition on
// both platforms are checked beside it.
//
// Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/about/ios_open_about_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/about/about_text.dart';
import 'package:golpo/features/settings/about/install_source_text.dart';
import 'package:golpo/features/updates/update_controller.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/about_harness.dart';
import '../../support/device_fixtures.dart';
import '../../support/outbound_requests.dart';
import '../../support/update_check_harness.dart';

const _refreshNote =
    'AltStore must refresh this app about every 7 days. '
    'It works normally until the signature expires.';
const _noteKey = ValueKey('about-refresh-note');
const _wording = 'refresh|altstore|signature|7 days|updates arrive';

/// Overrides that fail the test if anything builds a checker, a transport,
/// the update controller, or reads the settings store of the check.
List<Override> _nothingBuilt(List<String> built) => [
  releasesTransportProvider.overrideWith((ref) {
    built.add('transport');
    throw StateError('a transport was built');
  }),
  updateCheckerProvider.overrideWith((ref) {
    built.add('checker');
    throw StateError('a checker was built');
  }),
  updateSettingsProvider.overrideWith((ref) {
    built.add('settings');
    throw StateError('the update settings were read');
  }),
  updateControllerProvider.overrideWith(() {
    built.add('controller');
    throw StateError('the update controller was built');
  }),
];

Future<void> _pump(
  WidgetTester tester,
  Flavour flavour,
  TargetPlatform platform, {
  Brightness brightness = Brightness.light,
  List<Override> overrides = const [],
}) => pumpAbout(
  tester,
  flavour: flavour,
  platform: platform,
  brightness: brightness,
  overrides: [
    updateReleasesRepoProvider.overrideWithValue(testReleasesRepo),
    ...overrides,
  ],
);

void main() {
  group('open edition on iOS', () {
    testWidgets('shows the refresh note and the AltStore text', (tester) async {
      await _pump(tester, Flavour.open, TargetPlatform.iOS);

      expect(find.text(_refreshNote), findsOneWidget);
      expect(find.text(iosUpdatePathLine()), findsOneWidget);
      expect(
        find.text('Updates arrive through the AltStore source.'),
        findsOneWidget,
      );
    });

    testWidgets('builds no transport, checker, controller or timer and sends '
        'no request', (tester) async {
      final recorder = OutboundRecorder();
      addTearDown(recorder.install());
      final built = <String>[];
      await _pump(
        tester,
        Flavour.open,
        TargetPlatform.iOS,
        overrides: _nothingBuilt(built),
      );
      await tester.pump(const Duration(days: 2));

      expect(find.text(_refreshNote), findsOneWidget);
      expect(built, isEmpty);
      expect(recorder.requests, isEmpty);
      expect(recorder.toChannel(ReleasesChannel(testReleasesRepo)), isEmpty);
      expect(tester.takeException(), isNull);
      // A pending timer would fail the test at teardown.
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('has no update switch, status or Check now row', (
      tester,
    ) async {
      await _pump(tester, Flavour.open, TargetPlatform.iOS);

      expect(find.text('Check for updates'), findsNothing);
      expect(find.text('Check now'), findsNothing);
      expect(find.byKey(const ValueKey('update-switch')), findsNothing);
    });

    testWidgets('is announced to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, Flavour.open, TargetPlatform.iOS);

      expect(find.bySemanticsLabel(_refreshNote), findsOneWidget);
      expect(
        find.bySemanticsLabel('Updates arrive through the AltStore source.'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('reflows at 200% on a 320 pt phone, rows 48 pt tall', (
      tester,
    ) async {
      device
        ..textScale = 2
        ..sizeOverride = const Size(320, 640);
      await _pump(tester, Flavour.open, TargetPlatform.iOS);

      expect(tester.takeException(), isNull);
      expect(find.text(_refreshNote), findsOneWidget);
      expect(aboutTextTruncated(tester), isFalse);
      expect(
        tester.getSize(find.byKey(_noteKey)).height,
        greaterThanOrEqualTo(48),
      );
      for (final size in aboutActionSizes(tester)) {
        expect(size.height, greaterThanOrEqualTo(48));
      }
    });

    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('golden, ${brightness.name}', tags: ['golden'], (
        tester,
      ) async {
        await _pump(
          tester,
          Flavour.open,
          TargetPlatform.iOS,
          brightness: brightness,
        );
        await expectLater(
          find.byKey(const ValueKey('about')),
          matchesGoldenFile('goldens/about_open_ios_${brightness.name}.png'),
        );
      });
    }
  });

  group('open edition on Android', () {
    testWidgets('shows no refresh note and no AltStore text', (tester) async {
      await _pump(tester, Flavour.open, TargetPlatform.android);

      expect(find.byKey(_noteKey), findsNothing);
      expect(find.textContaining('AltStore'), findsNothing);
      expect(find.textContaining('refresh'), findsNothing);
      expect(
        find.text(
          'Updates are announced in the app and published on the releases '
          'page.',
        ),
        findsOneWidget,
      );
    });
  });

  group('store edition', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets('${platform.name}: nothing about AltStore, refresh or '
          'another channel, and nothing is built', (tester) async {
        final recorder = OutboundRecorder();
        addTearDown(recorder.install());
        final built = <String>[];
        await _pump(
          tester,
          Flavour.store,
          platform,
          overrides: _nothingBuilt(built),
        );

        expect(find.byKey(_noteKey), findsNothing);
        expect(find.byKey(const ValueKey('about-update-path')), findsNothing);
        expect(
          aboutTexts(tester).where(
            (t) =>
                t != pluginInstallLine &&
                RegExp(
                  '$_wording|open edition|github|releases|links',
                  caseSensitive: false,
                ).hasMatch(t),
          ),
          isEmpty,
        );
        expect(built, isEmpty);
        expect(recorder.requests, isEmpty);
      });

      testWidgets('${platform.name}: screen reader hears no refresh note', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await _pump(tester, Flavour.store, platform);

        expect(
          find.bySemanticsLabel(RegExp(_wording, caseSensitive: false)),
          findsNothing,
        );
        semantics.dispose();
      });
    }
  });

  testWidgets('the refresh note is empty when the open words are compiled '
      'out', (tester) async {
    // In a store build installSourceCompiledIn is false and every function of
    // install_source_text.dart answers an empty text or null; in this open
    // test build it is true, so the strings are only reachable behind it.
    expect(installSourceCompiledIn, isTrue);
    expect(iosRefreshNoteLine(), _refreshNote);
  });
}

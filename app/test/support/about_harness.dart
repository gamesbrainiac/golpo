import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/about/about_section.dart';
import 'package:golpo/features/settings/about/install_source_providers.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/platform/install_source/installer_lookup.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'device_fixtures.dart';
import 'shell_harness.dart' show testAppInfo;
import 'update_check_harness.dart' show testReleasesRepo;

/// The flavour the About scenarios run. A build's flavour is a compile-time
/// constant, so a scenario names it here and About takes it as a parameter.
Flavour aboutFlavour = Flavour.open;

/// The platform of the About scenarios that name one (null: the test default).
TargetPlatform? aboutPlatform;

/// What the platform answers when asked who installed the Android app: the
/// installer's package name, null when it does not say.
String? aboutInstallerPackage;

/// Pumps About as the scenario's flavour and platform, with the installer
/// lookup answering [aboutInstallerPackage] and the test releases repository.
Future<void> pumpScenarioAbout(WidgetTester tester) => pumpAbout(
  tester,
  flavour: aboutFlavour,
  platform: aboutPlatform,
  overrides: [
    installerLookupProvider.overrideWithValue(
      _FixedInstaller(aboutInstallerPackage),
    ),
    updateReleasesRepoProvider.overrideWithValue(testReleasesRepo),
  ],
);

final class _FixedInstaller implements InstallerLookup {
  _FixedInstaller(this._package);

  final String? _package;

  @override
  Future<String?> installerPackage() async => _package;
}

/// Pumps the About section alone, on the test device (so the system text size
/// of `device` applies), as the given [flavour].
Future<void> pumpAbout(
  WidgetTester tester, {
  required Flavour flavour,
  AppInfo appInfo = testAppInfo,
  Brightness brightness = Brightness.light,
  TargetPlatform? platform,
  List<Override> overrides = const [],
}) async {
  addTearDown(() {
    aboutFlavour = Flavour.open;
    aboutPlatform = null;
    aboutInstallerPackage = null;
  });
  applyDevice(tester);
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appInfoProvider.overrideWithValue(appInfo), ...overrides],
      child: MaterialApp(
        theme: GolpoTheme.light(),
        darkTheme: GolpoTheme.dark(),
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AboutSection(
                key: const ValueKey('about'),
                flavour: flavour,
                platform: platform,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Every text shown inside About.
List<String> aboutTexts(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('about')),
        matching: find.byType(Text),
      ),
    )
    .map((t) => t.data ?? '')
    .toList();

/// Whether any paragraph in About is cut off (clipped or ellipsised).
bool aboutTextTruncated(WidgetTester tester) {
  final paragraphs = tester.renderObjectList<RenderParagraph>(
    find.descendant(
      of: find.byKey(const ValueKey('about')),
      matching: find.byType(RichText),
    ),
  );
  return paragraphs.any((p) => p.didExceedMaxLines || p.size.isEmpty);
}

/// The tap targets of About: its licences row.
Iterable<Size> aboutActionSizes(WidgetTester tester) => [
  tester.getSize(find.byKey(const ValueKey('licences-row'))),
];

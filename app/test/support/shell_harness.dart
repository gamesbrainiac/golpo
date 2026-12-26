import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'device_fixtures.dart';
import 'external_link_launcher_override.dart';
import 'fake_connectivity_source.dart';
import 'library_harness.dart';

/// Whether the scenario put the device in airplane mode: the app then starts
/// on a connectivity source that reports no transport. Reset after each test.
bool get deviceOffline => _deviceOffline;
bool _deviceOffline = false;

/// Puts the device in airplane mode for the rest of the test (before the app
/// is pumped).
void goOffline() {
  _deviceOffline = true;
  addTearDown(() => _deviceOffline = false);
}

/// Whether the current test has pumped the app. Steps that need the running
/// app call [ensureGolpoApp], so a scenario may seed the library first.
bool golpoAppPumped = false;

/// Pumps the app on the Library tab unless the test already did.
Future<void> ensureGolpoApp(WidgetTester tester) async {
  if (!golpoAppPumped) await pumpGolpoApp(tester);
}

/// The semantics handle held open while a scenario plays a screen reader user.
SemanticsHandle? screenReaderHandle;

/// The version info every scenario sees unless it asks for other values.
const testAppInfo = AppInfo(version: '1.2.3', buildNumber: '45');

/// Put around the app root by [pumpGolpoApp] (a test's own text scaler, see
/// `real_font_harness.dart`); reset after each test.
Widget Function(Widget app) get appWrapper => _appWrapper;
Widget Function(Widget app) _appWrapper = (app) => app;

/// Makes [wrap] the wrapper of the current test's app.
void wrapAppForThisTest(Widget Function(Widget app) wrap) {
  _appWrapper = wrap;
  addTearDown(() => _appWrapper = (app) => app);
}

/// Pumps the real app root, starting at [location], and waits for it to settle.
/// The app version is [appInfo] (the fixed [testAppInfo] by default). The
/// in-memory test library is under the app; [database] replaces the override
/// of the database provider, [connectivity] replaces the quiet Wi-Fi source,
/// [externalLinks] the launcher that opens nothing, [quietUpdates] false lets
/// the test supply the update check's own overrides
/// (airplane mode, say), [storagePath] puts the storage root in a real
/// directory and [overrides] come after the library's.
Future<void> pumpGolpoApp(
  WidgetTester tester, {
  String location = AppRoutes.library,
  AppInfo appInfo = testAppInfo,
  List<Override> overrides = const [],
  Override? database,
  String? storagePath,
  bool settle = true,
  Override? connectivity,
  Override? externalLinks,
  bool quietUpdates = true,
}) async {
  recordedLibraryOffset = null;
  systemPops = [];
  golpoAppPumped = true;
  addTearDown(() async {
    golpoAppPumped = false;
    // Dispose the tree and let the zero-length timers that drift schedules
    // when a query stream is cancelled run, so none is left pending.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
  applyDevice(tester);
  _recordSystemNavigatorPops(tester);
  // Like `main`: the stored theme mode is read before the first frame.
  final store = themeStore();
  final initialMode = await loadThemeMode(store);
  await tester.pumpWidget(
    ProviderScope(
      // Like `main`: a failed library open is not retried by itself (an
      // exception such as `LibraryOpenException` would be).
      retry: (_, _) => null,
      overrides: [
        themeModeStoreProvider.overrideWithValue(store),
        initialThemeModeProvider.overrideWithValue(initialMode),
        appInfoProvider.overrideWithValue(appInfo),
        connectivity ??
            (deviceOffline
                ? offlineConnectivityOverride()
                : quietConnectivityOverride()),
        externalLinks ?? quietExternalLinkLauncherOverride(),
        // An open build with GOLPO_RELEASES_REPO would check for updates at
        // start-up (and leave the request's deadline timer pending).
        if (quietUpdates) updateReleasesRepoProvider.overrideWithValue(null),
        ...libraryOverrides(database: database, storagePath: storagePath),
        ...overrides,
      ],
      child: appWrapper(GolpoApp(initialLocation: location)),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

ThemeModeStore? _themeStore;

/// The preferences store of the current test; it outlives an app restart.
ThemeModeStore themeStore() {
  if (_themeStore == null) {
    _themeStore = InMemoryThemeModeStore();
    addTearDown(() => _themeStore = null);
  }
  return _themeStore!;
}

/// Makes [store] the current test's preferences store.
void useThemeStore(ThemeModeStore store) {
  themeStore();
  _themeStore = store;
}

/// Closes the app and starts a fresh one on the same preferences store.
Future<void> restartGolpoApp(
  WidgetTester tester, {
  String location = AppRoutes.library,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await pumpGolpoApp(tester, location: location);
}

/// The [ThemeMode] a setting label ("System", "Dark", "Light") stands for.
ThemeMode themeModeNamed(String label) =>
    ThemeMode.values.firstWhere((m) => m.name == label.toLowerCase());

/// Sets the platform brightness ("dark" or "light") and lets the app react.
Future<void> setDeviceBrightness(WidgetTester tester, String mode) async {
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.values
      .firstWhere((b) => b.name == mode);
  await tester.pump();
}

/// The theme option of the Settings screen labelled [label].
Finder themeOption(String label) =>
    find.byKey(ValueKey('theme-option-${label.toLowerCase()}'));

/// Expects the running app to show the [brightness] ("dark" or "light") theme.
void expectAppTheme(WidgetTester tester, String brightness) {
  final theme = Theme.of(tester.element(find.byType(Scaffold).first));
  expect(theme.brightness.name, brightness);
}

/// The route path of the primary destination labelled [label].
String pathForDestination(String label) =>
    primaryDestinations.firstWhere((d) => d.label == label).path;

/// The heading of the on-screen tab screen titled [title].
Finder screenHeading(String title) => find.descendant(
  of: find.byType(PlaceholderScreen),
  matching: find.text(title),
);

/// The navigation bar destination labelled [label].
Finder destinationLabel(String label) => find.descendant(
  of: find.byType(GolpoNavigationBar),
  matching: find.text(label),
);

/// The destination labelled [label] in whichever of the bar or the rail is
/// shown.
Finder navDestination(String label) => find.byKey(navItemKey(label));

/// The `SystemNavigator.pop` calls (the app being left) seen since the app
/// was last pumped.
List<MethodCall> systemPops = [];

void _recordSystemNavigatorPops(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.pop') systemPops.add(call);
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}

/// Gives the Library tab [rows] books (seeded into the test library) so it
/// can scroll.
Future<void> showLibraryRows(WidgetTester tester, int rows) async {
  await testLibrary.addBooks(rows);
  await tester.pumpAndSettle();
}

/// The Library list's scroll offset.
double libraryScrollOffset(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byKey(libraryListKey),
        matching: find.byType(Scrollable),
      ),
    )
    .position
    .pixels;

/// The Library scroll offset recorded by the scroll step.
double? recordedLibraryOffset;

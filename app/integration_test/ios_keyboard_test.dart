// Integration journey of leaving the on-screen keyboard on iOS
// (add-search-and-downloads task 1.18; the owner's report of 2026-12-27: the
// keyboard of the Search tab hid the tab bar and only leaving the app helped).
//
// Journey "ios-keyboard" of `make e2e-ios` (docs/device-tests.md), on a
// simulator:
//
//   make e2e-ios ONLY=ios-keyboard
//
//   1. Search, tap the field, tap the empty area: the cursor and the keyboard
//      are gone and the tab bar is back,
//   2. a search with the keyboard up: ONE tap on a result opens it,
//   3. dragging the results closes the keyboard; query and results stay,
//   4. "Done" does the same,
//   5. tap the field, tap the empty area, tap Library: Library is shown.
//
// THE KEYBOARD. A simulator may keep it hidden (it takes the Mac's keyboard
// for a hardware one). So the first step waits a few seconds for the real one
// and says which it got: `KEYBOARD shown by iOS: yes` means that every step
// ran against the system's keyboard, its height and its slide in and out.
// `no` means that the journey covered the bottom of the window itself while a
// field had the focus; then it proves the app's own part (touch, focus, tab
// bar) in the real app on iOS, but not that iOS takes its keyboard away.
//
// Real: the app's screens, router and touch handling, and on `yes` the
// keyboard. Not real: the sources of the search (answers made up in this
// process) and the pages a result opens (the tap is recorded).
//
// The host runs the same steps, always with the made-up keyboard:
// test/platform/ios_keyboard_journey_test.dart. Only an iPhone shows how it
// feels under a thumb, and the keyboards of other makers.
@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/foundation.dart' show TargetPlatform, debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';

import '../test/support/device_fixtures.dart';
import '../test/support/keyboard_harness.dart';
import '../test/support/plugin_ui_harness.dart';
import '../test/support/search_harness.dart';
import '../test/support/shell_harness.dart';
import 'e2e/environment.dart';
import 'support/ios_link_world.dart';
import 'support/plugin_world.dart';

void _saw(String what) => debugPrint('KEYBOARD $what');

void main() {
  testWidgets(
    'the keyboard can be left in the Search tab',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      // The host's test window is wider than tall, and has no tab bar.
      if (!Platform.isIOS) useDevice(tester, phone);
      final storage = Directory.systemTemp.createTempSync('golpo-keyboard-');
      addTearDown(() => storage.deleteSync(recursive: true));
      pluginScenario.plugin('Mock Store');
      searchScenario.port.handlers['mock-store'] = (_) async =>
          pageOf(20, 'mock-store');
      final world = IosLinkWorld(tester, storage);
      await world.open(replacing: searchScenario.overrides());

      final field = find.byKey(searchFieldKey);
      bool barShown() => find.byType(GolpoNavigationBar).evaluate().isNotEmpty;
      Future<void> openKeyboard() async {
        await tester.tap(field);
        await until(
          tester,
          'the keyboard is up and the tab bar hidden',
          () => textFieldFocused && keyboardIsUp(tester) && !barShown(),
          limit: const Duration(seconds: 10),
        );
        // A real keyboard is still on its way up.
        await tester.pumpAndSettle();
      }

      Future<void> closed(String how) async {
        await until(
          tester,
          '$how closes the keyboard and brings the tab bar back',
          () => !textFieldFocused && !keyboardIsUp(tester) && barShown(),
          limit: const Duration(seconds: 10),
        );
        await tester.pumpAndSettle();
        _saw('$how: closed, the tab bar is back');
      }

      // ---- the tab, and whose keyboard it is
      await tapTab(tester, 'Search');
      await until(tester, 'the Search tab', () => field.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pump();
      for (var i = 0; i < 60 && !keyboardIsUp(tester); i++) {
        await world.real(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      final real = keyboardIsUp(tester);
      _saw(
        'shown by iOS: ${real ? 'yes' : 'no, the journey stands in for it'}',
      );
      if (!real) useOnScreenKeyboard(tester);
      await openKeyboard();
      await picture('open');

      // ---- 1. the empty area
      await tester.tapAt(emptyAreaOfSearch(tester));
      await closed('a tap outside');

      // ---- 2. a result, at the first tap
      await openKeyboard();
      await typeQuery(tester, 'dracula');
      final first = searchRowFinder('Dracula 0');
      await until(tester, 'a result', () => first.evaluate().isNotEmpty);
      await tester.tap(first);
      await closed('a tap on a result');
      expect(searchScenario.opened.map((r) => r.title), ['Dracula 0']);
      _saw('that one tap opened "Dracula 0"');

      // ---- 3. a drag
      await openKeyboard();
      await tester.drag(first, const Offset(0, -60));
      await closed('a drag');

      // ---- 4. Done
      await openKeyboard();
      await tester.tap(find.byKey(searchDoneKey));
      await closed('Done');
      expect(searchFieldText(tester), 'dracula');
      expect(searchRowFinder('Dracula 1'), findsOneWidget);
      expect(searchScenario.port.callsFor('dracula'), hasLength(1));
      _saw('the query and its results stayed');

      // ---- 5. the report
      await openKeyboard();
      await tester.tapAt(emptyAreaOfSearch(tester));
      await closed('a tap outside');
      await tapTab(tester, 'Library');
      await tester.pumpAndSettle();
      expect(screenHeading('Library'), findsOneWidget);
      _saw('Library is shown');
      await picture('library');
      await world.close();
    },
  );
}

// Leaving the keyboard in the Search tab (SRD-420; spec "unified-search",
// "Leaving the keyboard on iPhone and iPad"): the owner's report of
// 2026-12-27, what one touch does while the keyboard closes, and the "Done"
// control, on the window sizes of an iPhone and an iPad, and on Android.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/search/search_sources_sheet.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:golpo/shell/golpo_navigation_rail.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/keyboard_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _android = TargetPlatformVariant.only(TargetPlatform.android);

/// The windows: name, size and whether the bottom bar is used there.
const _windows = [
  ('phone 320', Size(320, 568), true),
  ('phone 390', Size(390, 844), true),
  ('phone landscape', Size(844, 390), false),
  ('iPad portrait', Size(820, 1180), true),
  ('iPad landscape', Size(1180, 820), false),
];

Future<void> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  bool keyboard = true,
}) async {
  useDevice(tester, phone, size: size, textScale: textScale);
  pluginScenario.plugin('Mock Store');
  searchScenario.port.handlers['mock-store'] = (_) async =>
      pageOf(20, 'mock-store');
  await openSearchTab(tester);
  if (keyboard) {
    useOnScreenKeyboard(tester, height: size.height > size.width ? 260 : 180);
  }
}

Future<void> _openWithResults(
  WidgetTester tester, {
  Size size = const Size(390, 844),
}) async {
  await _open(tester, size: size);
  await tapSearchField(tester);
  await typeQuery(tester, 'dracula');
  expect(keyboardIsUp(tester), isTrue);
}

void _expectClosed(WidgetTester tester) {
  expect(textFieldFocused, isFalse);
  expect(keyboardIsUp(tester), isFalse);
}

void main() {
  setUpAll(loadGolpoFonts);

  for (final (name, size, bar) in _windows) {
    testWidgets('$name: field, empty area, Library', variant: _ios, (
      tester,
    ) async {
      await _open(tester, size: size);
      await tapSearchField(tester);
      expect(find.byType(GolpoNavigationBar), findsNothing);

      await tester.tapAt(emptyAreaOfSearch(tester));
      await tester.pumpAndSettle();
      _expectClosed(tester);
      expect(
        find.byType(bar ? GolpoNavigationBar : GolpoNavigationRail),
        findsOneWidget,
      );

      await tester.tap(navDestination('Library'));
      await tester.pumpAndSettle();
      expect(screenHeading('Library'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$name: Done closes the keyboard and keeps the search', (
      tester,
    ) async {
      await _open(tester, size: size);
      expect(find.byKey(searchDoneKey), findsNothing);
      await tapSearchField(tester);
      await typeQuery(tester, 'dracula');
      final done = tester.getSize(find.byKey(searchDoneKey));
      expect(done.width, greaterThanOrEqualTo(44));
      expect(done.height, greaterThanOrEqualTo(44));

      await tester.tap(find.byKey(searchDoneKey));
      await tester.pumpAndSettle();
      _expectClosed(tester);
      expect(find.byKey(searchDoneKey), findsNothing);
      expect(searchFieldText(tester), 'dracula');
      expect(searchRowFinder('Dracula 0'), findsOneWidget);
      expect(searchScenario.port.callsFor('dracula'), hasLength(1));
    }, variant: _ios);
  }

  testWidgets('320 pt and 200% text: field, sources and Done fit', (
    tester,
  ) async {
    await _open(tester, size: const Size(320, 640), textScale: 2);
    await tapSearchField(tester);
    await typeQuery(tester, 'dracula');
    expect(tester.takeException(), isNull);
    final field = tester.getRect(find.byKey(searchFieldKey));
    final sources = tester.getRect(find.byKey(searchSourcesButtonKey));
    final done = tester.getRect(find.byKey(searchDoneKey));
    expect(field.width, greaterThanOrEqualTo(180));
    expect(field.right, lessThanOrEqualTo(sources.left));
    expect(sources.right, lessThanOrEqualTo(done.left));
    expect(done.right, lessThanOrEqualTo(320));

    final handle = tester.ensureSemantics();
    await tester.pumpAndSettle();
    expect(find.byTooltip(SearchScreenText.doneLabel), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    handle.dispose();

    await tester.tap(find.byKey(searchDoneKey));
    await tester.pumpAndSettle();
    _expectClosed(tester);
  }, variant: _ios);

  group('the first touch acts while the keyboard closes', () {
    testWidgets('a result opens', variant: _ios, (tester) async {
      await _openWithResults(tester);
      await tester.tap(searchRowFinder('Dracula 1'));
      await tester.pumpAndSettle();
      expect(searchScenario.opened.map((r) => r.title), ['Dracula 1']);
      _expectClosed(tester);
    });

    testWidgets('a slow press opens it too', variant: _ios, (tester) async {
      await _openWithResults(tester);
      final finger = await tester.startGesture(
        tester.getCenter(searchRowFinder('Dracula 1')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(keyboardIsUp(tester), isTrue, reason: 'nothing moves yet');
      await finger.up();
      await tester.pumpAndSettle();
      expect(searchScenario.opened.map((r) => r.title), ['Dracula 1']);
      _expectClosed(tester);
    });

    testWidgets('the sources button opens its sheet', variant: _ios, (
      tester,
    ) async {
      await _openWithResults(tester);
      await tester.tap(find.byKey(searchSourcesButtonKey));
      await tester.pumpAndSettle();
      expect(find.byType(SearchSourcesSheet), findsOneWidget);
      _expectClosed(tester);
      // The keyboard does not come back with the sheet gone.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byType(SearchSourcesSheet), findsNothing);
      _expectClosed(tester);
    });

    testWidgets('a filter chip filters', variant: _ios, (tester) async {
      await _openWithResults(tester);
      // The chips give way to the keyboard; a floating or a hardware one
      // leaves them, with the cursor still in the field.
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      final chip = find.widgetWithText(ChoiceChip, 'Mock Store');
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
    });

    testWidgets('Clear empties the field and keeps it', variant: _ios, (
      tester,
    ) async {
      await _openWithResults(tester);
      await tester.tap(find.byKey(searchClearKey));
      await tester.pumpAndSettle();
      expect(searchFieldText(tester), isEmpty);
      expect(textFieldFocused, isTrue);
      expect(keyboardIsUp(tester), isTrue);
    });

    testWidgets('a recent search runs again', variant: _ios, (tester) async {
      await _openWithResults(tester);
      await submitQuery(tester);
      _expectClosed(tester);
      await tapSearchField(tester);
      await tester.tap(find.byKey(searchClearKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('dracula'));
      await tester.pumpAndSettle();
      expect(searchFieldText(tester), 'dracula');
      expect(searchRowFinder('Dracula 0'), findsOneWidget);
      _expectClosed(tester);
    });
  });

  testWidgets('a drag closes it, and query, results and position stay', (
    tester,
  ) async {
    await _openWithResults(tester);
    final list = find.byType(Scrollable).last;
    double offset() => tester
        .state<ScrollableState>(
          find
              .ancestor(
                of: searchRowFinder('Dracula 3'),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;
    expect(list, findsOneWidget);
    await tester.drag(searchRowFinder('Dracula 1'), const Offset(0, -150));
    await tester.pumpAndSettle();
    _expectClosed(tester);
    expectKeyboardLeft(tester);
    final scrolled = offset();
    expect(scrolled, greaterThan(100));
    expect(searchFieldText(tester), 'dracula');

    // A touch outside keeps the position as well.
    await tapSearchField(tester);
    await tester.tapAt(emptyAreaOfSearch(tester));
    await tester.pumpAndSettle();
    _expectClosed(tester);
    expect(offset(), scrolled);
    expect(searchScenario.port.callsFor('dracula'), hasLength(1));
  }, variant: _ios);

  testWidgets(
    'VoiceOver: activating a result opens it and closes the '
    'keyboard',
    variant: _ios,
    (tester) async {
      await _openWithResults(tester);
      await screenReaderActivates(tester, RegExp('Dracula 1,'));
      expect(searchScenario.opened.map((r) => r.title), ['Dracula 1']);
      _expectClosed(tester);
    },
  );

  testWidgets(
    'a hardware keyboard: a touch keeps the cursor, Tab reaches '
    'Done, Done leaves',
    variant: _ios,
    (tester) async {
      await _open(tester, size: const Size(1180, 820), keyboard: false);
      await tester.tap(find.byKey(searchFieldKey));
      await tester.pumpAndSettle();
      await tester.tapAt(emptyAreaOfSearch(tester));
      await tester.pumpAndSettle();
      expect(textFieldFocused, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(find.byKey(searchDoneKey), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(searchDoneKey), findsNothing);
      expect(textFieldFocused, isFalse);
    },
  );

  testWidgets('Android: a touch and a drag keep the keyboard, no Done', (
    tester,
  ) async {
    await _openWithResults(tester);
    await tester.tapAt(emptyAreaOfSearch(tester));
    await tester.pumpAndSettle();
    expect(keyboardIsUp(tester), isTrue);
    await tester.drag(searchRowFinder('Dracula 0'), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(textFieldFocused, isTrue);
    expect(keyboardIsUp(tester), isTrue);
    expect(find.byKey(searchDoneKey), findsNothing);
  }, variant: _android);
}

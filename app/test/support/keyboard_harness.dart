// The on-screen keyboard of a phone, for tests about leaving it: it covers the
// bottom of the window while a text field has the focus, as the real one does,
// and goes at the same moment the focus goes. A real keyboard slides away over
// a quarter of a second, so here the layout moves as early as it ever can.
import 'dart:ui' show SemanticsAction, SemanticsActionEvent;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:golpo/shell/keyboard_dismissal.dart';

import 'plugin_ui_harness.dart';
import 'search_harness.dart';
import 'shell_harness.dart';

/// Whether a text field has the focus.
bool get textFieldFocused =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>() !=
    null;

/// Whether the keyboard covers part of the window.
bool keyboardIsUp(WidgetTester tester) => tester.view.viewInsets.bottom > 0;

/// Makes the keyboard come and go with the focus for the rest of the test.
void useOnScreenKeyboard(WidgetTester tester, {double height = 260}) {
  final covered = height * tester.view.devicePixelRatio;
  void follow() {
    tester.view.viewInsets = textFieldFocused
        ? FakeViewPadding(bottom: covered)
        : FakeViewPadding.zero;
  }

  FocusManager.instance.addListener(follow);
  addTearDown(() {
    FocusManager.instance.removeListener(follow);
    tester.view.resetViewInsets();
  });
  follow();
}

/// Opens the Search tab of a phone with an on-screen keyboard and one plugin,
/// with the rules of an iPhone when [iphone].
Future<void> openSearchWithKeyboard(
  WidgetTester tester, {
  required bool iphone,
}) async {
  pluginScenario.plugin('Mock Store');
  searchScenario.port.handlers['mock-store'] = (_) async =>
      pageOf(20, 'mock-store');
  await pumpGolpoApp(
    tester,
    location: AppRoutes.search,
    overrides: [
      ...searchScenario.overrides(),
      keyboardNeedsAWayOutProvider.overrideWithValue(iphone),
    ],
  );
  useOnScreenKeyboard(tester);
}

/// Taps the search field: the keyboard comes and the navigation bar goes.
Future<void> tapSearchField(WidgetTester tester) async {
  await tester.tap(find.byKey(searchFieldKey));
  await tester.pumpAndSettle();
  expect(keyboardIsUp(tester), isTrue);
}

/// A point of the empty area below the search field: no control is there.
Offset emptyAreaOfSearch(WidgetTester tester) {
  final content = tester.getRect(find.byKey(const ValueKey('shell-content')));
  return Offset(content.left + 4, content.bottom - 6);
}

/// Expects the keyboard gone, no field in use and the bottom bar back.
void expectKeyboardLeft(WidgetTester tester) {
  expect(textFieldFocused, isFalse, reason: 'no cursor in a text field');
  expect(keyboardIsUp(tester), isFalse);
  expect(tester.testTextInput.isVisible, isFalse);
  expect(find.byType(GolpoNavigationBar), findsOneWidget);
}

/// Activates the control labelled [label] as VoiceOver and Switch Control do:
/// through the platform's own channel, with no finger on the screen.
/// (`tester.semantics.tap` calls the control directly and leaves out what the
/// app hears of such a press.)
Future<void> screenReaderActivates(WidgetTester tester, Pattern label) async {
  final handle = tester.ensureSemantics();
  await tester.pumpAndSettle();
  final node = find.semantics.byLabel(label).evaluate().single;
  expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
  tester.platformDispatcher.onSemanticsActionEvent!(
    SemanticsActionEvent(
      type: SemanticsAction.tap,
      viewId: tester.view.viewId,
      nodeId: node.id,
    ),
  );
  await tester.pumpAndSettle();
  handle.dispose();
}

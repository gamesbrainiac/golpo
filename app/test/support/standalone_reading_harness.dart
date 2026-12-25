// The "No standalone reading" scenario of companion-texts (task TXT-124):
// the app is browsed on the Library tab, the Search tab and Settings (down
// to the Unlinked texts list) and every control a screen offers is read from
// the semantics tree, as a screen reader would.
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import 'player_ui_harness.dart' show ensureScreenReader;
import 'search_harness.dart';
import 'shell_harness.dart';
import 'unlinked_texts_harness.dart';

/// What one browsed screen offered: the labels of its tappable controls.
typedef BrowsedScreen = ({String name, List<String> controls});

/// What the "browses" step saw.
class StandaloneBrowse {
  final screens = <BrowsedScreen>[];

  /// The route before and after tapping the unlinked text's own title.
  String? routeBeforeTap;
  String? routeAfterTap;
}

StandaloneBrowse? _browse;

/// The browse of this test (a fresh one per test).
StandaloneBrowse get standaloneBrowse {
  if (_browse == null) addTearDown(() => _browse = null);
  return _browse ??= StandaloneBrowse();
}

/// The label of every control on screen that a tap activates.
List<String> tappableControls(WidgetTester tester) {
  final out = <String>[];
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.hasAction(SemanticsAction.tap)) {
      out.add(
        [data.label, data.tooltip].where((s) => s.isNotEmpty).join(' / '),
      );
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  final root =
      tester.binding.renderViews.first.owner?.semanticsOwner?.rootSemanticsNode;
  if (root != null) visit(root);
  return out;
}

String _route(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .routerDelegate
        .currentConfiguration
        .last
        .matchedLocation;

void _record(WidgetTester tester, String name) => standaloneBrowse.screens.add((
  name: name,
  controls: tappableControls(tester),
));

/// Opens the app over the search and Unlinked texts fakes, then visits the
/// Library tab, the Search tab (a search for the book), Settings and the
/// Unlinked texts list, noting the controls of each.
Future<void> browseLibrarySearchAndSettings(WidgetTester tester) async {
  ensureScreenReader(tester);
  await pumpGolpoApp(
    tester,
    overrides: [
      ...searchScenario.overrides(),
      unlinkedTextsPortProvider.overrideWithValue(unlinkedScenario.port),
    ],
  );
  _record(tester, 'Library');

  await tester.tap(navDestination('Search'));
  await tester.pumpAndSettle();
  await typeQuery(tester, 'Dracula');
  _record(tester, 'Search');

  await tester.tap(navDestination('Settings'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.byKey(unlinkedTextsRowKey),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  _record(tester, 'Settings');

  await tester.tap(find.byKey(unlinkedTextsRowKey));
  await tester.pumpAndSettle();
  _record(tester, 'Unlinked texts');

  // The text's own title is not a control: tapping it goes nowhere.
  standaloneBrowse.routeBeforeTap = _route(tester);
  await tester.tap(find.text('Dracula').first);
  await tester.pumpAndSettle();
  standaloneBrowse.routeAfterTap = _route(tester);
}

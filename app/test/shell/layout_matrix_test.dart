import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_screen.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:material_ui/material_ui.dart';

import '../support/device_fixtures.dart';
import '../support/shell_checks.dart';
import '../support/shell_harness.dart';

/// One row of the fixtures matrix.
typedef _Case = ({
  String name,
  DeviceModel model,
  bool landscape,
  bool rail,
  int columns,
});

const _cases = <_Case>[
  (
    name: 'phone portrait',
    model: phone,
    landscape: false,
    rail: false,
    columns: 1,
  ),
  (
    name: 'phone landscape',
    model: phone,
    landscape: true,
    rail: true,
    columns: 2,
  ),
  (
    name: 'tablet landscape',
    model: tablet,
    landscape: true,
    rail: true,
    columns: 3,
  ),
  (
    name: 'tablet portrait',
    model: tablet,
    landscape: false,
    rail: false,
    columns: 2,
  ),
];

Future<void> _pump(
  WidgetTester tester,
  _Case c, {
  bool cutout = false,
  double textScale = 1,
}) {
  useDevice(
    tester,
    c.model,
    landscape: c.landscape,
    cutout: cutout,
    textScale: textScale,
  );
  return pumpGolpoApp(tester);
}

/// The number of distinct columns the placeholder rows are laid out in.
int _columns(WidgetTester tester) {
  final lefts = {
    for (final e in find.byType(BookRow).evaluate())
      tester.getTopLeft(find.byWidget(e.widget)).dx.round(),
  };
  return lefts.length;
}

void main() {
  group('ShellLayout', () {
    test('uses the rail in landscape and on wide windows only', () {
      expect(ShellLayout.useRail(const Size(390, 844)), isFalse);
      expect(ShellLayout.useRail(const Size(844, 390)), isTrue);
      expect(ShellLayout.useRail(const Size(1280, 800)), isTrue);
      expect(ShellLayout.useRail(const Size(800, 1280)), isFalse);
      expect(ShellLayout.useRail(const Size(840, 1280)), isTrue);
      // A split-screen pane narrower than it is tall keeps the bar.
      expect(ShellLayout.useRail(const Size(400, 800)), isFalse);
    });

    test('columns follow the minimum column width', () {
      expect(ShellLayout.columnsFor(100), 1);
      expect(ShellLayout.columnsFor(358), 1);
      expect(ShellLayout.columnsFor(613), 2, reason: 'phone landscape, notch');
      expect(ShellLayout.columnsFor(708), 2);
      expect(ShellLayout.columnsFor(768), 2);
      expect(ShellLayout.columnsFor(1144), 3);
      expect(ShellLayout.columnsFor(5000), ShellLayout.maxColumns);
    });

    test(
      'larger text asks for wider columns, the default size is as before',
      () {
        expect(ShellLayout.minColumnWidthFor(1), ShellLayout.minColumnWidth);
        expect(ShellLayout.minColumnWidthFor(0.8), ShellLayout.minColumnWidth);
        var last = ShellLayout.minColumnWidth;
        for (final growth in [1.05, 1.15, 1.3, 1.5, 2.0]) {
          final width = ShellLayout.minColumnWidthFor(growth);
          expect(width, greaterThan(last), reason: 'growth $growth');
          last = width;
        }
        // A tablet in landscape (1144 wide) keeps three columns only at the
        // default size; at text 2.0 it has one wide column.
        expect(ShellLayout.columnsFor(1144, textGrowth: 1), 3);
        expect(ShellLayout.columnsFor(1144, textGrowth: 2), 1);
        expect(ShellLayout.columnsFor(768, textGrowth: 1.3), 1);
        expect(ShellLayout.textGrowthOf(TextScaler.noScaling), 1);
        expect(ShellLayout.textGrowthOf(const TextScaler.linear(2)), 2);
        expect(ShellLayout.textGrowthOf(const TextScaler.linear(0.8)), 1);
      },
    );
  });

  for (final c in _cases) {
    group(c.name, () {
      testWidgets('shows the ${c.rail ? 'rail' : 'bottom bar'}', (
        tester,
      ) async {
        await _pump(tester, c);
        c.rail ? expectRailShown(tester) : expectBarShown(tester);
        expectTapTargets(tester, 44, 44);
        expect(tester.takeException(), isNull);
      });

      testWidgets('lists ${c.columns} column(s)', (tester) async {
        await _pump(tester, c);
        await showLibraryRows(tester, 40);
        expect(_columns(tester), c.columns);
      });

      for (final cutout in [false, true]) {
        testWidgets('at 200% text${cutout ? ' with a cutout' : ''}', (
          tester,
        ) async {
          await _pump(tester, c, cutout: cutout, textScale: 2);
          c.rail ? expectRailShown(tester) : expectBarShown(tester);
          expectNoClippedOrOverlappingText(tester);
          expectTapTargets(tester, 44, 44);
          if (cutout) expectNothingUnderInsets(tester);
          await expectAllDestinationsReachable(tester);
        });
      }

      testWidgets('keeps nothing under the insets with a cutout', (
        tester,
      ) async {
        await _pump(tester, c, cutout: true);
        expectNothingUnderInsets(tester);
        await showLibraryRows(tester, 40);
        expectNothingUnderInsets(tester);
      });

      testWidgets('keeps tab, stack and scroll offset when rotated and back', (
        tester,
      ) async {
        await _pump(tester, c);
        // A scrolled Library list.
        await showLibraryRows(tester, 120);
        await tester.drag(find.byKey(libraryListKey), const Offset(0, -500));
        await tester.pumpAndSettle();
        final offset = libraryScrollOffset(tester);
        expect(offset, greaterThan(0));
        // A route pushed in the Downloads branch, which is then selected.
        await tester.tap(navDestination('Downloads'));
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.byType(DownloadsScreen))).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: Text('Pushed', key: ValueKey('pushed'))),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pushed')), findsOneWidget);

        // Rotate to the other orientation and back: the bar/rail may swap.
        await rotateDevice(tester, landscape: !c.landscape);
        expect(find.byKey(const ValueKey('pushed')), findsOneWidget);
        expect(find.byKey(navIndicatorKey('Downloads')), findsOneWidget);
        await rotateDevice(tester, landscape: c.landscape);
        expect(find.byKey(const ValueKey('pushed')), findsOneWidget);
        expect(find.byKey(navIndicatorKey('Downloads')), findsOneWidget);

        Navigator.of(tester.element(find.byKey(const ValueKey('pushed'))))
            .pop();
        await tester.pumpAndSettle();
        await tester.tap(navDestination('Library'));
        await tester.pumpAndSettle();
        expect(libraryScrollOffset(tester), offset);
      });
    });
  }

  testWidgets('a tablet window resized from rail width to bar width', (
    tester,
  ) async {
    // Android multi-window: the window changes size without a rotation.
    useDevice(tester, tablet, landscape: true);
    await pumpGolpoApp(tester, location: AppRoutes.search);
    expectRailShown(tester);
    tester.view.physicalSize = const Size(600, 1200);
    await tester.pumpAndSettle();
    expectBarShown(tester);
    expect(find.byKey(navIndicatorKey('Search')), findsOneWidget);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expectRailShown(tester);
    expect(find.byKey(navIndicatorKey('Search')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

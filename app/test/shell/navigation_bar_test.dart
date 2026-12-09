// Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden test/shell/navigation_bar_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/font_loader.dart';

class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: const SizedBox.expand(),
      bottomNavigationBar: RepaintBoundary(
        child: GolpoNavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
        ),
      ),
    );
  }
}

Future<void> _pump(
  WidgetTester tester, {
  double width = 390,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? GolpoTheme.dark(),
      debugShowCheckedModeBanner: false,
      home: const _Harness(),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _item(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(InkResponse));

void main() {
  setUpAll(loadGolpoFonts);

  for (final width in [390.0, 320.0]) {
    testWidgets('every destination is at least 44x44 at $width wide', (
      tester,
    ) async {
      await _pump(tester, width: width);
      for (final d in primaryDestinations) {
        final size = tester.getSize(_item(d.label));
        expect(size.width, greaterThanOrEqualTo(44), reason: d.label);
        expect(size.height, greaterThanOrEqualTo(44), reason: d.label);
      }
    });
  }

  testWidgets('tapping a destination moves the selection and indicator', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byKey(GolpoNavigationBar.indicatorKey('Library')), findsOne);

    await tester.tap(find.text('Downloads'));
    await tester.pumpAndSettle();

    expect(find.byKey(GolpoNavigationBar.indicatorKey('Downloads')), findsOne);
    expect(
      find.byKey(GolpoNavigationBar.indicatorKey('Library')),
      findsNothing,
    );
  });

  testWidgets('the indicator is present only on the selected item', (
    tester,
  ) async {
    await _pump(tester);
    final indicators = find.byWidgetPredicate(
      (w) => w.key.toString().contains('nav-indicator-'),
    );
    expect(indicators, findsOne);
  });

  for (final (name, theme) in [
    ('dark', GolpoTheme.dark()),
    ('light', GolpoTheme.light()),
  ]) {
    testWidgets('navigation bar golden in $name', (tester) async {
      await _pump(tester, theme: theme);
      await expectLater(
        find.byType(GolpoNavigationBar),
        matchesGoldenFile('goldens/navigation_bar_$name.png'),
      );
    }, tags: ['golden']);
  }
}

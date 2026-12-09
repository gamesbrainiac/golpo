// Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/widgets/empty_state_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/font_loader.dart';

Future<void> _pump(
  WidgetTester tester, {
  required ThemeData theme,
  VoidCallback? onAction,
  bool withAction = true,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: EmptyState(
            icon: Icons.library_books,
            title: 'Your library is empty',
            message: 'Add audiobooks from your device to start listening.',
            actionLabel: withAction ? 'Import audiobooks' : null,
            onAction: withAction ? (onAction ?? () {}) : null,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('renders the title, the message and the action', (tester) async {
    await _pump(tester, theme: GolpoTheme.dark());

    expect(find.text('Your library is empty'), findsOneWidget);
    expect(
      find.text('Add audiobooks from your device to start listening.'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(FilledButton, 'Import audiobooks'),
      findsOneWidget,
    );
  });

  testWidgets('the action button is at least 44 logical pixels high', (
    tester,
  ) async {
    await _pump(tester, theme: GolpoTheme.dark());

    final size = tester.getSize(
      find.widgetWithText(FilledButton, 'Import audiobooks'),
    );
    expect(size.height, greaterThanOrEqualTo(44));
  });

  testWidgets('tapping the action calls its callback', (tester) async {
    var taps = 0;
    await _pump(tester, theme: GolpoTheme.dark(), onAction: () => taps++);

    await tester.tap(find.widgetWithText(FilledButton, 'Import audiobooks'));
    await tester.pump();

    expect(taps, 1);
  });

  testWidgets('shows no button when no action is given', (tester) async {
    await _pump(tester, theme: GolpoTheme.dark(), withAction: false);

    expect(find.text('Your library is empty'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  for (final (name, theme) in [
    ('dark', GolpoTheme.dark()),
    ('light', GolpoTheme.light()),
  ]) {
    testWidgets('empty state in $name theme', tags: ['golden'], (tester) async {
      await _pump(tester, theme: theme);
      await expectLater(
        find.byType(EmptyState),
        matchesGoldenFile('goldens/empty_state_$name.png'),
      );
    });
  }
}

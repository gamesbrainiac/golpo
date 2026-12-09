// Golden tests for the Golpo themes.
//
// Goldens are generated on macOS; other platforms may render glyphs slightly
// differently. Regenerate them from the `app/` directory with:
//   fvm flutter test --update-goldens test/theme/theme_golden_test.dart
@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'font_loader.dart';

class _Sample extends StatelessWidget {
  const _Sample();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Good evening', style: t.displayMedium),
              const SizedBox(height: 8),
              Text('Pick up where the story left off.', style: t.bodyLarge),
              const SizedBox(height: 4),
              Text('3 hours 12 minutes remaining', style: t.bodySmall),
              const SizedBox(height: 16),
              Row(
                children: [
                  FilledButton(onPressed: () {}, child: const Text('Resume')),
                  const SizedBox(width: 12),
                  ActionChip(
                    label: const Text('Sleep timer'),
                    onPressed: () {},
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('The Long Way Home', style: t.titleLarge),
                      const SizedBox(height: 4),
                      Text('Chapter 7 of 22', style: t.labelMedium),
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(value: 0.4),
                    ],
                  ),
                ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 0,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.library_books),
            label: 'Library',
          ),
          NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
          NavigationDestination(icon: Icon(Icons.download), label: 'Downloads'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}

void main() {
  setUpAll(loadGolpoFonts);

  for (final (name, theme) in [
    ('dark', GolpoTheme.dark()),
    ('light', GolpoTheme.light()),
  ]) {
    testWidgets('sample screen in $name theme', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          debugShowCheckedModeBanner: false,
          home: const _Sample(),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/sample_$name.png'),
      );
    });
  }
}

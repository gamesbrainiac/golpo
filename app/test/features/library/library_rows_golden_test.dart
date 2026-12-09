// Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/library/library_rows_golden_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/folder_row.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/font_loader.dart';
import 'rows_harness.dart';

void main() {
  setUpAll(loadGolpoFonts);

  for (final (name, dark) in [('dark', true), ('light', false)]) {
    testWidgets('library rows in $name theme', tags: ['golden'], (
      tester,
    ) async {
      await pumpRow(
        tester,
        dark: dark,
        height: 300,
        child: Column(
          key: const ValueKey('library-rows'),
          children: [
            FolderRow(
              title: 'Sherlock Holmes',
              bookCount: 4,
              playedFraction: 0.28,
              onTap: () {},
            ),
            BookRow(
              title: 'Dune',
              author: 'Frank Herbert',
              sourceLabel: 'Imported file',
              progress: const BookNotStarted(),
              onTap: () {},
            ),
            BookRow(
              title: 'Moby-Dick',
              author: 'Herman Melville',
              sourceLabel: 'Imported file',
              progress: const BookInProgress(0.41),
              onTap: () {},
            ),
            BookRow(
              title: 'Pride and Prejudice',
              author: 'Jane Austen',
              progress: const BookFinished(),
              onTap: () {},
            ),
          ],
        ),
      );
      await expectLater(
        find.byKey(const ValueKey('library-rows')),
        matchesGoldenFile('goldens/library_rows_$name.png'),
      );
    });
  }
}

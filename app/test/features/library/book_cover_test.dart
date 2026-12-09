import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/font_loader.dart';
import 'rows_harness.dart';

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('fallback tint is stable for the same title', (tester) async {
    expect(coverTintFor('Dune'), coverTintFor('Dune'));
    expect(coverTints, contains(coverTintFor('Dune')));
    expect(coverTints, contains(coverTintFor('Moby-Dick')));
  });

  testWidgets('fallback shows the title on the title tint', (tester) async {
    await pumpRow(tester, child: const BookCover(title: 'Dune'));

    expect(find.text('Dune'), findsOneWidget);
    final box = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('book-cover-fallback')),
    );
    expect((box.decoration as BoxDecoration).color, coverTintFor('Dune'));
    expect(tester.getSize(find.byType(BookCover)), const Size(52, 52));
  });

  testWidgets('fallback title is at most three lines and excluded from '
      'semantics', (tester) async {
    const title = 'A very long book title indeed';
    await pumpRow(tester, child: const BookCover(title: title));

    expect(tester.widget<Text>(find.text(title)).maxLines, 3);
    expect(
      find.ancestor(
        of: find.text(title),
        matching: find.byType(ExcludeSemantics),
      ),
      findsWidgets,
    );
  });

  testWidgets('shows the image when bytes are given', (tester) async {
    await pumpRow(
      tester,
      child: BookCover(title: 'Dune', imageBytes: tinyPng),
    );

    expect(find.byKey(const ValueKey('book-cover-fallback')), findsNothing);
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as MemoryImage).bytes, tinyPng);
    expect(image.fit, BoxFit.cover);
  });
}

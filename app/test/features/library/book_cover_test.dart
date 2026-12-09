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

  testWidgets('fallback shows the initials on the title tint', (tester) async {
    await pumpRow(tester, child: const BookCover(title: 'Dune'));

    expect(find.text('D'), findsOneWidget);
    expect(find.text('Dune'), findsNothing);
    final box = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('book-cover-fallback')),
    );
    expect((box.decoration as BoxDecoration).color, coverTintFor('Dune'));
    expect(tester.getSize(find.byType(BookCover)), const Size(52, 52));
    expect(
      tester.widget<Text>(find.text('D')).style?.fontSize,
      greaterThan(16),
    );
  });

  test('initials are the first letters of up to two significant words', () {
    expect(coverInitials('Dune'), 'D');
    expect(coverInitials('moby-dick'), 'MD');
    expect(coverInitials('The Lord of the Rings'), 'LR');
    expect(coverInitials('A Tale of Two Cities'), 'TT');
    expect(coverInitials('The'), 'T');
    expect(coverInitials('  "Émile" ouvert'), 'ÉO');
    expect(coverInitials('...'), '?');
    expect(coverInitials(''), '?');
  });

  testWidgets('fallback initials are excluded from semantics', (tester) async {
    await pumpRow(tester, child: const BookCover(title: 'Pride and Prejudice'));

    expect(find.text('PP'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('PP'),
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

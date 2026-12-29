import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/library_tile.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

import '../../theme/font_loader.dart';
import 'rows_harness.dart';

/// The row's title. The fallback cover shows the same text in Sora, so the
/// finder is limited to the Inter title style.
Finder _rowTitle(String title) => find.byWidgetPredicate(
  (w) => w is Text && w.data == title && w.style?.fontFamily == 'Inter',
);

BookRow _book({
  String title = 'Moby-Dick',
  String? author = 'Herman Melville',
  String? source = 'Imported file',
  BookProgress progress = const BookInProgress(0.41),
  VoidCallback? onTap,
}) => BookRow(
  title: title,
  author: author,
  sourceLabel: source,
  progress: progress,
  onTap: onTap ?? () {},
);

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('shows title, subtitle and percentage status', (tester) async {
    await pumpRow(tester, child: _book());

    expect(_rowTitle('Moby-Dick'), findsOneWidget);
    expect(find.text('Herman Melville · Imported file'), findsOneWidget);
    expect(find.text('41%'), findsOneWidget);
  });

  testWidgets('omits the source and separator when there is no source', (
    tester,
  ) async {
    await pumpRow(tester, child: _book(source: null));

    expect(find.text('Herman Melville'), findsOneWidget);
    expect(find.textContaining('·'), findsNothing);
  });

  testWidgets('omits the author and separator when there is no author', (
    tester,
  ) async {
    await pumpRow(tester, child: _book(author: null));

    expect(find.text('Imported file'), findsOneWidget);
    expect(find.textContaining('·'), findsNothing);
  });

  testWidgets('omits the subtitle when both author and source are missing', (
    tester,
  ) async {
    await pumpRow(tester, child: _book(author: null, source: null));

    expect(_rowTitle('Moby-Dick'), findsOneWidget);
    expect(find.textContaining('·'), findsNothing);
    expect(find.text('41%'), findsOneWidget);
  });

  testWidgets('status reads New for not started and Done for finished', (
    tester,
  ) async {
    await pumpRow(tester, child: _book(progress: const BookNotStarted()));
    expect(find.text('New'), findsOneWidget);

    await pumpRow(tester, child: _book(progress: const BookFinished()));
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('New'), findsNothing);
  });

  testWidgets('has one button semantics node with the spoken label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpRow(tester, child: _book());

    final node = tester.getSemantics(
      find.bySemanticsLabel(
        'Moby-Dick, Herman Melville, Imported file, 41 percent played',
      ),
    );
    expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  testWidgets('spoken label for not started and finished books', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpRow(
      tester,
      child: _book(
        author: null,
        source: null,
        progress: const BookNotStarted(),
      ),
    );
    expect(find.bySemanticsLabel('Moby-Dick, not started'), findsOneWidget);

    await pumpRow(
      tester,
      child: _book(author: null, source: null, progress: const BookFinished()),
    );
    expect(find.bySemanticsLabel('Moby-Dick, finished'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('tapping the row calls onTap', (tester) async {
    var taps = 0;
    await pumpRow(tester, child: _book(onTap: () => taps++));

    await tester.tap(_rowTitle('Moby-Dick'));
    await tester.pump();

    expect(taps, 1);
  });

  testWidgets('the row is at least 44 logical pixels high', (tester) async {
    await pumpRow(tester, child: _book());

    expect(
      tester.getSize(find.byType(BookRow)).height,
      greaterThanOrEqualTo(68),
    );
  });

  testWidgets('lays out at 200% text scale without overflow', (tester) async {
    await pumpRow(
      tester,
      child: _book(
        title: 'A very long title that will not fit on one line at all',
        author: 'An author with a long name',
        source: 'A source label',
      ),
      textScale: 2,
    );

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(BookRow)).height,
      greaterThanOrEqualTo(68),
    );
  });

  testWidgets('light theme renders the same content', (tester) async {
    await pumpRow(tester, child: _book(), dark: false);

    expect(find.text('Herman Melville · Imported file'), findsOneWidget);
    expect(find.text('41%'), findsOneWidget);
  });

  testWidgets('a book with missing files shows its text and no bar', (
    tester,
  ) async {
    await pumpRow(
      tester,
      child: BookRow(
        title: 'Dune',
        author: 'Frank Herbert',
        progress: const BookInProgress(0.4),
        availability: BookAvailability(
          bookId: 'b',
          fileCount: 1,
          missingFileIndexes: const [0],
        ),
        onTap: () {},
      ),
    );

    expect(find.text('File missing'), findsOneWidget);
    expect(find.text('40%'), findsNothing);
    expect(find.byType(ProgressBar), findsNothing);
  });

  testWidgets('the status text takes only its width, the bar the rest', (
    tester,
  ) async {
    await pumpRow(tester, child: _book());

    final bar = tester.getRect(find.byType(ProgressBar));
    final text = tester.getRect(find.text('41%'));
    final tile = tester.getRect(find.byType(BookRow));
    expect(text.right, closeTo(tile.right, 1));
    expect(bar.width, greaterThan(tile.width * 0.6));
    expect(bar.right, lessThanOrEqualTo(text.left));
  });
}

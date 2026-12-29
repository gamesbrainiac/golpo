import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/folder_row.dart';
import 'package:golpo/features/library/widgets/library_tile.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/font_loader.dart';
import 'rows_harness.dart';

FolderRow _folder({
  int bookCount = 4,
  double playedFraction = 0.28,
  VoidCallback? onTap,
}) => FolderRow(
  title: 'Sherlock Holmes',
  bookCount: bookCount,
  playedFraction: playedFraction,
  onTap: onTap ?? () {},
);

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('shows the name and the count and played share', (tester) async {
    await pumpRow(tester, child: _folder());

    expect(find.text('Sherlock Holmes'), findsOneWidget);
    expect(find.text('Folder · 4 books'), findsOneWidget);
    // The share played stands at the end of the bar.
    expect(find.text('28%'), findsOneWidget);
    expect(find.byType(ProgressBar), findsOneWidget);
    expect(find.byIcon(Icons.folder), findsOneWidget);
  });

  testWidgets('uses the singular for one book', (tester) async {
    await pumpRow(tester, child: _folder(bookCount: 1, playedFraction: 0));

    expect(find.text('Folder · 1 book'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
  });

  testWidgets('has one button semantics node with the spoken label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpRow(tester, child: _folder());

    final node = tester.getSemantics(
      find.bySemanticsLabel(
        'Sherlock Holmes, folder, 4 books, 28 percent played',
      ),
    );
    expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  testWidgets('singular spoken label for one book', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpRow(tester, child: _folder(bookCount: 1, playedFraction: 0));

    expect(
      find.bySemanticsLabel(
        'Sherlock Holmes, folder, 1 book, 0 percent played',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('tapping the row calls onTap', (tester) async {
    var taps = 0;
    await pumpRow(tester, child: _folder(onTap: () => taps++));

    await tester.tap(find.text('Sherlock Holmes'));
    await tester.pump();

    expect(taps, 1);
  });

  testWidgets('the row is at least 44 logical pixels high', (tester) async {
    await pumpRow(tester, child: _folder());

    expect(
      tester.getSize(find.byType(FolderRow)).height,
      greaterThanOrEqualTo(68),
    );
  });

  testWidgets('lays out at 200% text scale without overflow', (tester) async {
    await pumpRow(tester, child: _folder(), textScale: 2);

    expect(tester.takeException(), isNull);
  });
}

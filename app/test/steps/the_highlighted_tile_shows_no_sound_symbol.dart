import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_highlight.dart';

import '../support/highlighted_harness.dart';

/// Usage: the highlighted tile shows no sound symbol
Future<void> theHighlightedTileShowsNoSoundSymbol(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(highlightedTile, findsOneWidget);
  expect(find.byKey(nowPlayingSymbolKey), findsNothing);
}

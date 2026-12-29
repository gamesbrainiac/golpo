import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_highlight.dart';

import '../support/highlighted_harness.dart';

/// Usage: the highlighted tile shows the sound symbol
Future<void> theHighlightedTileShowsTheSoundSymbol(WidgetTester tester) async {
  expect(inHighlightedTile(find.byKey(nowPlayingSymbolKey)), findsOneWidget);
}

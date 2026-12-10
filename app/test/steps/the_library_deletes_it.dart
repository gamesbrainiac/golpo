import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/delete_book.dart';

import '../support/player_ui_harness.dart';

/// Usage: the library deletes it
///
/// Deletes the playing book through the library's one delete path
/// (`deleteBookProvider`), which unloads it from the player first.
Future<void> theLibraryDeletesIt(WidgetTester tester) async {
  final id = appEngine(tester).state.bookId!;
  final deleted = appContainer(tester).read(deleteBookProvider)(id);
  await settlePlayer(tester);
  await deleted;
  await tester.pumpAndSettle();
}

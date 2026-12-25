import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/queue_providers.dart';
import 'package:golpo/features/player/queue_sheet.dart';

import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/queue_harness.dart';

/// Usage: the book appears at the end of the queue
///
/// The snack bar says so, and "View queue" lists the book last.
Future<void> theBookAppearsAtTheEndOfTheQueue(WidgetTester tester) async {
  final title = playerScenario.title;
  final ids = queuedIds(tester);
  expect(ids, hasLength(1));
  final book = (await testLibrary.repository.getItem(ids.last))!;
  expect(book.title, title);
  expect(find.text(queueAddedText(title, 1)), findsOneWidget);
  await tester.tap(find.text('View queue'));
  await tester.pumpAndSettle();
  expect(find.byKey(queueRowKey(ids.last)), findsOneWidget);
  expect(find.text(title), findsWidgets);
}

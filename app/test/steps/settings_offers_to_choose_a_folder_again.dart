import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/watched_folder_section.dart';
import 'package:golpo/features/settings/watched_folder_text.dart';

/// Usage: Settings offers to choose a folder again
Future<void> settingsOffersToChooseAFolderAgain(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(find.text(watchedFolderChooseAgain), findsOneWidget);
  expect(find.byKey(watchedFolderChooseKey), findsOneWidget);
}

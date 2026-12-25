import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_screen.dart';
import 'package:golpo/features/downloads/downloads_text.dart';

import '../support/preparing_world.dart';

/// Usage: the Active section lists the title with {'Preparing download'}
Future<void> theActiveSectionListsTheTitleWith(
  WidgetTester tester,
  String param1,
) async {
  // The Active heading, the title and its status line are on the tab.
  expect(
    inDownloads(find.byKey(downloadSectionKey(DownloadsText.activeHeading))),
    findsOneWidget,
  );
  expect(inDownloads(find.text('Dracula')), findsOneWidget);
  expect(inDownloads(find.text(param1)), findsOneWidget);
}

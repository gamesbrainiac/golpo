import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';

import '../support/player_text_harness.dart';

Future<void> allReaderControlsWork(WidgetTester tester) async {
  for (final key in [readerContentsButtonKey, readerAppearanceButtonKey]) {
    expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
  }
  await tester.tap(find.byKey(readerContentsButtonKey));
  await settleText(tester);
  expect(find.byKey(readerContentsListKey), findsOneWidget);
}

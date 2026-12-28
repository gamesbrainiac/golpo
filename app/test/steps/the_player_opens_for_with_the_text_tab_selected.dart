import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_text_harness.dart';

/// Usage: the player opens for {'Dracula'} with the Text tab selected
Future<void> thePlayerOpensForWithTheTextTabSelected(
  WidgetTester tester,
  String param1,
) async {
  await settleText(tester);
  await tester.pumpAndSettle();
  expect(find.byType(FullScreenPlayer), findsOneWidget);
  // Text in portrait does not show the title, so the open book is asked for it.
  final playback = ProviderScope.containerOf(
    tester.element(find.byType(FullScreenPlayer)),
  ).read(playbackStateProvider).requireValue;
  expect(playback.book?.title, param1);
  expect(tabLabel(tester, playerTabTextKey), 'Text, selected');
  expect(readerShowing, isTrue);
}

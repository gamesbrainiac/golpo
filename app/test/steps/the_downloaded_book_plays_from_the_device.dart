import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/outcome_notification_harness.dart';
import '../support/player_harness.dart';

/// Usage: the downloaded book plays from the device
///
/// From its file in the library's storage, not from a network address.
Future<void> theDownloadedBookPlaysFromTheDevice(WidgetTester tester) async {
  expect(find.byType(FullScreenPlayer), findsOneWidget);
  final backend = testPlayer.backend;
  expect(backend.status.isSounding, isTrue);
  expect(backend.sources, isNotEmpty);
  for (final s in backend.sources) {
    expect(s.location, endsWith('/Books/${outcomeWorld.bookId}/a.mp3'));
    expect(s.location, isNot(startsWith('http')));
  }
}

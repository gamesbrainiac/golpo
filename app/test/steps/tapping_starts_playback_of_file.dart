import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';
import '../support/player_harness.dart';

/// Usage: tapping {'Play'} starts playback of file {1}
///
/// The tap opens the book through the app's launcher on the real engine; the
/// backend is loaded with the one complete file (file [param2], counted from
/// 1) and plays it.
Future<void> tappingStartsPlaybackOfFile(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  final s = downloadsScenario;
  final entry = s.controller.current.single.entry;
  await tester.tap(find.byKey(downloadControlKey(entry.id, 'play')));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  final backend = testPlayer.backend;
  final load = backend.callsNamed('load').single;
  expect(load.args.first, [
    BackendSource('/downloads/${entry.id}/staged/${param2.toInt() - 1}.mp3'),
  ]);
  expect(backend.callsNamed('play'), hasLength(1));
}

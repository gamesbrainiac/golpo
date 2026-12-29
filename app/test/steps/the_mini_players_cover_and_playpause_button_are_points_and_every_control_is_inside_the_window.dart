import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/mini_player.dart';

/// Usage: the mini player's cover and play/pause button are {54} points and every control is inside the window
Future<void>
theMiniPlayersCoverAndPlaypauseButtonArePointsAndEveryControlIsInsideTheWindow(
  WidgetTester tester,
  num param1,
) async {
  expect(tester.takeException(), isNull, reason: 'layout overflow');
  final cover = find.descendant(
    of: find.byKey(miniPlayerKey),
    matching: find.byType(BookCover),
  );
  expect(tester.getSize(cover).width, param1);
  expect(tester.getSize(find.byKey(miniPlayerPlayPauseKey)).width, param1);
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  for (final key in [
    miniPlayerOpenKey,
    miniPlayerPlayPauseKey,
    miniPlayerSkipForwardKey,
  ]) {
    final rect = tester.getRect(find.byKey(key));
    expect(rect.left, greaterThanOrEqualTo(0), reason: '$key');
    expect(rect.right, lessThanOrEqualTo(window.width), reason: '$key');
    expect(rect.bottom, lessThanOrEqualTo(window.height), reason: '$key');
  }
}

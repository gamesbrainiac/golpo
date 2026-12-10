import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:material_ui/material_ui.dart';

import '../support/player_ui_harness.dart';

/// Usage: cover art shrinks so that all controls fit
///
/// Without scrolling: the cover is smaller than the biggest phone cover, the
/// body does not scroll and every control is on screen and can be tapped.
Future<void> coverArtShrinksSoThatAllControlsFit(WidgetTester tester) async {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(tester.takeException(), isNull);
  final cover = tester.getSize(find.byKey(playerCoverKey));
  expect(cover.width, lessThan(window.width - 40), reason: 'cover shrank');
  expect(cover.width, greaterThanOrEqualTo(80), reason: 'still recognisable');
  final scrollable = tester.state<ScrollableState>(
    find.byType(Scrollable).first,
  );
  expect(scrollable.position.maxScrollExtent, 0, reason: 'nothing to scroll');
  for (final key in playerTappableKeys) {
    expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
    final rect = tester.getRect(find.byKey(key));
    expect(rect.bottom, lessThanOrEqualTo(window.height), reason: '$key');
    expect(rect.right, lessThanOrEqualTo(window.width), reason: '$key');
  }
}

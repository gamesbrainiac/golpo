import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';

/// Usage: the mini player sits at the bottom of the content beside the rail and does not cover the rail
Future<void>
theMiniPlayerSitsAtTheBottomOfTheContentBesideTheRailAndDoesNotCoverTheRail(
  WidgetTester tester,
) async {
  final rail = tester.getRect(find.byKey(const ValueKey('shell-rail')));
  final mini = tester.getRect(find.byKey(miniPlayerKey));
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(mini.left, greaterThanOrEqualTo(rail.right - 0.5), reason: 'beside');
  expect(mini.right, lessThanOrEqualTo(window.width));
  expect(mini.bottom, lessThanOrEqualTo(window.height));
  expect(rail.right, lessThanOrEqualTo(mini.left + 0.5), reason: 'rail free');
}

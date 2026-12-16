import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';

/// Usage: the icon is omitted and play/pause stays at least {44} by {44} points
Future<void> theIconIsOmittedAndPlaypauseStaysAtLeastByPoints(
  WidgetTester tester,
  num width,
  num height,
) async {
  expect(find.byKey(miniPlayerKey), findsOneWidget);
  expect(find.byKey(miniPlayerOutputKey), findsNothing);
  final size = tester.getSize(find.byKey(miniPlayerPlayPauseKey));
  expect(size.width, greaterThanOrEqualTo(width));
  expect(size.height, greaterThanOrEqualTo(height));
}

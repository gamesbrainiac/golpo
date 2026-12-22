import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

import '../support/reader_harness.dart';

/// Usage: it does not overlap text
Future<void> itDoesNotOverlapText(WidgetTester tester) async {
  final rig = readerScenario.open;
  final gutter = tester.getRect(find.byKey(readerGutterKey(0)));
  for (final r in rig.textRects(tester)) {
    expect(r.overlaps(gutter), isFalse, reason: '\$r overlaps \$gutter');
  }
}

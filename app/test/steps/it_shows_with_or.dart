import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_states.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: it shows {'Text file missing'} with {'Download again'} or {'Add the file again'}
Future<void> itShowsWithOr(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  expect(find.text(param1), findsOneWidget);
  final fix = find.byKey(readerFixMissingKey);
  expect(fix, findsOneWidget);
  final label = tester.widget<Text>(
    find.descendant(of: fix, matching: find.byType(Text)),
  );
  expect([param2, param3], contains(label.data));
}

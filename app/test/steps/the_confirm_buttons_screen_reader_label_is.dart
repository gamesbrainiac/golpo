import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/delete_flow.dart';

/// Usage: the confirm button's screen reader label is {'Remove "Dune" from Golpo'}
Future<void> theConfirmButtonsScreenReaderLabelIs(
  WidgetTester tester,
  String param1,
) async {
  final handle = tester.ensureSemantics();
  try {
    final node = tester.getSemantics(find.byKey(deleteConfirmKey));
    expect(node.getSemanticsData().label, param1);
  } finally {
    handle.dispose();
  }
}

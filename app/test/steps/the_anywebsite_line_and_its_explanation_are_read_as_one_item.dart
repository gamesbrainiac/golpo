import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_parts.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';

/// Usage: the any-website line and its explanation are read as one item
Future<void> theAnywebsiteLineAndItsExplanationAreReadAsOneItem(
  WidgetTester tester,
) async {
  final handle = tester.ensureSemantics();
  await tester.ensureVisible(find.byKey(consentAnyWebsiteKey));
  await tester.pump();
  expect(
    find.bySemanticsLabel(
      '$anyWebsiteLine\n${anyWebsiteExplanation(keys: true)}',
    ),
    findsOneWidget,
  );
  handle.dispose();
}

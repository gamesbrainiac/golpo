import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';

import '../support/sign_in_harness.dart';

/// Usage: the sheet shows the current domain as readable text
///
/// The address bar's node is a live region whose label names the domain of
/// the page, in words.
Future<void> theSheetShowsTheCurrentDomainAsReadableText(
  WidgetTester tester,
) async {
  final domain = signInScenario!.manifest.permissions.signInDomains.first;
  final node = tester.getSemantics(find.byKey(signInDomainBarKey));
  expect(node.label, contains(domain));
  expect(node.flagsCollection.isLiveRegion, isTrue);
  expect(find.text(domain), findsWidgets);
}

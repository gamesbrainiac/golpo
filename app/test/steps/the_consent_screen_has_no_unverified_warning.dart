import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';

/// Usage: the consent screen has no unverified warning
Future<void> theConsentScreenHasNoUnverifiedWarning(WidgetTester tester) async {
  expect(find.byKey(consentSheetKey), findsOneWidget);
  expect(find.byKey(consentWarningKey), findsNothing);
  expect(find.byKey(consentRiskKey), findsNothing);
}

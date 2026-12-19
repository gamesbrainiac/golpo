import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';

/// Usage: the install consent screen is shown
Future<void> theInstallConsentScreenIsShown(WidgetTester tester) async {
  expect(find.byKey(consentSheetKey), findsOneWidget);
}

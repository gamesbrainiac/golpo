import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_storage_footer.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab footer is shown
Future<void> theDownloadsTabFooterIsShown(WidgetTester tester) async {
  await openDownloadsTab(tester);
  expect(find.byKey(downloadsStorageFooterKey), findsOneWidget);
}

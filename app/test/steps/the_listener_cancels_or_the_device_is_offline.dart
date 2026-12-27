import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';

/// Usage: the listener cancels, or the device is offline
///
/// Runs the first way (the listener cancels the question); the second way,
/// the load that fails offline, is in
/// test/features/settings/listening_section_test.dart.
Future<void> theListenerCancelsOrTheDeviceIsOffline(WidgetTester tester) async {
  await tester.tap(find.byKey(listeningDownloadNoKey));
  await tester.pumpAndSettle();
}

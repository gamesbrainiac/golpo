import 'package:flutter_test/flutter_test.dart';

import '../support/notifications_off_world.dart';

/// Usage: a download runs
///
/// The download starts through the sink the app wires, with the system
/// refusing notifications (the permission prompt is answered with a refusal).
Future<void> aDownloadRuns(WidgetTester tester) =>
    startDownloadWithRefusedNotifications(tester);

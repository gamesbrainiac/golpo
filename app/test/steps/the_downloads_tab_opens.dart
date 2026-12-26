import 'package:flutter_test/flutter_test.dart';

import '../support/notifications_off_world.dart';

/// Usage: the Downloads tab opens
Future<void> theDownloadsTabOpens(WidgetTester tester) =>
    openDownloadsTabByTap(tester);

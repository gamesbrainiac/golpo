import 'package:flutter_test/flutter_test.dart';

import '../support/page_slide_checks.dart';

/// Usage: the playback settings page is halfway in
Future<void> thePlaybackSettingsPageIsHalfwayIn(WidgetTester tester) =>
    openPlaybackSettingsHalfway(tester);

import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_details_removal_harness.dart';

/// Usage: the books keep those details
Future<void> theBooksKeepThoseDetails(WidgetTester tester) =>
    expectPluginDetailsKept();

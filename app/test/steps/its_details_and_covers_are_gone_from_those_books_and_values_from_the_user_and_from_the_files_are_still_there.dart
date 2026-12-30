import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_details_removal_harness.dart';

/// Usage: its details and covers are gone from those {3} books, and values from the user and from the files are still there
Future<void>
itsDetailsAndCoversAreGoneFromThoseBooksAndValuesFromTheUserAndFromTheFilesAreStillThere(
  WidgetTester tester,
  num param1,
) => expectPluginDetailsGone(param1.toInt());

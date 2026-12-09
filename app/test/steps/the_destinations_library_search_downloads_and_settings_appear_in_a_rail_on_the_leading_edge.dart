import 'package:flutter_test/flutter_test.dart';

import '../support/shell_checks.dart';

/// Usage: the destinations Library, Search, Downloads and Settings appear in a rail on the leading edge
Future<void>
theDestinationsLibrarySearchDownloadsAndSettingsAppearInARailOnTheLeadingEdge(
  WidgetTester tester,
) async {
  expectRailShown(tester);
}

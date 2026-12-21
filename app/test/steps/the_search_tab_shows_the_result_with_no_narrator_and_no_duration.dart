import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows the result {'Dracula'} with no narrator and no duration
Future<void> theSearchTabShowsTheResultWithNoNarratorAndNoDuration(
  WidgetTester tester,
  String param1,
) => showSearchItem(tester, title: param1);

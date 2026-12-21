import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows the result {'Dracula'} with the coverUrl {'https://other.example.net/c.jpg'}
///
/// The result comes from "Mock Store", the plugin of the scenario.
Future<void> theSearchTabShowsTheResultWithTheCoverurl(
  WidgetTester tester,
  String param1,
  String param2,
) => showSearchItem(tester, title: param1, coverUrl: Uri.parse(param2));

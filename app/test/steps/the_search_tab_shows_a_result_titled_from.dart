import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows a result titled {'<b>Free</b> https://evil.example'} from {'Mock Store'}
Future<void> theSearchTabShowsAResultTitledFrom(
  WidgetTester tester,
  String param1,
  String param2,
) => showSearchItem(tester, title: param1, source: param2);

import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the cover request of the result {'Dracula'} exceeds {2} MB
///
/// The plugin declares the cover domain and the request is allowed, but the
/// body is over the cap, so the host answers nothing.
Future<void> theCoverRequestOfTheResultExceedsMb(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  final url = Uri.parse('https://covers.example.org/dracula.jpg');
  allowCoverDomains('Mock Store', ['covers.example.org']);
  searchScenario.covers.tooLarge.add(url);
  await showSearchItem(tester, title: param1, coverUrl: url);
  expect(searchScenario.covers.reached, [url]);
}

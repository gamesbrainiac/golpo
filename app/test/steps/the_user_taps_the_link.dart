import 'package:flutter_test/flutter_test.dart';

import '../support/reader_harness.dart';

/// Usage: the user taps the link
Future<void> theUserTapsTheLink(WidgetTester tester) =>
    tapLinkText(tester, 'the page');

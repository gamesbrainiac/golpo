import 'package:flutter_test/flutter_test.dart';

import '../support/reader_harness.dart';

/// Usage: the user taps the note reference
Future<void> theUserTapsTheNoteReference(WidgetTester tester) =>
    tapLinkText(tester, '[7]');

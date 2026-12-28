import 'package:flutter_test/flutter_test.dart';

import '../support/copies_harness.dart';

/// Usage: the listener opens the choice of copies
Future<void> theListenerOpensTheChoiceOfCopies(WidgetTester tester) =>
    openCopyChoice(tester);

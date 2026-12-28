import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/copies/copy_choice.dart';

import '../support/copies_harness.dart';

/// Usage: the listener confirms keeping both copies
Future<void> theListenerConfirmsKeepingBothCopies(WidgetTester tester) =>
    confirmCopyChoice(tester, copyChoiceKeepAllKey);

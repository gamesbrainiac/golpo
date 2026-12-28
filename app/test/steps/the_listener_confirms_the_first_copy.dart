import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/copies/copy_choice.dart';

import '../support/copies_harness.dart';

/// Usage: the listener confirms the first copy
Future<void> theListenerConfirmsTheFirstCopy(WidgetTester tester) =>
    confirmCopyChoice(tester, copyChoiceOptionKey(0));

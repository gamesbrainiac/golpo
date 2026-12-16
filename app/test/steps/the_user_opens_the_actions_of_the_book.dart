import 'package:flutter_test/flutter_test.dart';

import '../support/candidate_harness.dart';

/// Usage: the user opens the actions of the book {'Dune'}
Future<void> theUserOpensTheActionsOfTheBook(
  WidgetTester tester,
  String title,
) => openBookActions(tester, title);

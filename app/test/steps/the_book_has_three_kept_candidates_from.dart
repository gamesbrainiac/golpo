import 'package:flutter_test/flutter_test.dart';

import '../support/candidate_harness.dart';

/// Usage: the book {'dracula'} has three kept candidates from {'Open Library'}
///
/// Seeds the book and the candidates the fake host kept for it.
Future<void> theBookHasThreeKeptCandidatesFrom(
  WidgetTester tester,
  String title,
  String pluginName,
) => seedKeptCandidates(title, pluginName);

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: a book is added to the library
///
/// A finished download entry: the hand-off to the library is done.
Future<void> aBookIsAddedToTheLibrary(WidgetTester tester) async {
  final s = downloadsScenario;
  s.controller.set([
    s.item('Dracula', state: DownloadEntryState.finished, percent: 100),
  ]);
}

import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';
import '../support/library_harness.dart';

/// Usage: the folder {'Sci-fi'} holds {'Anna, Dune, Emma'} and {'Dune'} was played last
Future<void> theFolderHoldsAndWasPlayedLast(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  final folder = await testLibrary.addFolder(param1);
  await seedShelf(param2, param3, parentId: folder.id);
}

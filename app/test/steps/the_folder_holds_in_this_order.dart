import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';
import '../support/library_harness.dart';

/// Usage: the folder {'Sci-fi'} holds {'Classics/, Dune'} in this order
Future<void> theFolderHoldsInThisOrder(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final folder = await testLibrary.addFolder(param1);
  await seedLevel(param2, parentId: folder.id);
}

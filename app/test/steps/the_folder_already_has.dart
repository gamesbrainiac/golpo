import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';
import '../support/library_harness.dart';

/// Usage: the folder {'Sci-fi'} already has {'Ulysses'}
Future<void> theFolderAlreadyHas(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await seedLevel(param2, parentId: testLibrary.folders[param1]!.id);
}

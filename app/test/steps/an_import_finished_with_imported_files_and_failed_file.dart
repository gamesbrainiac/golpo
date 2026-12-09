import 'package:flutter_test/flutter_test.dart';

/// Usage: an import finished with {2} imported files and {1} failed file
Future<void> anImportFinishedWithImportedFilesAndFailedFile(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  throw UnimplementedError(
    'Step not implemented: an import finished with {2} imported files and {1} failed file',
  );
}

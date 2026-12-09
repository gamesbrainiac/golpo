import 'package:flutter_test/flutter_test.dart';

/// Usage: the library has the book {'Dune'} whose file is missing
Future<void> theLibraryHasTheBookWhoseFileIsMissing(
  WidgetTester tester,
  String param1,
) async {
  throw UnimplementedError(
    'Step not implemented: the library has the book {Dune} whose file is missing',
  );
}
